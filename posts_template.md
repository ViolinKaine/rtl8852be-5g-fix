# Plantillas para difundir rtl8852be-5g-fix

Repo: https://github.com/kurosomlp/rtl8852be-5g-fix
Autor: **kurosomlp**

> Cómo usar: copia el texto de la plataforma que quieras, pégalo en tu cuenta y publica. Ajusta entre `[...]` solo si necesitas personalizar.

---

## 1) Reddit — r/linux (técnico, conciso)

**Título**

> Fix para Wi-Fi que se cae cada minuto en 5GHz con Realtek RTL8852BE (rtw89) en Linux

**Cuerpo**

```
Hola r/linux. Llevé tiempo peleando con una HP con RTL8852BE-VT (Realtek) en la banda 5GHz:
el enlace se desconectaba solo cada ~60s con "reason=3 locally_generated=1".

Diagnostiqué que NO era señal ni router: señal fuerte, 0 reintentos, 0 beacons perdidos y cortes
a intervalos mecánicos → bug de FIRMWARE del chip rtw89, no culpa de la distro (pasa igual en
Fedora, Arch, CachyOS, Ubuntu).

El punto decisivo fue actualizar el firmware rtw8852bt_fw.bin a v0.29.122.2 (además de desactivar
power-save + ASPM del driver + D3cold).

Resultado medido: 5GHz @ 400 Mbps (VHT-MCS9, 40MHz), 60 min continuos SIN un solo corte.

Dejé el arreglo en un script autocontenido (instala/verifica/revierte) y mi diagnóstico documentado:
https://github.com/kurosomlp/rtl8852be-5g-fix

Útil para quien tenga una HP/Lenovo/ASUS con ese chip. Feedback de otras distros muy bienvenido.
Si te sirve, una ⭐ se agradece.
```

---

## 2) Reddit — r/linuxquestions (didáctico)

**Título**

```
Wi-Fi en 5GHz se desconecta cada ~1 minuto en Linux (Realtek RTL8852BE) — encontrado el fix.
```

**Cuerpo**

```
Comparto para quienes tengan el mismo chip.

Problema: la conexión en 5GHz se cae sola cada ~60s y vuelve; en el log sale
"wlo1: CTRL-EVENT-DISCONNECTED bssid=... reason=3 locally_generated=1".

Qué NO era: señal, router o interferencia (RSSI excelente, sin retransmisiones, sin beacons perdidos).

Qué es: bug de firmware del driver rtw89 (RTL8852BE / RTL8852BE-VT). Se manifiesta sobre todo a
40/80MHz. Desactivar power-save no basta; el corte desapareció al actualizar el firmware a v0.29.122.2.

Dejé el arreglo como script (con undo incluido) y la validación (60 min, 0 cortes, 400 Mbps):
https://github.com/kurosomlp/rtl8852be-5g-fix

Espero que le sirva a alguien más en este subred.
```

---

## 3) Fedora Forums (forums.fedoraproject.org)

**Título:** [Solución] Wi-Fi RTL8852BE se cae cada ~minuto en 5GHz (rtw89)

**Mensaje**

```
Saludos. Quiero compartir una solución que validé en mi equipo con Realtek RTL8852BE-VT (driver
rtw89_8852bte, kernel 7.0) y que afecta por igual en Fedora: cortes en la banda 5GHz con
"reason=3 locally_generated=1".

Diagnóstico hecho:
- Señal excelente (~-37 dBm), 0 retries, 0 beacon loss.
- Cortes con intervalos mecánicos (~60-65s).
=> bug de firmware del chip, no del distro.

La clave: actualizar el firmware rtw8852bt_fw.bin a v0.29.122.2 (además de desactivar power-save
y ASPM del driver con /etc/modprobe.d/rtw89.conf, y D3cold vía udev).

Dejé el fix en un script autocontenido y documentado por si ayuda a la comunidad Fedora:
https://github.com/kurosomlp/rtl8852be-5g-fix
(Validado: 5GHz 400 Mbps, 60 min sin cortes, monitoreo cada 4s.)

Quedo a la espera de probarlo en Fedora y recibir feedback. ¡Gracias!
```

---

## 4) Ask Ubuntu — como respuesta

**Respuesta**

```
El problema típico de "Wi-Fi se desconecta en 5GHz cada ~minuto" en chips Realtek RTL8852BE es
un efecto del driver rtw89, no de la señal ni del router. Se detecta por: reason=3
locally_generated=1, buena señal, sin retries/beacons perdidos y cortes a intervalos regulares.

Lo que funcionó (Ubuntu, kernel 7.0):
1. Desactivar power-save del driver (/etc/modprobe.d/rtw89.conf: disable_ps_mode, disable_aspm_*).
2. Desactivar D3cold vía udev.
3. Actualizar el firmware rtw8852bt_fw.bin a v0.29.122.2 (el punto clave).
4. Fijar banda 5GHz y regdomain US.

Automatizado y documentado en: https://github.com/kurosomlp/rtl8852be-5g-fix
```

---

## 5) Hacker News — Show HN

**Título**

```
Show HN: Fix para desconexiones en Wi-Fi 5GHz (Realtek RTL8852BE / rtw89) como script Linux
```

**Cuerpo**

```
Un bug de firmware del driver rtw89 hace que el chip Realtek RTL8852BE se desconecte solo cada
~60s en 5GHz ("reason=3 locally_generated=1") en cualquier distro Linux. No es señal ni router
(RSSI fuerte, 0 retries, 0 beacon loss).

Encontré que el sistema es actualizar el firmware a v0.29.122.2 (además de desactivar
power-save/ASPM/D3cold). Dejé un script que lo aplica, verifica y revierte, más mi medición:
5GHz 400 Mbps, 60 min, 0 caídas, monitoreado cada 4s.

https://github.com/kurosomlp/rtl8852be-5g-fix

Feedback bienvenido, en especial de otras distros.
```