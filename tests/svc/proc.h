/*
 * Other processes for the tests of what games share: each test starts
 * itself again as the other game. A test includes this once.
 */
#ifndef XI_TESTS_PROC_H
#define XI_TESTS_PROC_H

#include <stdio.h>
#include <stdlib.h>

#ifdef _WIN32
#include <windows.h>
#include <process.h>
#define proc_t intptr_t
#define getpid _getpid
#else
#include <signal.h>
#include <sys/wait.h>
#include <unistd.h>
#define proc_t pid_t
#endif

#ifdef _WIN32
static void sleep_1ms(void)
{
	Sleep(1);
}

static DWORD WINAPI give_up(void *arg)
{
	(void)arg;
	Sleep(20000);
	fprintf(stderr, "test: stuck\n");
	_exit(3);
}

static void time_limit(void)
{
	CreateThread(NULL, 0, give_up, NULL, 0, NULL);
}

static proc_t spawn(const char *self, const char *group, const char *reads)
{
	return _spawnl(_P_NOWAIT, self, self, group, reads, NULL);
}

static void end(proc_t p)
{
	TerminateProcess((HANDLE)p, 1);
	WaitForSingleObject((HANDLE)p, INFINITE);
	CloseHandle((HANDLE)p);
}

static int exit_code(proc_t p)
{
	int code = -1;

	_cwait(&code, p, 0);
	return code;
}
#else
static void sleep_1ms(void)
{
	usleep(1000);
}

static void time_limit(void)
{
	alarm(20);
}

static proc_t spawn(const char *self, const char *group, const char *reads)
{
	pid_t pid = fork();

	if (!pid) {
		execl(self, self, group, reads, (char *)NULL);
		_exit(127);
	}
	return pid;
}

static void end(proc_t p)
{
	kill(p, SIGKILL);
	waitpid(p, NULL, 0);
}

static int exit_code(proc_t p)
{
	int st;

	return waitpid(p, &st, 0) == p && WIFEXITED(st) ? WEXITSTATUS(st) : -1;
}
#endif

#endif
