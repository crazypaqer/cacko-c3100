# Zaurus Remote Access Recipe

Current goal: the firmware image must be reachable from macOS without relying on the old OpenSSH daemon from Debian Squeeze/Cacko-era userland.

## What To Build Into The Image

Install Dropbear built for old armel/Squeeze:

```text
/usr/sbin/dropbear
/usr/bin/dropbearkey
/usr/bin/dbclient
/usr/bin/dropbearconvert
```

Known-good binaries are currently in:

```text
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/dropbear-armel-squeeze/
```

Build recipe:

```bash
ssh parallels@10.211.55.4 'bash /media/psf/zaurus/build_dropbear_armel_squeeze_in_vm.sh'
```

Expected ABI:

```text
ELF 32-bit LSB executable, ARM, EABI5
interpreter /lib/ld-linux.so.3
for GNU/Linux 2.6.18
NEEDED libc.so.6 only
dropbear/dbclient: GLIBC_2.4 only
dropbearkey/dropbearconvert: GLIBC_2.7 max
```

## Autostart Logic

After Wi-Fi is configured, run Dropbear instead of the old `/usr/sbin/sshd`:

```sh
killall sshd 2>/dev/null || true
killall dropbear 2>/dev/null || true
mkdir -p /etc/dropbear /var/run

[ -s /etc/dropbear/dropbear_ed25519_host_key ] || /usr/bin/dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key || true
[ -s /etc/dropbear/dropbear_ecdsa_host_key ] || /usr/bin/dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key || true
[ -s /etc/dropbear/dropbear_rsa_host_key ] || /usr/bin/dropbearkey -t rsa -s 2048 -f /etc/dropbear/dropbear_rsa_host_key || true

/usr/sbin/dropbear -E -R -p 22 -p 2222 &
```

Port `22` is the normal path. Port `2222` is a fallback if a stale daemon or host-side cache gets in the way.

## macOS Test Commands

```bash
ping 192.168.4.191
ssh root@192.168.4.191
ssh -p 2222 root@192.168.4.191
```

Password:

```text
zaurus
```

If SSH still fails, keep these non-SSH fallbacks in the dev image:

```bash
nc 192.168.4.191 2323
nc -w 20 192.168.4.191 2324
telnet 192.168.4.191 2326
```

Port meanings:

```text
2323: emergency /bin/sh via nc
2324: diagnostic dump
2325: gzip tar update receiver
2326: busybox telnetd shell
```
