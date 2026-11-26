// SPDX-License-Identifier: CC-BY-NC-4.0
/*
 * Step 3. Calls the two ioctl commands of /dev/ioctl_dev.
 *
 *   test_ioctl             ask for a number, write it, read it back
 *   test_ioctl 1234        the same without the prompt
 *   test_ioctl --numbers   print the command numbers this program was compiled with
 *   test_ioctl --unknown   send a command the driver does not have (expects ENOTTY)
 *   test_ioctl --badptr    pass a pointer the kernel cannot read (expects EFAULT)
 *
 * The exit status is 0 when the driver answered as expected.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include "ioctl_driver.h"

static int expect_errno(int fd, unsigned long cmd, void *arg, int want, const char *what)
{
	if (ioctl(fd, cmd, arg) == 0) {
		printf("%s: the call succeeded, expected %s\n", what, strerror(want));
		return 1;
	}
	printf("%s: %s\n", what, strerror(errno));
	return errno != want;
}

int main(int argc, char **argv)
{
	int32_t value, back = 0;
	int fd;

	if (argc > 1 && strcmp(argv[1], "--numbers") == 0) {
		printf("pointer size %zu, WR_VALUE 0x%08lx, RD_VALUE 0x%08lx\n", sizeof(void *),
		       (unsigned long)WR_VALUE, (unsigned long)RD_VALUE);
		return 0;
	}

	fd = open("/dev/ioctl_dev", O_RDWR);
	if (fd < 0) {
		perror("Cannot open /dev/ioctl_dev");
		return 1;
	}

	if (argc > 1 && strcmp(argv[1], "--unknown") == 0)
		return expect_errno(fd, _IO('a', 'z'), NULL, ENOTTY, "unknown command");
	if (argc > 1 && strcmp(argv[1], "--badptr") == 0)
		return expect_errno(fd, WR_VALUE, (void *)8, EFAULT, "bad pointer");

	if (argc > 1) {
		value = (int32_t)strtol(argv[1], NULL, 0);
	} else {
		printf("Enter the value to send: ");
		fflush(stdout);
		if (scanf("%d", &value) != 1) {
			fprintf(stderr, "not a number\n");
			return 1;
		}
	}

	if (ioctl(fd, WR_VALUE, &value) < 0) {
		perror("IOCTL write failed");
		return 1;
	}
	if (ioctl(fd, RD_VALUE, &back) < 0) {
		perror("IOCTL read failed");
		return 1;
	}
	printf("Value received from driver: %d\n", back);

	close(fd);
	return back != value;
}
