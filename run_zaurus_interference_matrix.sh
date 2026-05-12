#!/usr/bin/env bash
set -euo pipefail

HOST="${HOST:-192.168.4.191}"
PASS="${PASS:-zaurus}"
OUTDIR="${1:-artifacts/zaurus-interference-$(date +%Y%m%d-%H%M%S)}"
TESTS="${TESTS:-disk-read disk-write cpu-hash wifi-rx wifi-tx mixed-local}"
WIFI_MB="${WIFI_MB:-64}"
DISK_MB="${DISK_MB:-64}"
TMP_MB="${TMP_MB:-24}"
CPU_SECS="${CPU_SECS:-15}"

mkdir -p "$OUTDIR"

SSH_OPTS=(
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o ConnectTimeout=8
  -o KexAlgorithms=+diffie-hellman-group1-sha1
  -o HostKeyAlgorithms=+ssh-rsa
  -o PubkeyAcceptedAlgorithms=+ssh-rsa
)

rssh() {
  sshpass -p "$PASS" ssh "${SSH_OPTS[@]}" "root@$HOST" "$@"
}

ping_monitor() {
  while true; do
    if ping -c 1 -W 1 "$HOST" >/dev/null 2>&1; then
      echo "$(date '+%H:%M:%S') PING OK"
    else
      echo "$(date '+%H:%M:%S') PING FAIL"
    fi
    sleep 1
  done
}

capture_meta() {
  local prefix="$1"
  rssh "/usr/local/sbin/zaurus-stress status" >"$OUTDIR/${prefix}-status.txt" 2>&1 || true
}

run_disk_read() {
  rssh "/usr/local/sbin/zaurus-stress disk-read $DISK_MB /dev/mmcblk0p2"
}

run_disk_write() {
  rssh "/usr/local/sbin/zaurus-stress disk-write-tmp $TMP_MB"
}

run_cpu_hash() {
  rssh "/usr/local/sbin/zaurus-stress cpu-hash $CPU_SECS /opt/QtPalmtop/bin/qpe"
}

run_mixed_local() {
  rssh "/usr/local/sbin/zaurus-stress mixed-local 2"
}

run_wifi_rx() {
  dd if=/dev/zero bs=1M count="$WIFI_MB" 2>/dev/null | \
    sshpass -p "$PASS" ssh "${SSH_OPTS[@]}" "root@$HOST" 'dd of=/dev/null bs=1M'
}

run_wifi_tx() {
  rssh "dd if=/dev/zero bs=1M count=$WIFI_MB 2>/dev/null" | dd of=/dev/null bs=1M
}

run_one() {
  local name="$1"
  echo "== $name =="
  capture_meta "${name}-before"
  case "$name" in
    disk-read) run_disk_read ;;
    disk-write) run_disk_write ;;
    cpu-hash) run_cpu_hash ;;
    mixed-local) run_mixed_local ;;
    wifi-rx) run_wifi_rx ;;
    wifi-tx) run_wifi_tx ;;
    *)
      echo "unknown test: $name" >&2
      return 2
      ;;
  esac >"$OUTDIR/${name}.log" 2>&1 || true
  capture_meta "${name}-after"
}

ping_monitor >"$OUTDIR/ping.log" 2>&1 &
PING_PID=$!
trap 'kill "$PING_PID" 2>/dev/null || true' EXIT

{
  echo "HOST=$HOST"
  echo "TESTS=$TESTS"
  echo "WIFI_MB=$WIFI_MB DISK_MB=$DISK_MB TMP_MB=$TMP_MB CPU_SECS=$CPU_SECS"
  date
} >"$OUTDIR/meta.txt"

for test in $TESTS; do
  run_one "$test"
done

echo "$OUTDIR"
