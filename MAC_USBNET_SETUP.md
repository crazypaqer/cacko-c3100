# Mac-сторона USB networking для Zaurus

После загрузки Z с обновлённой SD должно произойти:
1. Boot kernel `3.11.3-c3x00` (без `+`)
2. `/etc/modules` грузит `g_ether` → `usb0` появляется на Z с IP **192.168.2.2/24**
3. macOS видит Z как **CDC-ECM USB Ethernet** устройство → создаёт сетевой интерфейс `enX`

## Шаг 1. Подключить USB кабель Z → Mac

Сразу после загрузки Z (~30 сек) воткни sync-кабель в Z mini-USB и в Mac USB-A (или через адаптер).

## Шаг 2. Проверить что macOS увидела устройство

```sh
ifconfig | grep -B 2 -A 4 'flags=.*UP' | head -40
```

Ищи новый интерфейс `enX` (где X — номер, обычно **en7**, **en8** или подобный — зависит от текущих интерфейсов). Должен быть в `flags=8863<UP,...>` без IP.

Альтернативно:
```sh
networksetup -listallhardwareports | grep -B1 -A3 -i "rndis\|cdc\|gadget\|zaurus\|hardware port"
```

Должно появиться что-то типа:
```
Hardware Port: USB Ethernet
Device: enX
Ethernet Address: 0a:1b:2c:3d:4e:5f
```

## Шаг 3. Назначить Mac-стороне IP в той же подсети

Z = 192.168.2.2, Mac будет = 192.168.2.1 (gateway для Z):

```sh
sudo ifconfig enX 192.168.2.1 netmask 255.255.255.0 up
```

(замени `enX` на реальное имя из шага 2)

## Шаг 4. Проверить связь

```sh
ping -c 3 192.168.2.2
```

Должны идти ответы. Если да — SSH работает:
```sh
ssh root@192.168.2.2
# password: zaurus
```

## Шаг 5. Дать Z интернет через Mac (NAT)

Два варианта:

### Вариант A. macOS Internet Sharing (GUI, простейший)

1. Системные настройки → Общий доступ → Общий интернет
2. **Поделиться доступом из:** Wi-Fi (или Ethernet — твой основной)
3. **Для:** USB Ethernet (`enX`)
4. Включить чекбокс «Общий интернет»

Под капотом macOS включит `pf` (PFCTL) NAT-правило для `enX`. Z получит интернет автоматически (он уже знает gateway 192.168.2.1).

### Вариант B. Ручная настройка pf (без GUI)

Включи forwarding и NAT:

```sh
# 1. Enable IP forwarding
sudo sysctl -w net.inet.ip.forwarding=1

# 2. Determine your egress (uplink) interface, e.g. en0 (Wi-Fi):
EGRESS=en0
USB_IF=enX  # подставь реальный

# 3. Создай pf-правило:
sudo tee /etc/pf.anchors/zaurus-nat <<EOF
nat on $EGRESS from 192.168.2.0/24 to any -> ($EGRESS)
EOF

# 4. Загрузи anchor:
echo 'nat-anchor "zaurus-nat"' | sudo tee -a /etc/pf.conf
echo 'load anchor "zaurus-nat" from "/etc/pf.anchors/zaurus-nat"' | sudo tee -a /etc/pf.conf

# 5. Enable + reload pf:
sudo pfctl -e
sudo pfctl -f /etc/pf.conf
```

## Шаг 6. Проверить интернет на Z

После SSH'а на Z:
```sh
ping -c 3 8.8.8.8       # должно работать
ping -c 3 google.com    # DNS работает
apt-get update          # обновление пакетов
```

## Troubleshooting

- **`enX` не появляется на Mac** — Mac не распознал CDC-ECM. Возможно Z не загрузил `g_ether`. На Z: `dmesg | grep -i ether` — должны быть «using random self ethernet address», «g_ether gadget: high-speed config #1». Если нет — `modprobe g_ether` вручную.

- **MAC автоматически видит Z но без IP** — сначала `sudo ifconfig enX 192.168.2.1 netmask 255.255.255.0 up`. macOS Internet Sharing после включения сам назначает IP.

- **`ping 192.168.2.2` тайм-аут** — проверь `arp -an | grep 192.168.2`. Если MAC от Z (00:dc:c8 или подобный gadget MAC) видится — ARP работает, проблема в маршрутизации. Если нет — кабель/usb gadget не работает.

- **Internet работает только пока ping'аешь Mac, потом пропадает** — Mac засыпает / Wi-Fi отключается. Settings → Battery → не давать Mac засыпать когда подключён. Или используй вариант A (Internet Sharing) который держит NAT активным.

- **На Mac уже есть `192.168.2.0/24` подсеть** (например, домашний роутер) — конфликт. Либо смени её, либо смени Z-сторону на другой subnet (надо поменять `/etc/network/interfaces` на Z).
