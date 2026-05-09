# Parallels VM access — quick reference

VM: **Debian GNU Linux 12.6 ARM64**
- UUID: `{10ee0ea1-af0f-447a-912b-e8423ace0152}`
- IP: `10.211.55.4` (Parallels NAT, lease likely persistent)
- User: `parallels` (passwordless sudo with `123wert`)
- Toolchain: `/bin/arm-linux-gnueabi-gcc` (gcc 12.2.0)
- Kernel sources: `/home/parallels/linux-2.6.32/`
- Build env: `make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi-`

## 1. Shared folder (recommended for file transfers)

VM-side mount: `/media/psf/zaurus/` ↔ Mac-side `~/Downloads/cacko-c3100/`

Already configured. Auto-mounted by prl_fsd when VM is up.

```bash
# Test from Mac:
prlctl exec "Debian GNU Linux 12.6 ARM64" "ls /media/psf/zaurus/" | head

# In VM, write to shared dir → file appears on Mac side instantly:
prlctl exec "Debian GNU Linux 12.6 ARM64" "echo hello > /media/psf/zaurus/test.txt"
cat ~/Downloads/cacko-c3100/test.txt
```

To remove the share:
```bash
prlctl set "Debian GNU Linux 12.6 ARM64" --shf-host-del zaurus
```

## 2. SSH (interactive shell, scp)

Passwordless via existing key (already set up):

```bash
ssh parallels@10.211.55.4
ssh parallels@10.211.55.4 'uname -a'
scp file parallels@10.211.55.4:/path/
scp parallels@10.211.55.4:/path/file ./
```

Suggested `~/.ssh/config` block to make it shorter:

```sshconfig
Host parallels-zaurus zaurus-vm
    HostName 10.211.55.4
    User parallels
    IdentityFile ~/.ssh/id_ed25519
    StrictHostKeyChecking accept-new
```

Then: `ssh zaurus-vm` etc.

## 3. prlctl exec (no SSH needed; works even before VM has network)

```bash
# One-shot command
prlctl exec "Debian GNU Linux 12.6 ARM64" "uname -a"

# Pipe a script through stdin
cat my-script.sh | prlctl exec "Debian GNU Linux 12.6 ARM64" "bash"

# Capture file
prlctl exec "Debian GNU Linux 12.6 ARM64" "cat /etc/os-release" > os-release.txt

# Run as root (sudo with password — guest must allow it)
prlctl exec "Debian GNU Linux 12.6 ARM64" "echo 123wert | sudo -S whoami"
```

Note: `prlctl exec` runs as the autologin user (`parallels`). Output is line-buffered, so **don't** rely on it for binary copy of large files — use shared folder or scp.

## 4. VM lifecycle

```bash
prlctl list -a                       # status of all VMs
prlctl start "Debian GNU Linux 12.6 ARM64"
prlctl stop  "Debian GNU Linux 12.6 ARM64"            # graceful shutdown
prlctl stop  "Debian GNU Linux 12.6 ARM64" --kill     # hard
prlctl suspend "Debian GNU Linux 12.6 ARM64"
prlctl resume  "Debian GNU Linux 12.6 ARM64"
```

## 5. Kernel build cycle (typical)

```bash
# On Mac — edit a config patch script:
$EDITOR ~/Downloads/cacko-c3100/kernel-2.6.32-config-fixes.sh

# Apply in VM, rebuild, copy result back via shared folder:
ssh zaurus-vm 'bash -s' <<'EOF'
cd /home/parallels/linux-2.6.32
sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh
yes "" | make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- -j$(nproc) zImage modules 2>&1 | tail -20
cp arch/arm/boot/zImage /media/psf/zaurus/built-modules/zImage-2.6.32-hybrid
echo done: $(ls -lh /media/psf/zaurus/built-modules/zImage-2.6.32-hybrid)
EOF
```

Build time on M-series Mac via Parallels: ~3-6 min for kernel + ~10 min for modules.

## 6. Pulling artifacts FROM VM (without shared folder)

```bash
# Single text file:
prlctl exec "Debian GNU Linux 12.6 ARM64" "cat /home/parallels/linux-2.6.32/.config" \
    > ~/Downloads/cacko-c3100/kernel-2.6.32.config

# Tar+pipe (binary safe):
prlctl exec "Debian GNU Linux 12.6 ARM64" "tar c -C /home/parallels/linux-2.6.32 arch/arm/boot/zImage" \
    | tar x -C ~/Downloads/cacko-c3100/built-modules/

# Or via scp / shared folder if VM is networked.
```

## 7. Useful checks

```bash
# Is VM up?
prlctl list -a | grep "Debian GNU Linux 12.6 ARM64"

# IP of VM:
prlctl exec "Debian GNU Linux 12.6 ARM64" "hostname -I" | awk '{print $1}'

# What's mounted from Mac:
prlctl exec "Debian GNU Linux 12.6 ARM64" "mount | grep prl_fsd"

# Disk free in VM:
prlctl exec "Debian GNU Linux 12.6 ARM64" "df -h /home /media/psf/zaurus"
```

## 8. Gotchas

- **Shared folder write performance** is ~2-5× slower than VM-native disk; for build trees keep sources in `/home/parallels/`, only put the .config patch and final `zImage` artifact on the share.
- **`prlctl exec` does not pass exit codes reliably** for chained commands; use `&&` / `||` inside the quoted string, not at the prlctl-call level.
- **`prlctl exec ... stdout`** mixes guest stderr into stdout sometimes — for clean text capture, redirect explicitly: `prlctl exec ... '... 2>/tmp/err'`.
- **VM IP can change** if Parallels DHCP lease expires after long suspend. If `10.211.55.4` stops working: `prlctl exec ... "hostname -I"` to re-discover.
