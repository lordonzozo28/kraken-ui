/*
 * The link between games on one computer (ipc_link.h): macOS, Windows and
 * Linux.
 *
 * There is no server process. Each game has a file named after its process
 * id in a folder of the user's:
 *
 *	<temp folder>/xi-ipc1-<group>/<pid>.sock
 *
 * About once a second a game looks in the folder and connects to the games
 * it does not know. A connection carries messages one way, from the game
 * that made it, each after its size as a u32.
 *
 * On macOS and Linux the file is a Unix socket. On Windows it only marks the
 * game, and the connections are named pipes: Unix sockets need Windows 10
 * 1803, and Wine may lack them.
 *
 * The 1 in the folder's name is the protocol's version. Raise it when the
 * bytes change, here or in ipc.c.
 */
#include "ipc_link.h"

#if PLAT_MANY_GAMES

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#define pipe_t HANDLE
#define NO_PIPE INVALID_HANDLE_VALUE
#else
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#define pipe_t int
#define NO_PIPE (-1)
#endif

#include "../../runtime/portable/plat.h"
#include "../../runtime/runtime.h" /* rt_monotonic_ns */

#define IPC_PEERS 32
#define SCAN_NS 1000000000ull
#define RESCAN_NS 50000000ull
/* What a game that is not reading (a long zone load) may leave waiting. */
#define QUEUE_MAX (4u << 20)
#define HEAD 4 /* the size before each message */

struct buf {
	uint8_t *p;
	size_t n, cap;
};

struct conn {
	pipe_t s; /* NO_PIPE: the entry is free */
	uint32_t pid; /* g_out: who it goes to */
	int full; /* g_out: logged that messages are being dropped */
	struct buf b; /* g_out: not sent yet; g_in: not whole yet */
};

static char g_dir[320];
static uint32_t g_pid;
static pipe_t g_listen = NO_PIPE;
static struct conn g_out[IPC_PEERS], g_in[IPC_PEERS];
static uint64_t g_next_scan;
static int g_busy; /* a game had no free connection: look again soon */

/* ---- the system's side --------------------------------------------------- */

/*
 * Nothing here blocks. pipe_read and pipe_write return the bytes moved, 0
 * when they would have to wait, and -1 when the other end is gone.
 */

static int file_path(uint32_t pid, char *out, size_t n)
{
	return snprintf(out, n, "%s/%u.sock", g_dir, (unsigned int)pid) <
	       (int)n;
}

#ifdef _WIN32
static uint32_t own_pid(void)
{
	return GetCurrentProcessId();
}

static int alive(uint32_t pid)
{
	HANDLE h = OpenProcess(SYNCHRONIZE, FALSE, pid);
	int on = h && WaitForSingleObject(h, 0) == WAIT_TIMEOUT;

	if (h)
		CloseHandle(h);
	return on;
}

static int base_dir(char *out, size_t n)
{
	const char *d = getenv("LOCALAPPDATA");

	return d && *d && snprintf(out, n, "%s\\", d) < (int)n;
}

static int dir_make(const char *path)
{
	PlatStat st;

	plat_mkdir(path);
	return plat_stat(path, &st) && st.is_dir;
}

/* The folder's name is the group's, so it does for the pipe too. */
static void pipe_name(uint32_t pid, char *out, size_t n)
{
	snprintf(out, n, "\\\\.\\pipe\\%s-%u", strstr(g_dir, "xi-ipc"),
		 (unsigned int)pid);
}

static void pipe_close(pipe_t s)
{
	CloseHandle(s);
}

/*
 * A pipe instance waiting for its one client. Without a security descriptor
 * only this user and administrators can write to it.
 */
static pipe_t pipe_listen(const char *file)
{
	PlatFile *f = plat_file_open(file, PLAT_WRITE | PLAT_CREATE);
	char name[96];

	if (!f)
		return NO_PIPE;
	plat_file_close(f);
	pipe_name(g_pid, name, sizeof(name));
	return CreateNamedPipeA(
		name, PIPE_ACCESS_DUPLEX,
		PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_NOWAIT |
			PIPE_REJECT_REMOTE_CLIENTS,
		PIPE_UNLIMITED_INSTANCES, 65536, 65536, 0, NULL);
}

