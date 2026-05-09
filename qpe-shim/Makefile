# qte_fb_shim — LD_PRELOAD ioctl interceptor for Qt/Embedded 2.3.x on Linux 3.11
#
# По умолчанию строится armel EABI — будет работать через OABI_COMPAT
# в kernel'е 3.11.3-c3x00 (т.е. ld.so.2 загрузит его в OABI-чрут без проблем,
# так как ABI вызова syscall ioctl одинаков для OABI/EABI).
#
# Если нужен явный OABI — укажи CROSS=arm-cacko-linux-gnu- перед make.

CROSS    ?= arm-linux-gnueabi-
CC       := $(CROSS)gcc
CFLAGS   := -Wall -O2 -fPIC -shared -fvisibility=hidden
# Открываем только сам ioctl — остальное прячем
LDFLAGS  := -ldl

SRC := qte_fb_shim.c
OUT := qte_fb_shim.so

all: $(OUT)

$(OUT): $(SRC)
	$(CC) $(CFLAGS) -o $@ $< $(LDFLAGS) -Wl,--version-script=qte_fb_shim.ver

qte_fb_shim.ver:
	echo '{ global: ioctl; local: *; };' > $@

# Альтернативный таргет: build без version-script (старые toolchain'ы)
simple: $(SRC)
	$(CC) -Wall -O2 -fPIC -shared -o $(OUT) $< -ldl

# Сборка для armv5te без VFP/NEON, для совместимости с PXA270.
# -nostdlib + минимальные deps: shim не зависит от glibc 2.34 символов.
pxa: $(SRC)
	$(CC) -Wall -O2 -fPIC -shared -fvisibility=hidden \
	      -march=armv5te -mtune=xscale -msoft-float \
	      -nostdlib -fno-stack-protector -ffreestanding \
	      -o $(OUT) $<

clean:
	rm -f $(OUT) qte_fb_shim.ver

.PHONY: all simple pxa clean
