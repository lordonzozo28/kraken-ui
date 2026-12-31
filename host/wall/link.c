/* The sockets of the link between the wall and its games (link.h). */
#include "link.h"

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>

#define NAME_MAX_LEN 24
/* Room for a burst of typing while the other end is busy. */
#define SOCKET_BYTES (64 * (int)sizeof(struct wall_msg) * 16)

int wall_name_ok(const char *name)
{
	size_t n = strlen(name);

	for (size_t i = 0; i < n; ++i)
		if (!isalnum((unsigned char)name[i]) && !strchr("-_", name[i]))
			return 0;
	return n && n <= NAME_MAX_LEN;
}

int wall_service(const char *name, char *out, size_t n)
{
	return wall_name_ok(name) &&
	       snprintf(out, n, "xi-wall%d.%s", WALL_VERSION, name) < (int)n;
}

/*
 * The wall types into games, so its folder must be ours and closed to
 * others.
 */
static int address(const char *name, struct sockaddr_un *a)
{
	char dir[256];
	struct stat st;
	size_t n = confstr(_CS_DARWIN_USER_TEMP_DIR, dir, sizeof(dir));

	if (!wall_name_ok(name) || !n || n + 16 > sizeof(dir))
		return 0;
	snprintf(dir + n - 1, sizeof(dir) - n + 1, "xi-wall%d", WALL_VERSION);
	mkdir(dir, 0700);
	if (lstat(dir, &st) || !S_ISDIR(st.st_mode) || st.st_uid != getuid() ||
	    (st.st_mode & 077))
		return 0;
	memset(a, 0, sizeof(*a));
	a->sun_family = AF_UNIX;
	return snprintf(a->sun_path, sizeof(a->sun_path), "%s/%s.sock", dir,
			name) < (int)sizeof(a->sun_path);
}

static void set_up(int fd)
{
	int one = 1, room = SOCKET_BYTES;

	fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK);
	fcntl(fd, F_SETFD, FD_CLOEXEC);
	setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
	setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &room, sizeof(room));
}

int wall_connect(const char *name)
{
	struct sockaddr_un a;
	int fd;

	if (!address(name, &a))
		return -1;
	fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0)
		return -1;
	set_up(fd);
	if (connect(fd, (struct sockaddr *)&a, sizeof(a))) {
		close(fd);
		return -1;
	}
	return fd;
}

int wall_listen(const char *name)
{
	struct sockaddr_un a;
	int fd = wall_connect(name);

	/* one that answers is a wall in use; a file alone was left by one */
	if (fd >= 0) {
		close(fd);
		return -1;
	}
	if (!address(name, &a))
		return -1;
	unlink(a.sun_path);
	fd = socket(AF_UNIX, SOCK_STREAM, 0);
	if (fd < 0)
		return -1;
	set_up(fd);
	if (bind(fd, (struct sockaddr *)&a, sizeof(a)) || listen(fd, 16)) {
		close(fd);
		return -1;
	}
	return fd;
}

int wall_accept(int listener)
{
	int fd = accept(listener, NULL, NULL);

	if (fd >= 0)
		set_up(fd);
	return fd;
}

static int would_block(void)
{
	return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ||
	       errno == ENOBUFS;
}

int wall_send(int fd, const struct wall_msg *m)
{
	const uint8_t *p = (const uint8_t *)m;
	size_t done = 0;

	while (done < sizeof(*m)) {
		ssize_t n = send(fd, p + done, sizeof(*m) - done, 0);

		if (n > 0) {
			done += (size_t)n;
			continue;
		}
		if (n == 0 || !would_block())
			return -1;
		if (!done)
			return 0;
		/* The rest must follow, or every later message is garbage. */
		usleep(200);
	}
	return 1;
}

int wall_recv(int fd, struct wall_reader *r, struct wall_msg *m)
{
	while (r->n < sizeof(*m)) {
		ssize_t n = recv(fd, r->buf + r->n, sizeof(*m) - r->n, 0);

		if (n > 0)
			r->n += (size_t)n;
		else
			return n < 0 && would_block() ? 0 : -1;
	}
	memcpy(m, r->buf, sizeof(*m));
	m->text[WALL_KEY_MAX] = 0;
	r->n = 0;
	return 1;
}
