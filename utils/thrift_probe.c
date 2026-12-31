// thrift_probe.c — connect an AF_UNIX socket, send a request blob, hexdump the response.
// Interpreter-independent (the HU app-CPU has no python/socat); static so it runs on the HU's
// aarch64 Linux 3.18 regardless of libc. BUILD ON THE PI:  gcc -Wall -Wextra -static -O2 -o thrift_probe thrift_probe.c
// RUN ON THE HU (root):  ./thrift_probe /run/thriftme/<socket> /tmp/req.bin [timeout_s]
#include <errno.h>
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
    size_t n = fread(buf, 1, sizeof buf, f);
    if (ferror(f)) { perror("fread"); fclose(f); return 3; }
    if (n == sizeof buf) {
        int extra = fgetc(f);
        if (ferror(f)) { perror("fgetc"); fclose(f); return 3; }
        if (extra != EOF) {
            fprintf(stderr, "req: file exceeds max size (%zu bytes)\n", sizeof buf);
            fclose(f);
            return 3;
        }
    }
    fclose(f);

    long to = 5;
    if (argc > 3) {
        if (argv[3][0] < '0' || argv[3][0] > '9') {
            fprintf(stderr, "invalid timeout_s: %s (expected 1..3600)\n", argv[3]);
            return 2;
        }
        char *end = NULL;
        errno = 0;
        long parsed = strtol(argv[3], &end, 10);
        if (errno != 0 || end == argv[3] || *end != '\0' || parsed <= 0 || parsed > 3600) {
            fprintf(stderr, "invalid timeout_s: %s (expected 1..3600)\n", argv[3]);
            return 2;
        }
        to = parsed;
    }

    struct sockaddr_un a;
    size_t splen = strlen(sp);
    if (splen == 0) {
        fprintf(stderr, "connect: sun_path empty\n");
        return 5;
    }
    if (splen >= sizeof a.sun_path) {
        fprintf(stderr, "connect: socket path too long (%zu >= %zu)\n", splen, sizeof a.sun_path);
        return 5;
    }

    int fd = socket(AF_UNIX, SOCK_STREAM, 0); if (fd < 0) { perror("socket"); return 4; }
    memset(&a, 0, sizeof a); a.sun_family = AF_UNIX;
    memcpy(a.sun_path, sp, splen + 1);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) < 0) { perror("connect"); close(fd); return 5; }

    struct timeval tv;
    tv.tv_sec = to;
    tv.tv_usec = 0;
    if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof tv) < 0) {
        perror("setsockopt(SO_RCVTIMEO)");
        close(fd);
        return 4;
    }
    if (setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof tv) < 0) {
        perror("setsockopt(SO_SNDTIMEO)");
        close(fd);
        return 4;
    }

    size_t sent = 0;
    while (sent < n) {
        ssize_t w = send(fd, buf + sent, n - sent, MSG_NOSIGNAL);
        if (w < 0) {
            if (errno == EINTR) continue;
            perror("send");
            close(fd);
            return 6;
        }
        if (w == 0) {
            fprintf(stderr, "send: unexpected zero-byte send\n");
            close(fd);
            return 6;
        }
        sent += (size_t)w;
    }

    static unsigned char r[262144];
    size_t total = 0;
    int read_err = 0;
    while (total < sizeof r) {
        ssize_t k = read(fd, r + total, sizeof r - total);
        if (k > 0) {
            total += (size_t)k;
            continue;
        }
        if (k == 0) break;
        if (errno == EINTR) continue;
        if (errno == EAGAIN || errno == EWOULDBLOCK) break;
        perror("read");
        read_err = 1;
        break;
    }

    printf("RESP_BYTES=%zu\n", total);
    printf("HEX=");
    for (size_t i = 0; i < total; i++) printf("%02x", r[i]);
    printf("\nASCII=");
    for (size_t i = 0; i < total; i++) { unsigned char c = r[i]; putchar((c >= 32 && c < 127) ? c : '.'); }
    printf("\n");
    close(fd);
    return (read_err && total == 0) ? 7 : 0;
}
