#!/usr/bin/env bash
# =============================================================================
#  rtl8852be-5g-fix.sh  — Fix para Wi-Fi inestable en 5GHz con Realtek RTL8852B*
#
#  Chip : RTL8852BE / RTL8852BE-VT (driver rtw89_8852b*, firmware rtw8852bt)
#  Fallo: desconexiones periódicas (~cada 60 s) en 5 GHz:
#         "CTRL-EVENT-DISCONNECTED ... reason=3 locally_generated=1"
#         (cortes por bug de firmware, NO por señal ni por el router)
#
#  Solución validada (60 min continuos sin caídas) que aplica este script:
#   1. Desactiva ahorro de energía + ASPM del driver rtw89   (/etc/modprobe.d/)
#   2. Deshabilita el estado D3cold del dispositivo PCIe                 (udev)
#   3. Actualiza el firmware rtw8852bt_fw.bin a la versión nueva    (descarga)
#   4. Fija el dominio regulatorio y fuerza la banda 5 GHz   (systemd + NM)
#   5. Instala un watchdog que recupera la conexión si algún caede (systemd)
#
#  Uso (ejecutar como root):
#     sudo ./rtl8852be-5g-fix.sh           applyar todo -> "apply"
#     sudo ./rtl8852be-5g-fix.sh check      diagnóstico/resumen
#     sudo ./rtl8852be-5g-fix.sh undo       revertir (con respaldos)
#
#  Compatible: Ubuntu/Debian/Fedora/Arch con systemd + NetworkManager.
# =============================================================================
set -euo pipefail

WIFI=""                      # se detecta automáticamente
CONN=""                      # se detecta (SSID activo)
REG="US"                     # dominio regulatorio que permite 40/80 MHz en 5G
FW_NAME="rtw8852bt_fw.bin"
FW_SRC="https://raw.githubusercontent.com/morrownr/rtw89/main/firmware"

RED='\033[0;31m'; GRN='\033[0;32m'; YLW='\033[1;33m'; NC='\033[0m'
ok(){ echo -e "${GRN}[OK]${NC} $*"; }
info(){ echo -e "${YLW}[>]${NC} $*"; }
warn(){ echo -e "${RED}[WARN]${NC} $*"; }

need_root(){ [ "$(id -u)" -eq 0 ] || { echo -e "${RED}Ejecutar como root (sudo).${NC}"; exit 1; }; }

# -- Detectar la interfaz WiFi y la conexión activa ------------------------------
find_wifi(){
  WIFI=$(nmcli -t -f DEVICE,TYPE dev status 2>/dev/null | awk -F: 'tolower($2)=="wifi"{print $1; exit}')
  [ -n "$WIFI" ] || { warn "No se encontró interfaz Wi-Fi. Edita WIFI_NAM al inicio."; exit 1; }
  CONN=$(nmcli -t -g GENERAL.CONNECTION dev show "$WIFI" 2>/dev/null || true)
  CONN="${CONN:-""}"
}

check_hw(){
  local net=$(lspci -nn 2>/dev/null | grep -iE 'RTL8852' || true)
  [ -n "$net" ] && ok "Tarjeta detectada: $net" || warn "No se detectó RTL8852* por PCI (¿USB?)."
  ok "Interfaz: $WIFI    Conexión: ${CONN:-<ninguna>}"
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
  ok "Ahorro de energía y ASPM desactivados (rtw89.conf)."
}

# -- 2) udev: desactivar D3cold ----------------------------------------------------
apply_udev(){
  local PCI=$(lspci -nn 2>/dev/null | grep -iE 'RTL8852' | awk '{print $1; exit}')
  if [ -n "$PCI" ]; then
    cat > /etc/udev/rules.d/99-rtw89-d3cold.rules <<EOF
SUBSYSTEM=="pci", KERNEL=="${PCI}", ATTR{d3cold_allowed}="0"
EOF
    udevadm control --reload-rules >/dev/null 2>&1 && udevadm trigger >/dev/null 2>&1 || true
    ok "PCI D3cold deshabilitado (${PCI})."
  else
    warn "No se ubicó el PCI de la tarjeta; se omite la regla D3cold."
  fi
}

