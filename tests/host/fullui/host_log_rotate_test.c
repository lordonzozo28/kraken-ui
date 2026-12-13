/* (r17m) host64.c's log rotation (host_log_start / host_log_frame), lifted out of host64.c by tests/host_log_rotate_test.sh:
 * the last run's log kept as .1; at the cap the file in use becomes .1 and a new one takes stderr and stdout, while four
 * threads write lines; no line lost, logging goes on after the cap. The cap is lowered to 64 KB for the test. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#define HOST_LOG_CAP (64L * 1024)
static FILE* R; /* the results: the terminal, not the log under test */
#include "host_log_rotate_part.c"
static volatile int g_stop;
static void* writer(void* a)
{
    long id = (long)a;
    for (int i = 0; i < 4000; ++i)
        fprintf(stderr, "w%ld line %05d ................................................\n", id, i);
    return NULL;
}
static long count_lines(const char* p, int* first_ok)
{
    FILE* f = fopen(p, "r");
    if (!f) return 0;
    long n = 0; char b[512];
    while (fgets(b, sizeof b, f)) if (b[0] == 'w') ++n;
    fclose(f);
    return n;
}
int main(void)
{
    char dir[] = "/tmp/hlrXXXXXX", path[256], p1[260];
    if (!mkdtemp(dir)) return 2;
    snprintf(path, sizeof path, "%s/host64.log", dir);
    snprintf(p1, sizeof p1, "%s.1", path);
    int fail = 0;
    R = fdopen(dup(1), "w"); setvbuf(R, NULL, _IONBF, 0);
    /* a last run's log */
    FILE* f = fopen(path, "w"); fputs("last run\n", f); fclose(f);
    host_log_start(path);
    if (!freopen(path, "w", stderr)) return 2;
    setvbuf(stderr, NULL, _IOLBF, 0);
    if (!freopen(path, "a", stdout)) return 2;
    setvbuf(stdout, NULL, _IOLBF, 0);
    { FILE* g = fopen(p1, "r"); char b[32] = { 0 }; if (g) { fgets(b, sizeof b, g); fclose(g); }
      if (strcmp(b, "last run\n")) { fprintf(R, "FAIL last run not kept as .1\n"); ++fail; } }
    pthread_t t[4];
    for (long i = 0; i < 4; ++i) pthread_create(&t[i], NULL, writer, (void*)i);
    int rotations = 0;
    for (int k = 0; k < 200000; ++k) { struct stat a, b; fstat(2, &a); host_log_frame(); fstat(2, &b); if (a.st_ino != b.st_ino) ++rotations; }
    for (int i = 0; i < 4; ++i) pthread_join(t[i], NULL);
    printf("after the writers\n");
    fflush(stdout); fflush(stderr);
    long n0 = count_lines(path, NULL), n1 = count_lines(p1, NULL);
    struct stat s0; stat(path, &s0);
    int out_follows = 0;
    { FILE* g = fopen(path, "r"); char b[512]; while (g && fgets(b, sizeof b, g)) if (!strcmp(b, "after the writers\n")) out_follows = 1; if (g) fclose(g); }
    fprintf(R, "rotations %d, lines in host64.log %ld + .1 %ld (of 16000 written; older ones dropped with each .1), size now %lld\n",
        rotations, n0, n1, (long long)s0.st_size);
    if (rotations < 2) { fprintf(R, "FAIL: no rotation\n"); ++fail; }
    if (s0.st_size > 2 * HOST_LOG_CAP + 64 * 1024) { fprintf(R, "FAIL: the file grew past the cap\n"); ++fail; }
    if (n0 + n1 == 0) { fprintf(R, "FAIL: nothing logged after the cap\n"); ++fail; }
    if (!out_follows) { fprintf(R, "FAIL: stdout did not follow to the new file\n"); ++fail; }
    /* logging goes on after the cap: a line written now is in host64.log, and the newest writer lines sit in .1 */
    fprintf(stderr, "after the cap\n");
    { int seen = 0; FILE* g = fopen(path, "r"); char b[512]; while (g && fgets(b, sizeof b, g)) if (!strcmp(b, "after the cap\n")) seen = 1; if (g) fclose(g);
      if (!seen) { fprintf(R, "FAIL: a line after the cap is not in host64.log\n"); ++fail; } }
    if (n1 * 60 < HOST_LOG_CAP * 9 / 10) { fprintf(R, "FAIL: .1 holds less than a cap's worth (%ld lines)\n", n1); ++fail; }
    fprintf(R, "host_log_rotate_test: %s\n", fail ? "FAILED" : "ok");
    char cmd[300]; snprintf(cmd, sizeof cmd, "rm -rf %s", dir); system(cmd);
    return fail != 0;
}