static pipe_t pipe_accept(void)
{
	pipe_t s = g_listen;
	char file[360];

	if (!ConnectNamedPipe(s, NULL) &&
	    GetLastError() != ERROR_PIPE_CONNECTED &&
	    GetLastError() != ERROR_NO_DATA) /* it came and went */
		return NO_PIPE;
	g_listen = file_path(g_pid, file, sizeof(file)) ? pipe_listen(file) :
							  NO_PIPE;
	return s;
}

static pipe_t pipe_connect(uint32_t pid, const char *file)
{
	DWORD mode = PIPE_READMODE_BYTE | PIPE_NOWAIT;
	char name[96];
	pipe_t s;

	(void)file;
	pipe_name(pid, name, sizeof(name));
	s = CreateFileA(name, GENERIC_READ | GENERIC_WRITE, 0, NULL,
			OPEN_EXISTING, 0, NULL);
	if (s == NO_PIPE)
		g_busy |= GetLastError() == ERROR_PIPE_BUSY;
	else
		SetNamedPipeHandleState(s, &mode, NULL, NULL);
	return s;
}

static int pipe_read(pipe_t s, void *p, size_t n)
{
	DWORD got = 0;

	if (ReadFile(s, p, (DWORD)n, &got, NULL))
		return (int)got;
	return GetLastError() == ERROR_NO_DATA ? 0 : -1;
}

static int pipe_write(pipe_t s, const void *p, size_t n)
{
	DWORD put = 0;

	/* a write larger than the pipe's buffer may be refused whole */
	if (WriteFile(s, p, n > 32768 ? 32768 : (DWORD)n, &put, NULL))
		return (int)put;
	return -1;
}

static int pipe_ended(pipe_t s)
{
	return !PeekNamedPipe(s, NULL, 0, NULL, NULL, NULL);
}
#else
static uint32_t own_pid(void)
{
	return (uint32_t)getpid();
}

static int alive(uint32_t pid)
{
	return !kill((pid_t)pid, 0) || errno != ESRCH;
}

static int base_dir(char *out, size_t n)
{
#ifdef __APPLE__
	/* $TMPDIR can differ between Finder and a shell. This does not. */
	size_t len = confstr(_CS_DARWIN_USER_TEMP_DIR, out, n);

	return len && len <= n;
#else
	const char *d = getenv("XDG_RUNTIME_DIR");

	if (d && *d)
		return snprintf(out, n, "%s/", d) < (int)n;
	return snprintf(out, n, "/tmp/%u-", (unsigned int)getuid()) < (int)n;
#endif
}

/*
 * Whoever can write to the sockets can type commands into the game, so the
 * folder must be ours and closed to others (/tmp is shared).
 */
static int dir_make(const char *path)
{
	struct stat st;

	mkdir(path, 0700);
	return !lstat(path, &st) && S_ISDIR(st.st_mode) &&
	       st.st_uid == getuid() && !(st.st_mode & 077);
}

static void pipe_close(pipe_t s)
{
	close(s);
}

static pipe_t pipe_new(const char *file, struct sockaddr_un *a)
{
	pipe_t s;

	memset(a, 0, sizeof(*a));
	a->sun_family = AF_UNIX;
	if (strlen(file) >= sizeof(a->sun_path))
		return NO_PIPE;
	strcpy(a->sun_path, file);
	s = socket(AF_UNIX, SOCK_STREAM, 0);
	if (s == NO_PIPE)
		return NO_PIPE;
	fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK);
	fcntl(s, F_SETFD, FD_CLOEXEC);
#ifdef SO_NOSIGPIPE
	int one = 1;

	setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif
	return s;
}

static pipe_t pipe_listen(const char *file)
{
	struct sockaddr_un a;
	pipe_t s = pipe_new(file, &a);

	remove(file); /* left by a dead game with our pid */
	if (s != NO_PIPE && (bind(s, (struct sockaddr *)&a, sizeof(a)) ||
			     listen(s, IPC_PEERS))) {
		close(s);
		return NO_PIPE;
	}
	return s;
}

static pipe_t pipe_accept(void)
{
	pipe_t s = accept(g_listen, NULL, NULL);

	if (s != NO_PIPE) {
		fcntl(s, F_SETFL, fcntl(s, F_GETFL) | O_NONBLOCK);
		fcntl(s, F_SETFD, FD_CLOEXEC);
	}
	return s;
}

