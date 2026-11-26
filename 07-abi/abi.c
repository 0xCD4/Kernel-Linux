// SPDX-License-Identifier: GPL-2.0
/*
 * Step 7. The layout of an ioctl argument, seen from a 32-bit and from a 64-bit program.
 *
 * /dev/abi has one job, filling a buffer of the caller with the alphabet, and three commands
 * that ask for it with three different structs (see abi.h). A 64-bit program can use all
 * three. What a 32-bit program can use depends on the struct and on this parameter:
 *
 *   translate=1 (default)   the compat handler knows the 32-bit layouts of the two structs
 *                           that differ and converts them
 *   translate=0             the compat handler only widens the pointer to the struct, which
 *                           is what compat_ptr_ioctl() does. Enough for abi_fixed alone.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/compat.h>
#include <linux/fs.h>
#include <linux/kernel.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/uaccess.h>

#include "abi.h"

static bool translate = true;
module_param(translate, bool, 0444);
MODULE_PARM_DESC(translate, "Convert the 32-bit layouts of abi_native and abi_padded (0 does not)");

/* The one thing the device does: len bytes of "abcdefghijklmnopqrstuvwxyz" repeated. */
static long abi_fill(void __user *buf, u64 len)
{
	char text[64];
	size_t done, chunk, i;

	if (len > ABI_MAX_LEN)
		return -EINVAL;
	for (done = 0; done < len; done += chunk) {
		chunk = min_t(size_t, len - done, sizeof(text));
		for (i = 0; i < chunk; i++)
			text[i] = 'a' + (done + i) % 26;
		if (copy_to_user(buf + done, text, chunk))
			return -EFAULT;
	}
	return 0;
}

static long abi_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	void __user *argp = (void __user *)arg;

	switch (cmd) {
	case ABI_FILL_NATIVE: {
		struct abi_native req;

		if (copy_from_user(&req, argp, sizeof(req)))
			return -EFAULT;
		/* The shared header cannot mark the member as a user pointer, so say it here. */
		return abi_fill((void __user *)(unsigned long)req.buf, req.len);
	}
	case ABI_FILL_PADDED: {
		struct abi_padded req;

		if (copy_from_user(&req, argp, sizeof(req)))
			return -EFAULT;
		return abi_fill(u64_to_user_ptr(req.buf), req.len);
	}
	case ABI_FILL_FIXED: {
		struct abi_fixed req;

		if (copy_from_user(&req, argp, sizeof(req)))
			return -EFAULT;
		if (req.reserved)
			return -EINVAL;
		return abi_fill(u64_to_user_ptr(req.buf), req.len);
	}
	default:
		return -ENOTTY;
	}
}

#ifdef CONFIG_COMPAT
/* abi_native as a 32-bit program lays it out: two 32-bit members, 8 bytes. */
struct abi_native32 {
	compat_uptr_t buf;
	compat_ulong_t len;
};

/* abi_padded as an i386 program lays it out: compat_u64 is aligned to four bytes, 12 bytes. */
struct abi_padded32 {
	__u32 len;
	compat_u64 buf;
};

/* Different sizes give different command numbers, so a 32-bit caller sends these. */
#define ABI_FILL_NATIVE32 _IOW('k', 1, struct abi_native32)
#define ABI_FILL_PADDED32 _IOW('k', 2, struct abi_padded32)

static long abi_compat_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	void __user *argp = compat_ptr(arg);

	if (translate) {
		switch (cmd) {
		case ABI_FILL_NATIVE32: {
			struct abi_native32 req;

			if (copy_from_user(&req, argp, sizeof(req)))
				return -EFAULT;
			return abi_fill(compat_ptr(req.buf), req.len);
		}
		case ABI_FILL_PADDED32: {
			struct abi_padded32 req;
			u64 buf;

			if (copy_from_user(&req, argp, sizeof(req)))
				return -EFAULT;
			buf = req.buf;
			return abi_fill(u64_to_user_ptr(buf), req.len);
		}
		}
	}

	/* For a struct with one layout everywhere the 64-bit handler is the 32-bit handler. */
	return abi_ioctl(file, cmd, (unsigned long)argp);
}
#endif

static const struct file_operations abi_fops = {
	.owner = THIS_MODULE,
	.unlocked_ioctl = abi_ioctl,
#ifdef CONFIG_COMPAT
	.compat_ioctl = abi_compat_ioctl,
#endif
};

static struct miscdevice abi_misc = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "abi",
	.fops = &abi_fops,
};

static int __init abi_init(void)
{
	int ret;

	ret = misc_register(&abi_misc);
	if (ret) {
		pr_err("failed to register the device: %d\n", ret);
		return ret;
	}
	pr_info("loaded, translate=%d\n", translate);
	return 0;
}

static void __exit abi_exit(void)
{
	misc_deregister(&abi_misc);
	pr_info("unloaded\n");
}

module_init(abi_init);
module_exit(abi_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Ahmet Göker");
MODULE_DESCRIPTION("One ioctl request in three struct layouts, for 32-bit and 64-bit callers");