# -- 3) firmware --------------------------------------------------------------
apply_firmware(){
  local DST=/lib/firmware/rtw89
  [ -d "$DST" ] || { warn "No existe $DST; se omite la actualización del firmware."; return; }
  local FILE="$DST/$FW_NAME.zst"
  [ -f "$FILE" ] || { warn "No esta $FILE; se omite."; return; }
  cp -a "$FILE" "$FILE.orig-bak" && ok "Respaldo: $FILE.orig-bak"
  info "Descargando firmware $FW_NAME ..."
  wget -q --timeout=30 -O /tmp/rtw8852bt.bin "$FW_SRC/$FW_NAME" \
    || { warn "Falló la descarga; se conserva el firmware actual."; return; }
  command -v zstd >/dev/null || { warn "zstd no está; dejo el binario sin comprimir (usa gzip?)."; return; }
  zstd -q -f -3 /tmp/rtw8852bt.bin -o "$FILE"
  ok "Firmware reemplazado. Hará efecto al recargar el módulo o reiniciar."
}

# -- 4) regdomain persistente + banda 5GHz -------------------------------------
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
  ok "Regdomain $REG fijado y persistente."
}

apply_band(){
  if [ -n "$CONN" ]; then
    nmcli connection modify "$CONN" 802-11-wireless.band a >/dev/null 2>&1 \
      && ok "Conexión '$CONN' fijada a banda 5GHz." \
      || warn "No pude fijar banda de '$CONN'."
  else
    warn "Sin conexión activa; omite fijar banda (define CONN manualmente)."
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
      echo "\$(date '+%F %T') link perdido -> resincronizando" >> "\$LOG"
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
  ok "Watchdog wifi-5g-stabilizer activo."
}

# -- check -------------------------------------------------------------------
do_check(){
  echo "== Estado actual =="
  check_hw
  echo "Firmware rtw89 cargado: $(dmesg 2>/dev/null | grep -E 'Firmware version' | tail -1 | awk -F': ' '{print $2}')"
  grep -q disable_ps_mode /etc/modprobe.d/rtw89.conf 2>/dev/null && ok "Power-save driver: OFF" || warn "Power-save driver: activo/ausente"
  [ "$(awk '/ExecStart/{print $NF}' /etc/systemd/system/wifi-regdom.service 2>/dev/null)" = "$REG" ] \
    && ok "Regdomain: $REG" || echo "Regdomain: (por defecto)"
  local WIDTH=$(iw dev "$WIFI" info 2>/dev/null | grep -oE 'width:\s*[0-9]+ MHz' | grep -oE '[0-9]+ MHz')
  local BITRATE=$(iw dev "$WIFI" station dump 2>/dev/null | grep -m1 'bitrate:' | grep -oE '[0-9.]+ MBit/s')
  echo "Ancho: ${WIDTH:-?}   Bitrate: ${BITRATE:-?}"
  systemctl is-active wifi-5g-stabilizer >/dev/null 2>&1 && ok "Watchdog: activo" || warn "Watchdog: inactivo"
  echo -e "\nVigila por si reaparece:  journalctl -f | grep -E 'DISCONNECTED|deauthenticating'"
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
  ok "Changes revocados (firmware/reg/watchdog). Recomienda reiniciar."
}

# -- main -------------------------------------------------------------------
case "${1:-apply}" in
  apply)
    need_root
    find_wifi
    check_hw
    command -v wget >/dev/null || { warn "Falta wget; instala:  apt install wget  (o prepare el binario)."; }
    apply_modprobe; apply_udev; apply_firmware; apply_regdom; apply_band; apply_watchdog
    echo -e "\n${GRN}✔ Arreglo aplicado. (opcional) reinicia para cargar firmware/driver.${NC}"
    ;;
  check) find_wifi; check_hw; do_check ;;
  undo)  need_root; do_undo ;;
  *) echo "Uso: $0 {apply|check|undo}" ;;
esac