static pipe_t pipe_connect(uint32_t pid, const char *file)
{
	struct sockaddr_un a;
	pipe_t s = pipe_new(file, &a);

	(void)pid;
	if (s != NO_PIPE && connect(s, (struct sockaddr *)&a, sizeof(a))) {
		g_busy |= errno == EAGAIN;
		close(s);
		return NO_PIPE;
	}
	return s;
}

static int would_block(void)
{
	return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR;
}

static int pipe_read(pipe_t s, void *p, size_t n)
{
	ssize_t got = recv(s, p, n, 0);

	if (got > 0)
		return (int)got;
	return got < 0 && would_block() ? 0 : -1;
}

static int pipe_write(pipe_t s, const void *p, size_t n)
{
#ifdef MSG_NOSIGNAL
	ssize_t put = send(s, p, n, MSG_NOSIGNAL);
#else
	ssize_t put = send(s, p, n, 0);
#endif

	if (put >= 0)
		return (int)put;
	return would_block() ? 0 : -1;
}

/* Nothing is ever sent back, so a read there only sees the end. */
static int pipe_ended(pipe_t s)
{
	char c;

	return pipe_read(s, &c, 1) < 0;
}
#endif

/* ---- connections --------------------------------------------------------- */

static int buf_add(struct buf *b, const void *p, size_t n)
{
	if (b->n + n > b->cap) {
		size_t cap = b->cap ? b->cap : 4096;
		uint8_t *q;

		while (cap < b->n + n)
			cap *= 2;
		q = realloc(b->p, cap);
		if (!q)
			return 0;
		b->p = q;
		b->cap = cap;
	}
	memcpy(b->p + b->n, p, n);
	b->n += n;
	return 1;
}

static void buf_drop(struct buf *b, size_t n)
{
	b->n -= n;
	memmove(b->p, b->p + n, b->n);
}

static void conn_close(struct conn *c)
{
	pipe_close(c->s);
	free(c->b.p);
	memset(c, 0, sizeof(*c));
	c->s = NO_PIPE;
}

static struct conn *conn_new(struct conn *list, pipe_t s)
{
	int i;

	for (i = 0; i < IPC_PEERS; ++i)
		if (list[i].s == NO_PIPE) {
			list[i].s = s;
			return &list[i];
		}
	pipe_close(s);
	return NULL;
}

static void listen_open(void)
{
	char file[360];

	if (g_listen != NO_PIPE)
		pipe_close(g_listen);
	g_listen = NO_PIPE;
	if (dir_make(g_dir) && file_path(g_pid, file, sizeof(file)))
		g_listen = pipe_listen(file);
}

static void peer_connect(uint32_t pid)
{
	char file[360];
	struct conn *c;
	pipe_t s;
	int i;

	for (i = 0; i < IPC_PEERS; ++i)
		if (g_out[i].s != NO_PIPE && g_out[i].pid == pid)
			return;
	if (!file_path(pid, file, sizeof(file)))
		return;
	s = pipe_connect(pid, file);
	if (s == NO_PIPE) {
		if (!alive(pid))
			remove(file);
		return;
	}
	c = conn_new(g_out, s);
	if (c)
		c->pid = pid;
}

static void scan(void)
{
	PlatDir *d;
	const char *name;
	int i, seen = 0;

	for (i = 0; i < IPC_PEERS; ++i)
		if (g_out[i].s != NO_PIPE && pipe_ended(g_out[i].s))
			conn_close(&g_out[i]);
	g_busy = 0;
	d = plat_dir_open(g_dir);
	while (d && (name = plat_dir_next(d))) {
		unsigned int pid;
		char end;

		if (sscanf(name, "%u.soc%c", &pid, &end) != 2 || end != 'k')
			continue;
		if (pid == g_pid)
			seen = 1;
		else
			peer_connect(pid);
	}
	if (d)
		plat_dir_close(d);
	/* the system clears old files out of the temp folder */
	if (!seen || g_listen == NO_PIPE)
		listen_open();
	g_next_scan = rt_monotonic_ns() + (g_busy ? RESCAN_NS : SCAN_NS);
}

static void flush(struct conn *c)
{
	size_t done = 0;

	while (done < c->b.n) {
		int n = pipe_write(c->s, c->b.p + done, c->b.n - done);

		if (n < 0) {
			conn_close(c);
			return;
		}
		if (!n)
			break;
		done += (size_t)n;
	}
	if (done) {
		buf_drop(&c->b, done);
		c->full = 0;
	}
}

