// SPDX-License-Identifier: CC-BY-NC-4.0
/*
 * Step 2. One writer and one reader on the same device at the same time.
 *
 *   hammer /dev/mydev [seconds]
 *
 * The writer keeps replacing the first LINE bytes of the device with one letter repeated LINE
 * times, a different letter each round. The reader keeps reading those bytes back. A read that
 * returns two different letters saw a write half done. The program prints how many reads it
 * made and how many of them were such torn reads, and exits 0 when there were none.
 */
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define LINE 64

static double now(void)
{
	struct timespec ts;

	clock_gettime(CLOCK_MONOTONIC, &ts);
	return ts.tv_sec + ts.tv_nsec / 1e9;
}

static void writer(int fd)
{
	char line[LINE];
	unsigned int round = 0;

	for (;;) {
		memset(line, 'A' + round++ % 26, sizeof(line));
		if (pwrite(fd, line, sizeof(line), 0) != sizeof(line))
			_exit(1);
	}
}

int main(int argc, char **argv)
{
	double seconds = argc > 2 ? atof(argv[2]) : 2.0;
	unsigned long reads = 0, torn = 0;
	char line[LINE];
	double end;
	pid_t child;
	int fd, i;

	if (argc < 2) {
		fprintf(stderr, "usage: %s <device> [seconds]\n", argv[0]);
		return 2;
	}
	fd = open(argv[1], O_RDWR);
	if (fd < 0) {
		perror(argv[1]);
		return 2;
	}
	memset(line, 'A', sizeof(line));
	if (pwrite(fd, line, sizeof(line), 0) != sizeof(line)) {
		perror("pwrite");
		return 2;
	}

	child = fork();
	if (child < 0) {
		perror("fork");
		return 2;
	}
	if (child == 0)
		writer(fd);

	end = now() + seconds;
	while (now() < end) {
		if (pread(fd, line, sizeof(line), 0) != sizeof(line)) {
			perror("pread");
			kill(child, SIGKILL);
			return 2;
		}
		reads++;
		for (i = 1; i < LINE; i++) {
			if (line[i] != line[0]) {
				torn++;
				break;
			}
		}
	}

	kill(child, SIGKILL);
	waitpid(child, NULL, 0);
	printf("%lu reads, %lu torn\n", reads, torn);
	return torn != 0;
}
