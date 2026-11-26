/* SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note */
/*
 * Step 7. Three ways to hand the same request to a driver: "write len bytes into buf".
 *
 * The struct an ioctl takes is part of the interface between programs and the kernel. A 32-bit
 * program and a 64-bit kernel must agree on its size and on where each member sits, and the
 * size is also built into the command number by _IOW().
 */
#ifndef ABI_H
#define ABI_H

#include <linux/ioctl.h>
#include <linux/types.h>

/*
 * The way one would write it in C. A pointer and a long are as wide as a register:
 * 16 bytes in a 64-bit program, 8 bytes in a 32-bit one.
 */
struct abi_native {
	char *buf;
	unsigned long len;
};

/*
 * Fixed-width members, but a 64-bit member after a 32-bit one. x86-64 aligns __u64 to eight
 * bytes and puts four bytes of padding after len, 16 bytes in all. i386 aligns it to four,
 * no padding, 12 bytes.
 */
struct abi_padded {
	__u32 len;
	__u64 buf;
};

/*
 * Every member on its natural boundary and the tail spelled out. 16 bytes everywhere, and the
 * pointer travels as a __u64.
 */
struct abi_fixed {
	__u64 buf;
	__u32 len;
	__u32 reserved;
};

#define ABI_FILL_NATIVE _IOW('k', 1, struct abi_native)
#define ABI_FILL_PADDED _IOW('k', 2, struct abi_padded)
#define ABI_FILL_FIXED _IOW('k', 3, struct abi_fixed)

/* The driver refuses longer requests with EINVAL. */
#define ABI_MAX_LEN 4096

#endif
