// thrift_probe.c — connect an AF_UNIX socket, send a request blob, hexdump the response.
// Interpreter-independent (the HU app-CPU has no python/socat); static so it runs on the HU's
// aarch64 Linux 3.18 regardless of libc. BUILD ON THE PI:  gcc -static -O2 -o thrift_probe thrift_probe.c
// RUN ON THE HU (root):  ./thrift_probe /run/thriftme/<socket> /tmp/req.bin [timeout_s]
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/time.h>

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: %s <unix_socket> <req_file> [timeout_s]\n", argv[0]); return 2; }
    const char *sp = argv[1];
    FILE *f = fopen(argv[2], "rb"); if (!f) { perror("req"); return 3; }
    static unsigned char buf[65536];
    size_t n = fread(buf, 1, sizeof buf, f); fclose(f);
    int to = argc > 3 ? atoi(argv[3]) : 5;

    int fd = socket(AF_UNIX, SOCK_STREAM, 0); if (fd < 0) { perror("socket"); return 4; }
    struct sockaddr_un a; memset(&a, 0, sizeof a); a.sun_family = AF_UNIX;
    strncpy(a.sun_path, sp, sizeof a.sun_path - 1);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) < 0) { perror("connect"); return 5; }

    struct timeval tv = { to, 0 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv);
    if (write(fd, buf, n) != (ssize_t)n) { perror("write"); return 6; }

    static unsigned char r[262144];
    ssize_t total = 0, k;
    while (total < (ssize_t)sizeof r && (k = read(fd, r + total, sizeof r - total)) > 0) total += k;

    printf("RESP_BYTES=%zd\n", total);
    printf("HEX=");
    for (ssize_t i = 0; i < total; i++) printf("%02x", r[i]);
    printf("\nASCII=");
    for (ssize_t i = 0; i < total; i++) { unsigned char c = r[i]; putchar((c >= 32 && c < 127) ? c : '.'); }
    printf("\n");
    close(fd);
    return 0;
}
