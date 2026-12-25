/* ncshell: minimal static TCP shell server for aarch64, raw syscalls, no libc.
   Listens on 0.0.0.0:2323, forks /bin/sh per connection. Stage-1 test only. */
typedef long i64;
static i64 sys6(i64 n, i64 a, i64 b, i64 c, i64 d, i64 e, i64 f) {
    register i64 x8 __asm__("x8") = n;
    register i64 x0 __asm__("x0") = a;
    register i64 x1 __asm__("x1") = b;
    register i64 x2 __asm__("x2") = c;
    register i64 x3 __asm__("x3") = d;
    register i64 x4 __asm__("x4") = e;
    register i64 x5 __asm__("x5") = f;
    __asm__ volatile("svc 0" : "+r"(x0) : "r"(x8), "r"(x1), "r"(x2), "r"(x3), "r"(x4), "r"(x5) : "memory");
    return x0;
}
#define SYS_dup3 24
#define SYS_close 57
#define SYS_exit 93
#define SYS_setsid 157
#define SYS_socket 198
#define SYS_bind 200
#define SYS_listen 201
#define SYS_accept 202
#define SYS_setsockopt 208
#define SYS_clone 220
#define SYS_execve 221

struct sockaddr_in {
    unsigned short sin_family;
    unsigned short sin_port; /* network byte order */
    unsigned int sin_addr;
    char sin_zero[8];
};

void _start(void) {
    i64 s = sys6(SYS_socket, 2 /*AF_INET*/, 1 /*SOCK_STREAM*/, 0, 0, 0, 0);
    if (s < 0) sys6(SYS_exit, 1, 0, 0, 0, 0, 0);
    int one = 1;
    sys6(SYS_setsockopt, s, 1 /*SOL_SOCKET*/, 2 /*SO_REUSEADDR*/, (i64)&one, 4, 0);
    struct sockaddr_in addr = {0};
    addr.sin_family = 2;
    addr.sin_port = 0x1309; /* 2323 = 0x0913, byte-swapped */
    addr.sin_addr = 0;
    if (sys6(SYS_bind, s, (i64)&addr, sizeof(addr), 0, 0, 0) < 0)
        sys6(SYS_exit, 2, 0, 0, 0, 0, 0);
    if (sys6(SYS_listen, s, 5, 0, 0, 0, 0) < 0)
        sys6(SYS_exit, 3, 0, 0, 0, 0, 0);
    for (;;) {
        i64 c = sys6(SYS_accept, s, 0, 0, 0, 0, 0);
        if (c < 0) continue;
        i64 pid = sys6(SYS_clone, 17 /*SIGCHLD*/, 0, 0, 0, 0, 0);
        if (pid == 0) {
            sys6(SYS_setsid, 0, 0, 0, 0, 0, 0);
            sys6(SYS_dup3, c, 0, 0, 0, 0, 0);
            sys6(SYS_dup3, c, 1, 0, 0, 0, 0);
            sys6(SYS_dup3, c, 2, 0, 0, 0, 0);
            if (c > 2) sys6(SYS_close, c, 0, 0, 0, 0, 0);
            sys6(SYS_close, s, 0, 0, 0, 0, 0);
            char *argv[] = {"/bin/sh", "-i", 0};
            char *envp[] = {"PATH=/bin:/sbin:/usr/bin", "PS1=mous-mi9# ", "TERM=vt100", "HOME=/", 0};
            sys6(SYS_execve, (i64)"/bin/sh", (i64)argv, (i64)envp, 0, 0, 0);
            sys6(SYS_exit, 127, 0, 0, 0, 0, 0);
        }
        sys6(SYS_close, c, 0, 0, 0, 0, 0);
    }
}