/* ---- the link ------------------------------------------------------------ */

static int local_send(const void *msg, size_t size)
{
	uint8_t head[HEAD];
	int i, sent = 0;

	ipc_put32(head, (uint32_t)size);
	for (i = 0; i < IPC_PEERS; ++i) {
		struct conn *c = &g_out[i];
		size_t had = c->b.n;

		if (c->s == NO_PIPE)
			continue;
		if (had + HEAD + size > QUEUE_MAX) {
			if (!c->full)
				fprintf(stderr,
					"ipc: game %u is not reading, messages to it are dropped\n",
					(unsigned int)c->pid);
			c->full = 1;
			continue;
		}
		if (!buf_add(&c->b, head, HEAD) || !buf_add(&c->b, msg, size)) {
			c->b.n = had;
			continue;
		}
		sent++;
	}
	return sent;
}

/*
 * Hands over the whole messages. Returns 0 if the bytes make no sense. The
 * buffer cannot change under a handler: only receive() adds to it.
 */
static int parse(struct conn *c)
{
	size_t at = 0;

	while (c->b.n - at >= HEAD) {
		uint32_t size = ipc_get32(c->b.p + at);

		if (size > IPC_WIRE_MAX)
			return 0;
		if (c->b.n - at - HEAD < size)
			break;
		ipc_receive(c->b.p + at + HEAD, size);
		at += HEAD + (size_t)size;
	}
	if (at)
		buf_drop(&c->b, at);
	return 1;
}

static void receive(struct conn *c)
{
	char p[16384];
	size_t total = 0;
	int n = 0;

	/* the limit keeps one busy sender from holding up the frame */
	while (total < QUEUE_MAX) {
		n = pipe_read(c->s, p, sizeof(p));
		if (n <= 0)
			break;
		if (!buf_add(&c->b, p, (size_t)n)) {
			n = -1;
			break;
		}
		total += (size_t)n;
	}
	/* a game that quit may have left messages: read them, then close */
	if (!parse(c) || n < 0)
		conn_close(c);
}

static int local_open(uint32_t group)
{
	char base[280];
	int i;

	for (i = 0; i < IPC_PEERS; ++i)
		g_out[i].s = g_in[i].s = NO_PIPE;
	g_pid = own_pid();
	if (base_dir(base, sizeof(base))) {
		snprintf(g_dir, sizeof(g_dir), "%sxi-ipc1-%08x", base,
			 (unsigned int)group);
		listen_open();
	}
	if (g_listen == NO_PIPE) {
		fprintf(stderr, "ipc: cannot listen in %s\n", g_dir);
		return 0;
	}
	scan();
	return 1;
}

static void local_frame(void)
{
	pipe_t s;
	int i;

	while (g_listen != NO_PIPE && (s = pipe_accept()) != NO_PIPE) {
		conn_new(g_in, s);
		g_next_scan = 0; /* connect back without waiting */
	}
	if (rt_monotonic_ns() >= g_next_scan)
		scan();
	for (i = 0; i < IPC_PEERS; ++i)
		if (g_in[i].s != NO_PIPE)
			receive(&g_in[i]);
	for (i = 0; i < IPC_PEERS; ++i)
		if (g_out[i].s != NO_PIPE && g_out[i].b.n)
			flush(&g_out[i]);
}

static void local_close(void)
{
	char file[360];
	int i;

	for (i = 0; i < IPC_PEERS; ++i) {
		if (g_out[i].s != NO_PIPE && g_out[i].b.n)
			flush(&g_out[i]);
		if (g_out[i].s != NO_PIPE)
			conn_close(&g_out[i]);
		if (g_in[i].s != NO_PIPE)
			conn_close(&g_in[i]);
	}
	if (g_listen != NO_PIPE)
		pipe_close(g_listen);
	g_listen = NO_PIPE;
	if (file_path(g_pid, file, sizeof(file)))
		remove(file);
}

static int local_peers(void)
{
	int i, n = 0;

	for (i = 0; i < IPC_PEERS; ++i)
		n += g_out[i].s != NO_PIPE;
	return n;
}

const struct ipc_link ipc_local = {
	local_open, local_frame, local_send, local_peers, local_close,
};

#endif
