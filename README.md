# RTL8852BE — Fix para Wi‑Fi inestable en 5 GHz

> Desconexiones periódicas en la banda de 5 GHz con tarjetas **Realtek RTL8852BE / RTL8852BE‑VT** (driver `rtw89_8852b*`), en **cualquier distribución Linux**.

Script de instalación: [`rtl8852be-5g-fix.sh`](rtl8852be-5g-fix.sh)

---

## Índice
- [El problema](#1-el-problema)
- [Causa raíz](#2-causa-raíz)
- [La solución (validada)](#3-la-solución-validada)
- [Cómo usar el script](#4-cómo-usar-el-script)
- [Qué se instala / toca](#5-qué-se-instala--toca)
- [Revertir](#6-revertir)
- [Verificación](#7-verificación)
- [Notas y advertencias](#8-notas-y-advertencias)

---

## 1) El problema

En la banda de **5 GHz** el enlace se desconecta solo, de forma periódica (cada ~60 s), y se vuelve a conectar pasados unos segundos. En los logs aparece de forma repetida:

```
wlo1: CTRL-EVENT-DISCONNECTED bssid=... reason=3 locally_generated=1
wlo1: deauthenticating from ... by local choice (Reason: 3=DEAUTH_LEAVING)
```

`reason=3` + `locally_generated=1` significa que **es el propio adaptador** quien corta la conexión — no el router, no la señal.

## 2) Causa raíz

- Señal **excelente** (–30 a –50 dBm), **0 reintentos**, **0 pérdida de beacons** → no es alcance ni interferencia.
- Desconexiones **mecánicas** a intervalos casi idénticos → **bug de firmware** del chip `rtw8852bt`.
- Se reporta igual en **Fedora, Arch, CachyOS, Ubuntu, Debian** → no es específico de una distro.
- El bug se dispara sobre todo con anchos de canal **40/80 MHz** en 5 GHz.

> Desactivar *power‑save* o el ASPM **ayuda pero no basta**; el corte persiste hasta cambiar el **firmware**.

## 3) La solución (validada)

El script aplica los **5 pasos**, verificados en la máquina de referencia:

| # | Cambio | Efecto |
|---|--------|--------|
| 1 | `/etc/modprobe.d/rtw89.conf` — `disable_ps_mode`, `disable_aspm_l1/l1ss`, `disable_clkreq` | Quita el ahorro de energía del driver (estabilidad básica) |
| 2 | Regla **udev** → `d3cold_allowed=0` en el PCI | Evita que el chip entre en D3cold y se “duerma” |
| 3 | **Firmware** `rtw8852bt_fw.bin` → v0.29.122.2 | **Elimina la caída periódica** (el punto decisivo) |
| 4 | Regdomain `US` (systemd) + conexión fija a **banda 5 GHz** | Permite anchos 40/80 MHz → recupera velocidad |
| 5 | **Watchdog** systemd | Auto‑recupera el link si algún día vuelve a caer |

**Resultado medido tras aplicar:** conexión **5 GHz a 400 Mbps** (VHT‑MCS9, 40 MHz) durante **60 minutos continuos sin un solo corte**.

## 4) Cómo usar el script

Ejecutar como **root** en la carpeta:

```bash
chmod +x rtl8852be-5g-fix.sh

sudo ./rtl8852be-5g-fix.sh check   # ver el estado actual
sudo ./rtl8852be-5g-fix.sh         # aplicar el arreglo (apply)
sudo ./rtl8852be-5g-fix.sh undo    # revertir todos los cambios
```

> Tras `apply`, **reinicia** una vez para que el módulo cargue el firmware nuevo.

Detecta automáticamente el interfaz Wi‑Fi y tu SSID, pero si tu red es distinta edita las variables del seguro del script:

```bash
CONN=""        # deja vacío para auto-detección, o escribe tu SSID
REG="US"       # dominio regulatorio para 5 GHz
```

## 5) Qué se instala / toca

- `/etc/modprobe.d/rtw89.conf` (nuevo, con backup `.orig-bak`)
- `/etc/udev/rules.d/99-rtw89-d3cold.rules` (nuevo)
- `/lib/firmware/rtw89/rtw8852bt_fw.bin.zst` (**reemplazado**, backup `.orig-bak`)
- `/etc/systemd/system/wifi-regdom.service` (nuevo, auto‑inicio)
- `/usr/local/bin/wifi-5g-stabilizer.sh` + `/etc/systemd/system/wifi-5g-stabilizer.service` (watchdog)
- Perfil de conexión NetworkManager → `802-11-wireless.band = a` (5 GHz)

## 5) Verificación

```bash
# Firmware (debe decir 0.29.122.2 o superior)
sudo dmesg | grep -E "Firmware version"

# Ancho / bitrate en 5 GHz
iw dev wlo1 info            # width: 40 MHz
iw dev wlo1 station dump    # bitrate: VHT-MCS 9 ... 400 Mbit/s

# Servicios
systemctl is-active wifi-regdom.service wifi-5g-stabilizer.service
```

Si reintentas el log:

```bash
journalctl -f | grep -E 'DISCONNECTED|deauthenticating'
```
No debe aparecer ninguna caída estilo `reason=3 locally_generated`.

## 6) Revertir

```bash
sudo ./rtl8852be-5g-fix.sh undo
```

Restaura los respaldos (firmware, modprobe, udev), detiene/desactiva los servicios y reinicia.

## 7) Notas y advertencias

- ⚠️ **Firmware**: es un binario propietario firmado por Realtek; se baja del repositorio donde se `morrownr/rtw89` (envía por kernel 6.19+). Haz **backup** del original (el script lo hace).
- El dominio `US` es recomendado **solo si legal** en tu país; ajusta la variable `REG` si no.
- Si tu tarjeta es **USB** u otro chipset (`rtw8852b` vs `rtw8852bt`), ajusta `FW_NAME`.
- Validado bajo Ubuntu kernel 7.0. Con firmware viejo la caída reaparece → el **firmware es el factor decisivo**, no el router.

---

*¿Encontraste útil esta guía? Reesponde dándole feedback: código basado en [#morrownr/rtw89] y reportes de la comunidad (Fedora, Arch, CachyOS).*