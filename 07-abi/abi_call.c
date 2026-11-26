// SPDX-License-Identifier: CC-BY-NC-4.0
/*
 * Step 7. One source file, built twice: as a 64-bit and as a 32-bit program.
 *
 * It prints how large it finds each of the three structs and which command number follows from
 * that, then sends each command to /dev/abi and prints what came back. It uses no C library, so
 * that the 32-bit build needs no 32-bit libc. The two builds differ only in how a system call
 * is made.
 *
 * Exit status: the number of commands that did not fill the buffer.
 */
#include "abi.h"

#ifdef __x86_64__
#define NR_WRITE 1
#define NR_OPEN 2
#define NR_IOCTL 16
#define NR_EXIT 60

static long sys3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("syscall" : "=a"(ret) : "a"(nr), "D"(a), "S"(b), "d"(c)
			 : "rcx", "r11", "memory");
	return ret;
}
#else
#define NR_WRITE 4
#define NR_OPEN 5
#define NR_IOCTL 54
#define NR_EXIT 1

static long sys3(long nr, long a, long b, long c)
{
	long ret;

	__asm__ volatile("int $0x80" : "=a"(ret) : "a"(nr), "b"(a), "c"(b), "d"(c) : "memory");
	return ret;
}
#endif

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

static void put_dec(long v)
{
	char buf[24];
	unsigned long u = v < 0 ? -(unsigned long)v : (unsigned long)v;
	int i = 23;

	buf[i] = 0;
	do {
		buf[--i] = '0' + u % 10;
		u /= 10;
	} while (u);
	if (v < 0)
		buf[--i] = '-';
	put(buf + i);
}

#define LEN 40
static char buffer[LEN + 1];

/* Returns 1 when the driver wrote exactly the first LEN letters of its text. */
static int filled(void)
{
	int i;

	for (i = 0; i < LEN; i++)
		if (buffer[i] != 'a' + i % 26)
			return 0;
	return buffer[LEN] == 0;
}

static int call(long fd, const char *name, unsigned int size, unsigned int cmd, void *req)
{
	long ret;
	int i, ok;

	for (i = 0; i <= LEN; i++)
		buffer[i] = 0;
	ret = sys3(NR_IOCTL, fd, cmd, (long)req);
	ok = ret == 0 && filled();

	put(name);
	put(" size ");
	put_dec(size);
	put(" command ");
	put_hex(cmd);
	put(" result ");
	put_dec(ret);
	put(ok ? " filled\n" : " untouched\n");
	return !ok;
}

__attribute__((force_align_arg_pointer)) void _start(void)
{
	struct abi_native native = { .buf = buffer, .len = LEN };
	struct abi_padded padded = { .len = LEN, .buf = (unsigned long)buffer };
	struct abi_fixed fixed = { .buf = (unsigned long)buffer, .len = LEN };
	long fd;
	int failed = 0;

	put("pointer ");
	put_dec(sizeof(void *));
	put(" long ");
	put_dec(sizeof(long));
	put("\n");

	fd = sys3(NR_OPEN, (long)"/dev/abi", 2 /* O_RDWR */, 0);
	if (fd < 0) {
		put("open failed: ");
		put_dec(fd);
		put("\n");
		sys3(NR_EXIT, 3, 0, 0);
	}

	failed += call(fd, "native", sizeof(native), ABI_FILL_NATIVE, &native);
	failed += call(fd, "padded", sizeof(padded), ABI_FILL_PADDED, &padded);
	failed += call(fd, "fixed", sizeof(fixed), ABI_FILL_FIXED, &fixed);

	sys3(NR_EXIT, failed, 0, 0);
	for (;;)
		;
}
