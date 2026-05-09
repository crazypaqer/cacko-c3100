/*
 * qte_fb_shim.c — LD_PRELOAD shim для запуска Qt/Embedded 2.3.x (QPe) на
 * Linux 3.11.3 framebuffer. Перехватывает ioctl на /dev/fb*, подменяет
 * результаты mode-setting вызовов которые fb_pxa в 3.11 отказывается
 * принимать (FBIOPUT_VSCREENINFO возвращает EINVAL из pxafb_check_var).
 *
 * Версия 2: минимальные зависимости.
 *   - Не использует dlsym / RTLD_NEXT (чтобы избежать GLIBC_2.34 symbols).
 *   - Прямой syscall(SYS_ioctl, ...) вместо libc обёртки.
 *   - Минимальный set глобальных deps: только ARM EABI syscall convention.
 *   - Совместимо со starym Cacko glibc 2.2.2 (через kernel ABI).
 *
 * Сборка с современным armel toolchain'ом:
 *   arm-linux-gnueabi-gcc -Wall -O2 -fPIC -shared \
 *       -march=armv5te -nostdlib -fno-stack-protector \
 *       -o qte_fb_shim.so qte_fb_shim.c
 *
 * Применение в chroot:
 *   LD_PRELOAD=/usr/lib/qte_fb_shim.so /usr/QtPalmtop.rom/bin/qpe -qws
 *
 * Логирование: запись в /tmp/qte_fb_shim.log (только если файл существует
 * на старте — touch /tmp/qte_fb_shim.log чтобы включить).
 */

#include <linux/fb.h>

/* ───── минимальные типы и константы ───── */

typedef unsigned int   __u32;
typedef int            __s32;
typedef unsigned short __u16;
typedef long           ssize_t;
typedef long           off_t;

/* ───── ARM EABI syscall numbers (Linux ARM) ───── */

#define __NR_SYSCALL_BASE 0
#define __NR_write        (__NR_SYSCALL_BASE + 4)
#define __NR_open         (__NR_SYSCALL_BASE + 5)
#define __NR_close        (__NR_SYSCALL_BASE + 6)
#define __NR_ioctl        (__NR_SYSCALL_BASE + 54)
#define __NR_fstat        (__NR_SYSCALL_BASE + 108)
#define __NR_fstat64      (__NR_SYSCALL_BASE + 197)

#define O_WRONLY 1
#define O_APPEND 02000

/* ───── ARM EABI inline syscall ───── */

static inline long _syscall3(int nr, long a, long b, long c)
{
    register long r7 __asm__("r7") = nr;
    register long r0 __asm__("r0") = a;
    register long r1 __asm__("r1") = b;
    register long r2 __asm__("r2") = c;
    __asm__ volatile ("svc 0"
        : "+r"(r0)
        : "r"(r7), "r"(r1), "r"(r2)
        : "memory");
    return r0;
}

static inline long _syscall1(int nr, long a)
{
    register long r7 __asm__("r7") = nr;
    register long r0 __asm__("r0") = a;
    __asm__ volatile ("svc 0"
        : "+r"(r0)
        : "r"(r7)
        : "memory");
    return r0;
}

/* ───── ленивый log в /tmp/qte_fb_shim.log ───── */

static int log_fd = -2;  /* -2 = uninitialized, -1 = disabled, >=0 = open */

static void log_open_once(void)
{
    if (log_fd != -2) return;
    /* open("/tmp/qte_fb_shim.log", O_WRONLY|O_APPEND, 0) */
    long fd = _syscall3(__NR_open, (long)"/tmp/qte_fb_shim.log",
                        O_WRONLY | O_APPEND, 0);
    log_fd = (fd >= 0) ? (int)fd : -1;
}

static int my_strlen(const char *s)
{
    int n = 0;
    while (s[n]) n++;
    return n;
}

static char *my_utoa(unsigned int v, char *buf)
{
    /* записывает v в десятичной форме в buf, возвращает указатель на конец */
    char tmp[16];
    int n = 0;
    if (v == 0) { *buf++ = '0'; return buf; }
    while (v) { tmp[n++] = '0' + (v % 10); v /= 10; }
    while (n--) *buf++ = tmp[n];
    return buf;
}

static char *my_xtoa(unsigned int v, char *buf)
{
    static const char hex[] = "0123456789abcdef";
    char tmp[16];
    int n = 0;
    if (v == 0) { *buf++ = '0'; return buf; }
    while (v) { tmp[n++] = hex[v & 15]; v >>= 4; }
    while (n--) *buf++ = tmp[n];
    return buf;
}

static void shim_log_event(const char *event, unsigned long code,
                           int xres, int yres, int bpp, int err)
{
    log_open_once();
    if (log_fd < 0) return;
    char buf[256];
    char *p = buf;
    int n;
    /* "qte_fb_shim: <event> code=0x<hex> xres=<u> yres=<u> bpp=<u> err=<i>\n" */
    n = my_strlen("qte_fb_shim: "); for (int i = 0; i < n; i++) *p++ = "qte_fb_shim: "[i];
    n = my_strlen(event); for (int i = 0; i < n; i++) *p++ = event[i];
    *p++ = ' '; *p++ = 'c'; *p++ = 'o'; *p++ = 'd'; *p++ = 'e'; *p++ = '=';
    *p++ = '0'; *p++ = 'x'; p = my_xtoa((unsigned)code, p);
    if (xres >= 0) {
        *p++ = ' '; *p++ = 'x'; *p++ = '='; p = my_utoa(xres, p);
        *p++ = ' '; *p++ = 'y'; *p++ = '='; p = my_utoa(yres, p);
        *p++ = ' '; *p++ = 'b'; *p++ = 'p'; *p++ = 'p'; *p++ = '=';
        p = my_utoa(bpp, p);
    }
    if (err) {
        *p++ = ' '; *p++ = 'e'; *p++ = 'r'; *p++ = 'r'; *p++ = '=';
        if (err < 0) { *p++ = '-'; err = -err; }
        p = my_utoa(err, p);
    }
    *p++ = '\n';
    _syscall3(__NR_write, log_fd, (long)buf, p - buf);
}

