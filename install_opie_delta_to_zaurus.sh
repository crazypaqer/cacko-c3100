#!/usr/bin/env bash
set -euo pipefail

HOST="${HOST:-192.168.4.191}"
PASS="${PASS:-zaurus}"
DELTA="${1:-$(ls -t codex-builds/opie-delta-*.tgz 2>/dev/null | head -1)}"

if [[ -z "${DELTA:-}" || ! -f "$DELTA" ]]; then
  echo "delta archive not found; run ./make_opie_delta.sh first" >&2
  exit 1
fi

SSH_OPTS=(
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o ConnectTimeout=8
  -o ServerAliveInterval=2
  -o ServerAliveCountMax=1
  -o KexAlgorithms=+diffie-hellman-group1-sha1
  -o HostKeyAlgorithms=+ssh-rsa
  -o PubkeyAcceptedAlgorithms=+ssh-rsa
)

sshpass -p "$PASS" ssh "${SSH_OPTS[@]}" "root@$HOST" "
set -e
rm -f /tmp/opie-delta-*.tgz
tar -xzf - -C /
chmod 755 /qpe-launch-host.sh /root/autowifi.sh /usr/local/sbin/opie-restart /usr/local/sbin/zaurus-status 2>/dev/null || true
find /opt/QtPalmtop /home/zaurus -name '._*' -delete 2>/dev/null || true
/usr/local/sbin/opie-restart
/usr/local/sbin/zaurus-status | sed -n '1,120p'
" < "$DELTA"
