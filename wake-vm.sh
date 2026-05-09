#!/bin/bash
set -e

PRLCTL=/usr/local/bin/prlctl
VM_UUID=$($PRLCTL list -a | grep -i debian | awk '{print $1}')

if [ -z "$VM_UUID" ]; then
    echo "Debian VM не найдена" >&2
    exit 1
fi

VM_NAME=$($PRLCTL list -a -o name --no-header -i "$VM_UUID" 2>/dev/null | head -1 || echo "$VM_UUID")
STATUS=$($PRLCTL status "$VM_UUID" | awk '{print $NF}')

case "$STATUS" in
    suspended|stopped|paused)
        echo "Запускаю VM $VM_UUID (status=$STATUS)..."
        $PRLCTL start "$VM_UUID"
        echo "Жду готовности SSH..."
        for i in $(seq 1 30); do
            if ssh -o ConnectTimeout=2 -o StrictHostKeyChecking=no parallels@10.211.55.4 "true" 2>/dev/null; then
                echo "SSH доступен после ${i}s"
                break
            fi
            sleep 1
        done
        ;;
    running)
        echo "VM уже работает"
        ;;
    *)
        echo "Неизвестный статус: $STATUS" >&2
        ;;
esac

echo "VM статус: $($PRLCTL status "$VM_UUID")"
echo "Uptime: $(ssh -o ConnectTimeout=3 parallels@10.211.55.4 'uptime' 2>/dev/null || echo 'SSH недоступен')"
