#!/usr/bin/env bash
# =============================================================================
#  rtl8852be-5g-fix_eng.sh  — Fix for unstable 5GHz Wi-Fi on Realtek RTL8852B*
#
#  Chip : RTL8852BE / RTL8852BE-VT (driver rtw89_8852b*, firmware rtw8852bt)
#  Bug  : periodic disconnections (~every 60 s) on 5 GHz:
#         "CTRL-EVENT-DISCONNECTED ... reason=3 locally_generated=1"
#         (drops caused by a firmware bug, NOT signal or router issues)
#
#  Validated fix (60 min straight with no drops) applied by this script:
#   1. Disable power-save + ASPM in the rtw89 driver        (/etc/modprobe.d/)
#   2. Disable D3cold state on the PCIe device                        (udev)
#   3. Update rtw8852bt_fw.bin firmware to the new version      (download)
#   4. Set the regulatory domain and force the 5 GHz band  (systemd + NM)
#   5. Install a watchdog that recovers the connection on drop  (systemd)
#
#  Usage (run as root):
#     sudo ./rtl8852be-5g-fix_eng.sh           apply everything -> "apply"
#     sudo ./rtl8852be-5g-fix_eng.sh check      diagnostics/summary
#     sudo ./rtl8852be-5g-fix_eng.sh undo       revert (with backups)
#
#  Compatible: Ubuntu/Debian/Fedora/Arch with systemd + NetworkManager.
# =============================================================================
set -euo pipefail

WIFI=""                      # auto-detected
CONN=""                      # auto-detected (active SSID)
REG="US"                     # regulatory domain that allows 40/80 MHz on 5G
FW_NAME="rtw8852bt_fw.bin"
FW_SRC="https://raw.githubusercontent.com/morrownr/rtw89/main/firmware"

RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[1;33m'; NC='\033[0m'
ok(){ echo -e "${GRN}[OK]${NC} $*"; }
info(){ echo -e "${YLW}[>]${NC} $*"; }
warn(){ echo -e "${RED}[WARN]${NC} $*"; }

need_root(){ [ "$(id -u)" -eq 0 ] || { echo -e "${RED}Run as root (sudo).${NC}"; exit 1; }; }

# -- Detect the Wi-Fi interface and active connection ------------------------------
find_wifi(){
  WIFI=$(nmcli -t -f DEVICE,TYPE dev status 2>/dev/null | awk -F: 'tolower($2)=="wifi"{print $1; exit}')
  [ -n "$WIFI" ] || { warn "No Wi-Fi interface found. Edit WIFI_NAME at the top."; exit 1; }
  CONN=$(nmcli -t -g GENERAL.CONNECTION dev show "$WIFI" 2>/dev/null || true)
  CONN="${CONN:-""}"
}

check_hw(){
  local net=$(lspci -nn 2>/dev/null | grep -iE 'RTL8852' || true)
  [ -n "$net" ] && ok "Card detected: $net" || warn "No RTL8852* found via PCI (USB device?)."
  ok "Interface: $WIFI    Connection: ${CONN:-<none>}"
}

# -- 1) modprobe.d/rtw89.conf -----------------------------------------------------
apply_modprobe(){
  [ -f /etc/modprobe.d/rtw89.conf ] && cp -a /etc/modprobe.d/rtw89.conf \
      /etc/modprobe.d/rtw89.conf.orig-bak 2>/dev/null || true
  cat > /etc/modprobe.d/rtw89.conf <<'EOF'
options rtw89_core disable_ps_mode=1
options rtw89_pci disable_aspm_l1=1
options rtw89_pci disable_aspm_l1ss=1
options rtw89_pci disable_clkreq=1
EOF
  ok "Power-save and ASPM disabled (rtw89.conf)."
}

# -- 2) udev: disable D3cold ----------------------------------------------------
apply_udev(){
  local PCI=$(lspci -nn 2>/dev/null | grep -iE 'RTL8852' | awk '{print $1; exit}')
  if [ -n "$PCI" ]; then
    cat > /etc/udev/rules.d/99-rtw89-d3cold.rules <<EOF
SUBSYSTEM=="pci", KERNEL=="${PCI}", ATTR{d3cold_allowed}="0"
EOF
    udevadm control --reload-rules >/dev/null 2>&1 && udevadm trigger >/dev/null 2>&1 || true
    ok "PCI D3cold disabled (${PCI})."
  else
    warn "Could not find the card's PCI address; skipping D3cold rule."
  fi
}

# -- 3) firmware --------------------------------------------------------------
apply_firmware(){
  local DST=/lib/firmware/rtw89
  [ -d "$DST" ] || { warn "$DST does not exist; skipping firmware update."; return; }
  local FILE="$DST/$FW_NAME.zst"
  [ -f "$FILE" ] || { warn "$FILE not found; skipping."; return; }
  cp -a "$FILE" "$FILE.orig-bak" && ok "Backup: $FILE.orig-bak"
  info "Downloading firmware $FW_NAME ..."
  wget -q --timeout=30 -O /tmp/rtw8852bt.bin "$FW_SRC/$FW_NAME" \
    || { warn "Download failed; keeping current firmware."; return; }
  command -v zstd >/dev/null || { warn "zstd not installed; leaving binary uncompressed (use gzip?)."; return; }
  zstd -q -f -3 /tmp/rtw8852bt.bin -o "$FILE"
  ok "Firmware replaced. Takes effect on module reload or reboot."
}

# -- 4) persistent regdomain + 5GHz band -------------------------------------
apply_regdom(){
  cat > /etc/systemd/system/wifi-regdom.service <<EOF
[Unit]
Description=Fixed 802.11 regulatory domain to $REG (allow 40/80 MHz 5G)
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/sbin/iw reg set $REG
RemainAfterExit=yes
[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable wifi-regdom.service >/dev/null 2>&1 || true
  systemctl start wifi-regdom.service >/dev/null 2>&1 || true
  ok "Regdomain $REG set and persistent."
}

apply_band(){
  if [ -n "$CONN" ]; then
    nmcli connection modify "$CONN" 802-11-wireless.band a >/dev/null 2>&1 \
      && ok "Connection '$CONN' locked to 5GHz band." \
      || warn "Could not set band for '$CONN'."
  else
    warn "No active connection; skipping band lock (set CONN manually)."
  fi
  nmcli radio wifi off >/dev/null 2>&1 || true
  sleep 2
  nmcli radio wifi on >/dev/null 2>&1 || true
}

# -- 5) watchdog ---------------------------------------------------------------
apply_watchdog(){
  cat > /usr/local/bin/wifi-5g-stabilizer.sh <<EOF
#!/bin/bash
IFC="$WIFI"; CONN="$CONN"; LOG=/var/log/wifi-5g-stabilizer.log; COOLDOWN=15
LASTACT=0
while true; do
  if ! iw dev "\$IFC" link 2>/dev/null | grep -q Connected; then
    now=\$(date +%s)
    if [ \$((now - LASTACT)) -ge \$COOLDOWN ]; then
      echo "\$(date '+%F %T') link lost -> resyncing" >> "\$LOG"
      if ! nmcli device connect "\$IFC" 2>>"\$LOG"; then
        [ -n "\$CONN" ] && nmcli connection up "\$CONN" 2>>"\$LOG"
      fi
      LASTACT=\$now
    fi
  fi
  sleep 7
done
EOF
  chmod +x /usr/local/bin/wifi-5g-stabilizer.sh
  cat > /etc/systemd/system/wifi-5g-stabilizer.service <<'EOF'
[Unit]
Description=WiFi 5GHz Stabilizer (rtw89 drop watchdog)
After=network-online.target NetworkManager.service
Wants=network-online.target
[Service]
Type=simple
ExecStart=/usr/local/bin/wifi-5g-stabilizer.sh
Restart=on-failure
RestartSec=10
[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable --now wifi-5g-stabilizer.service >/dev/null 2>&1 || true
  ok "Watchdog wifi-5g-stabilizer active."
}

# -- check -------------------------------------------------------------------
do_check(){
  echo "== Current status =="
  check_hw
  echo "rtw89 firmware loaded: $(dmesg 2>/dev/null | grep -E 'Firmware version' | tail -1 | awk -F': ' '{print $2}')"
  grep -q disable_ps_mode /etc/modprobe.d/rtw89.conf 2>/dev/null && ok "Driver power-save: OFF" || warn "Driver power-save: on/missing"
  [ "$(awk '/ExecStart/{print $NF}' /etc/systemd/system/wifi-regdom.service 2>/dev/null)" = "$REG" ] \
    && ok "Regdomain: $REG" || echo "Regdomain: (default)"
  local WIDTH=$(iw dev "$WIFI" info 2>/dev/null | grep -oE 'width:\s*[0-9]+ MHz' | grep -oE '[0-9]+ MHz')
  local BITRATE=$(iw dev "$WIFI" station dump 2>/dev/null | grep -m1 'bitrate:' | grep -oE '[0-9.]+ MBit/s')
  echo "Width: ${WIDTH:-?}   Bitrate: ${BITRATE:-?}"
  systemctl is-active wifi-5g-stabilizer >/dev/null 2>&1 && ok "Watchdog: active" || warn "Watchdog: inactive"
  echo -e "\nWatch for it reappearing:  journalctl -f | grep -E 'DISCONNECTED|deauthenticating'"
}

# -- undo -------------------------------------------------------------------
do_undo(){
  for f in /etc/modprobe.d/rtw89.conf /etc/udev/rules.d/99-rtw89-d3cold.rules; do
    [ -e "$f.orig-bak" ] && mv -f "$f.orig-bak" "$f" || rm -f "$f"
  done
  [ -e /lib/firmware/rtw89/rtw8852bt_fw.bin.zst.orig-bak ] && \
    mv -f /lib/firmware/rtw89/rtw8852bt_fw.bin.zst.orig-bak /lib/firmware/rtw89/rtw8852bt_fw.bin.zst || true
  systemctl disable --now wifi-regdom.service wifi-5g-stabilizer.service >/dev/null 2>&1 || true
  rm -f /usr/local/bin/wifi-5g-stabilizer.sh
  ok "Changes reverted (firmware/reg/watchdog). Reboot recommended."
}

# -- main -------------------------------------------------------------------
case "${1:-apply}" in
  apply)
    need_root
    find_wifi
    check_hw
    command -v wget >/dev/null || { warn "wget missing; install it:  apt install wget  (or provide the binary manually)."; }
    apply_modprobe; apply_udev; apply_firmware; apply_regdom; apply_band; apply_watchdog
    echo -e "\n${GRN}✔ Fix applied. (optional) reboot to load new firmware/driver.${NC}"
    ;;
  check) find_wifi; check_hw; do_check ;;
  undo)  need_root; do_undo ;;
  *) echo "Usage: $0 {apply|check|undo}" ;;
esac