/* ───── кэшированные данные framebuffer ───── */

static struct fb_var_screeninfo cached_vinfo;
static int have_cached_vinfo = 0;

/* ───── хелпер: проверить fd на framebuffer ─────
 *
 * Используем fstat64 (через linux syscall, не glibc обёртку) и проверяем
 * st_rdev major == 29.
 */

struct kernel_stat64 {
    unsigned long long st_dev;
    unsigned char  __pad0[4];
    unsigned long  __st_ino;
    unsigned int   st_mode;
    unsigned int   st_nlink;
    unsigned int   st_uid;
    unsigned int   st_gid;
    unsigned long long st_rdev;
    unsigned char  __pad3[4];
    long long      st_size;
    unsigned long  st_blksize;
    unsigned long long st_blocks;
    unsigned long  st_atime_;
    unsigned long  st_atime_nsec;
    unsigned long  st_mtime_;
    unsigned long  st_mtime_nsec;
    unsigned long  st_ctime_;
    unsigned long  st_ctime_nsec;
    unsigned long long st_ino;
};

static int is_fb_fd(int fd)
{
    struct kernel_stat64 st;
    long r = _syscall3(__NR_fstat64, fd, (long)&st, 0);
    if (r != 0) return 0;
    /* mode S_IFCHR == 020000 */
    if ((st.st_mode & 0170000) != 0020000) return 0;
    /* major(rdev) == 29 → MAJOR(rdev) = (rdev >> 8) & 0xfff
     * на старых Linux: MAJOR(rdev) = (rdev >> 8) & 0xff
     * fb's major=29, оба варианта дают 29.
     */
    unsigned int rdev = (unsigned int)st.st_rdev;
    unsigned int maj  = (rdev >> 8) & 0xfff;
    return maj == 29;
}

/* ───── публичный ioctl override ───── */

/* Прототип: ioctl(int fd, unsigned long request, void *arg)
 * variadic — но на ARM EABI для одного void* arg всё работает
 * как обычный 3-arg вызов.
 */

__attribute__((visibility("default")))
int ioctl(int fd, unsigned long req, void *arg)
{
    long ret;
    int errcode;

    if (!is_fb_fd(fd)) {
        ret = _syscall3(__NR_ioctl, fd, (long)req, (long)arg);
        if (ret < 0) {
            errcode = (int)-ret;
            /* установить errno вручную? Без libc errno не работает.
             * Оставим: код возврата отрицательный — это контракт kernel,
             * но glibc возвращает -1 и errno. Имитируем glibc:
             */
            return -1;  /* errno не установлен — но Qt2 в основном
                           проверяет ret<0, не errno точно */
        }
        return (int)ret;
    }

    switch (req) {
    case FBIOGET_VSCREENINFO: {
        ret = _syscall3(__NR_ioctl, fd, (long)req, (long)arg);
        if (ret == 0 && arg) {
            struct fb_var_screeninfo *v = (struct fb_var_screeninfo *)arg;
            for (unsigned i = 0; i < sizeof(cached_vinfo); i++)
                ((char*)&cached_vinfo)[i] = ((char*)v)[i];
            have_cached_vinfo = 1;
            shim_log_event("FBIOGET_VSCREENINFO", req,
                           v->xres, v->yres, v->bits_per_pixel, 0);
        } else {
            shim_log_event("FBIOGET_VSCREENINFO_FAIL", req,
                           -1, -1, -1, (int)ret);
        }
        return (ret == 0) ? 0 : -1;
    }

    case FBIOPUT_VSCREENINFO: {
        struct fb_var_screeninfo *v = (struct fb_var_screeninfo *)arg;
        if (!arg) return -1;
        ret = _syscall3(__NR_ioctl, fd, (long)req, (long)arg);
        if (ret == 0) {
            for (unsigned i = 0; i < sizeof(cached_vinfo); i++)
                ((char*)&cached_vinfo)[i] = ((char*)v)[i];
            have_cached_vinfo = 1;
            shim_log_event("FBIOPUT_VSCREENINFO_OK", req,
                           v->xres, v->yres, v->bits_per_pixel, 0);
            return 0;
        }
        /* ядро отказало — врём про успех */
        shim_log_event("FBIOPUT_VSCREENINFO_FAKED", req,
                       v->xres, v->yres, v->bits_per_pixel, (int)ret);
        if (have_cached_vinfo) {
            for (unsigned i = 0; i < sizeof(cached_vinfo); i++)
                ((char*)v)[i] = ((char*)&cached_vinfo)[i];
        }
        return 0;
    }

    case FBIOPAN_DISPLAY: {
        ret = _syscall3(__NR_ioctl, fd, (long)req, (long)arg);
        if (ret < 0) {
            shim_log_event("FBIOPAN_DISPLAY_FAKED", req,
                           -1, -1, -1, (int)ret);
            return 0;
        }
        return 0;
    }

    default: {
        ret = _syscall3(__NR_ioctl, fd, (long)req, (long)arg);
        if (ret < 0) return -1;
        return (int)ret;
    }
    }
}
