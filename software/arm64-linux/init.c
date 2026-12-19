/*
 * Minimal static /init for the ARM64 Linux boot acceptance test.
 *
 * The binary uses raw Linux syscalls only: it prints deterministic markers on
 * stdout (fd 1, wired to /dev/console by the kernel) and then requests
 * LINUX_REBOOT_CMD_POWER_OFF. On the generic platform the reboot reaches the
 * DTB syscon-poweroff node backed by the SiFive test finisher, which powers
 * off the simulated machine through the platform ShutdownSink.
 */

typedef long s64;

static inline s64 syscall1(s64 n, s64 a0) {
    register s64 x0 __asm__("x0") = a0;
    register s64 x8 __asm__("x8") = n;
    __asm__ volatile("svc #0" : "+r"(x0) : "r"(x8) : "memory");
    return x0;
}

static inline s64 syscall3(s64 n, s64 a0, s64 a1, s64 a2) {
    register s64 x0 __asm__("x0") = a0;
    register s64 x1 __asm__("x1") = a1;
    register s64 x2 __asm__("x2") = a2;
    register s64 x8 __asm__("x8") = n;
    __asm__ volatile("svc #0" : "+r"(x0) : "r"(x1), "r"(x2), "r"(x8) : "memory");
    return x0;
}

static inline s64 syscall4(s64 n, s64 a0, s64 a1, s64 a2, s64 a3) {
    register s64 x0 __asm__("x0") = a0;
    register s64 x1 __asm__("x1") = a1;
    register s64 x2 __asm__("x2") = a2;
    register s64 x3 __asm__("x3") = a3;
    register s64 x8 __asm__("x8") = n;
    __asm__ volatile("svc #0"
                     : "+r"(x0)
                     : "r"(x1), "r"(x2), "r"(x3), "r"(x8)
                     : "memory");
    return x0;
}

static void write_all(s64 fd, const char *buf, unsigned long len) {
    while (len > 0) {
        s64 n = syscall3(64, fd, (s64)buf, (s64)len);
        if (n <= 0)
            return;
        buf += n;
        len -= (unsigned long)n;
    }
}

static const char begin_msg[] = "RHETSIM_ARM64_INIT_BEGIN\n";
static const char ok_msg[] = "RHETSIM_ARM64_INIT_OK\n";
static const char fail_msg[] = "RHETSIM_ARM64_INIT_REBOOT_FAILED\n";

void _start(void) {
    write_all(1, begin_msg, sizeof(begin_msg) - 1);
    write_all(1, ok_msg, sizeof(ok_msg) - 1);
    /* LINUX_REBOOT_CMD_POWER_OFF invokes the DTB syscon-poweroff node. */
    s64 ret = syscall4(142, 0xfee1dead, 672274793, 0x4321fedc, 0);
    if (ret < 0)
        write_all(1, fail_msg, sizeof(fail_msg) - 1);
    for (;;)
        syscall1(101, 0); /* pause */
}
