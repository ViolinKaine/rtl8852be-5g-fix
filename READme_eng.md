<p align="center">
  <img src="https://img.shields.io/badge/Realtek-RTL8852BE-blue?style=for-the-badge&logo=Linux&logoColor=white"/>
  <img src="https://img.shields.io/badge/Linux-✓-blue?style=for-the-badge&logo=Linux"/>
  <img src="https://img.shields.io/badge/Kernel-7.0-blueviolet?style=for-the-badge"/>
  <img src="https://img.shields.io/badge/5GHz-fixado-success?style=for-the-badge"/>
  <img src="https://img.shields.io/badge/400%20Mbps-estable-green?style=for-the-badge"/>
</p>

# 📶 Realtek RTL8852BE — 5 GHz Wi‑Fi Fix for Linux

> **Tested and verified Linux solution** for periodic disconnections on the **5 GHz** band for **Realtek RTL8852BE / RTL8852BE‑VT** cards (driver `rtw89_8852b*`), on **any Linux distribution** (Ubuntu, Debian, Fedora, Arch…).

**✔️ Real-world result:** **5 GHz connection at 400 Mbps**, **60 continuous minutes without a single drop**.

---

## 🇬🇧 English

> **Verified fix** for periodic disconnections on the **5 GHz** band with **Realtek RTL8852BE / RTL8852BE‑VT** (driver `rtw89_8852b*`) across **any Linux distro**.
> **Result:** rock‑solid **5 GHz @ 400 Mbps for 60 min straight** — zero drops.

---

## 🚨 The problem

On 5 GHz, the link **disconnects by itself every ~60 s**, and reconnects a few seconds later. The logs repeatedly show:

```
wlo1: CTRL-EVENT-DISCONNECTED bssid=... reason=3 locally_generated=1
wlo1: deauthenticating from ... by local choice (Reason: 3=DEAUTH_LEAVING)
```

`reason=3` + `locally_generated=1` = **the adapter itself** is cutting the connection. It is **not** the router, **not** the signal, nor interference.

## 🔬 Diagnosis (The Why)

| Check | Result |
|---|---|
| Signal / RSSI | Excellent (–30 to –50 dBm) |
| Retries (TX) | `0` |
| Beacon loss | `0` |
| **Drop interval** | **Mechanical, almost identical every time** |

→ **Firmware bug in the `rtw8852bt` chip**, not a problem with your network. It is reported identically on **Fedora, Arch, CachyOS, Ubuntu** — it's not the distro's fault.

The bug is triggered mainly with **40/80 MHz** channel widths on 5 GHz. Disabling *power‑save* or ASPM **helps, but isn't enough**: the drop only disappears by **changing the firmware**.

## 🛠️ The solution (validated)

| # | Change | Effect | Location |
|---|--------|--------|-------------|
| 1 | Disable power‑save + ASPM in the `rtw89` driver | Base stability | `/etc/modprobe.d/rtw89.conf` |
| 2 | `d3cold_allowed=0` on the PCI | Prevents the chip from "sleeping" | `udev` |
| 3 | ⭐ **Firmware `rtw8852bt_fw.bin` → v0.29.122.2** | **Eliminates periodic drops** (decisive) | `/lib/firmware/rtw89` |
| 4 | Regdomain `US` + fixed 5 GHz band | Recovers 40/80 MHz speed | `systemd` + NetworkManager |
| 5 | Auto-recovery watchdog | Safety net | `systemd` |

### 📊 Before / After

| Metric | Before (various fw) | After (v0.29.122.2) |
|---|---|---|
| Link speed | 400 Mbps… but | **400 Mbps (VHT‑MCS9, 40 MHz)** |
| Drops | ~1 every minute | **0 in 60 min** |
| Stability | Unstable | Robust |

---

## 🖥️ Validation System Context

Tested and verified on this machine (real hardware/software):

| Component | Detail |
|---|---|
| **System** | **Linux** — Ubuntu (kernel `7.0.0-28-generic`) |
| **Wi‑Fi Card** | Realtek RTL8852BE‑VT (PCIe 802.11ax) — `10ec:b520` / HP `103c:88e2` |
| **Driver** | `rtw89_8852bte` (in‑kernel) |
| **Firmware** | `rtw8852bt_fw.bin` v0.29.122.2 (updated) |
| **Network used** | 5 GHz, channel 157 (5785 MHz), private SSID |
| **Protocol** | VHT‑MCS 9, 40 MHz, 2 stream |
| **Tool** | `nmcli` + `systemd` + `iw` |

> Validation was performed with **continuous monitoring** (sampling every 4 s, 10 min, and 60 min) which yielded **0 micro-drops and 0 disconnections** throughout the entire period.

---

## 📦 Quick Installation

```bash
# clone
git clone https://github.com/kurosomlp/rtl8852be-5g-fix.git
cd rtl8852be-5g-fix

# apply (requires root)
sudo ./rtl8852be-5g-fix.sh          # verify (check) or apply
sudo ./rtl8852be-5g-fix.sh check    # view status
sudo ./rtl8852be-5g-fix.sh undo     # revert
```

> 🔁 After `apply`, **reboot once** so the module loads the new firmware.

## 🔎 Verification

```bash
# Should show 0.29.122.2 or higher
sudo dmesg | grep -E "Firmware version"
# Should show 40 MHz and 400 Mbit/s
iw dev wlo1 link
iw dev wlo1 station dump | grep bitrate
# No new drops should appear
journalctl -f | grep -iE 'DISCONNECTED|deauthenticating'
```

## ↩️ Revert

```bash
sudo ./rtl8852be-5g-fix.sh undo
```

Restores backups (including original firmware), disables services, and returns to the previous state.

---

## 🤝 Contribute / Feedback

Did it work on your machine? Another distro? All feedback is very valuable:

- ➕ I appreciate a ★ **Star** for more visibility.
- 🐛 Open an *issue* if the pattern is different on your hardware.
- 📣 Share with anyone who has an **HP / Lenovo / ASUS with RTL8852BE**.

**References / sources:** known bug in [lwfinger/rtw89](https://github.com/lwfinger/rtw89), [morrownr/rtw89](https://github.com/morrownr/rtw89), reports on **Fedora Forums**, **Arch BBS**, **CachyOS**, **AskUbuntu**, and Realtek patches in the kernel.

---

## ☕ Support the project

This fix saved you hours of research (and Wi-Fi headaches). If it worked for you, consider a small **financial contribution** to encourage more solutions like this:

[![Donate](https://img.shields.io/badge/Donate-Support%20via%20PayPal-blue?style=for-the-badge&logo=Paypal&logoColor=white)](https://www.paypal.com/donate/?hosted_button_id=CWNQWH7JSJYC2)

Any contribution is appreciated 🙌 and helps maintain and improve this fix for the Linux community.

## 📜 License

🔧 **Fix adjusted for Linux** (any distro with `systemd` + NetworkManager). MIT License — use/share it freely with attribution.

<p align="center">
  <b>Did it fix your Wi‑Fi? Give a ⭐ and share 🙌</b>
</p>
