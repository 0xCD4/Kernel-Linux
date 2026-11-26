// SPDX-License-Identifier: CC-BY-NC-4.0
/*
 * Step 3. The same two ioctl calls from a 32-bit program.
 *
 * Built with -m32 and without a C library, so it needs no 32-bit libc on the build machine:
 * the system calls are made directly with "int $0x80". On a 64-bit kernel this program enters
 * the driver through .compat_ioctl. It prints the command numbers it computed, which lets the
 * test compare them with the numbers the 64-bit program uses.
 */
#include "ioctl_driver.h"

/* i386 system call numbers */
#define NR_EXIT 1
#define NR_WRITE 4
#define NR_OPEN 5
#define NR_IOCTL 54

static long sys3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("int $0x80" : "=a"(ret) : "a"(nr), "b"(a), "c"(b), "d"(c) : "memory");
	return ret;
}

static void put(const char *s)
{
	unsigned int n = 0;

	while (s[n])
		n++;
	sys3(NR_WRITE, 1, (long)s, n);
}

static void put_hex(unsigned int v)
{
	char buf[11] = "0x00000000";
	int i;

	for (i = 9; i > 1; i--) {
		buf[i] = "0123456789abcdef"[v & 15];
		v >>= 4;
	}
	put(buf);
}

static void put_dec(int v)
{
	char buf[12];
	unsigned int u = v < 0 ? -(unsigned int)v : (unsigned int)v;
	int i = 11;

	buf[i] = 0;
	do {
		buf[--i] = '0' + u % 10;
		u /= 10;
	} while (u);
	if (v < 0)
		buf[--i] = '-';
	put(buf + i);
}

void _start(void)
{
	__s32 value = -4321, back = 0;
	long fd, ret;

	put("pointer size ");
	put_dec(sizeof(void *));
	put(", WR_VALUE ");
	put_hex(WR_VALUE);
	put(", RD_VALUE ");
	put_hex(RD_VALUE);
	put("\n");

	fd = sys3(NR_OPEN, (long)"/dev/ioctl_dev", 2 /* O_RDWR */, 0);
	if (fd < 0) {
		put("open failed: ");
		put_dec(fd);
		put("\n");
		sys3(NR_EXIT, 1, 0, 0);
	}

	ret = sys3(NR_IOCTL, fd, WR_VALUE, (long)&value);
	put("ioctl(WR_VALUE) returned ");
	put_dec(ret);
	put("\n");
	if (ret == 0) {
		ret = sys3(NR_IOCTL, fd, RD_VALUE, (long)&back);
		put("ioctl(RD_VALUE) returned ");
		put_dec(ret);
		put(", value ");
		put_dec(back);
		put("\n");
	}

	sys3(NR_EXIT, !(ret == 0 && back == value), 0, 0);
	for (;;)
		;
}
