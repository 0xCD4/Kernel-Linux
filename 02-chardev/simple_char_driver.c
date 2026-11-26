// SPDX-License-Identifier: GPL-2.0
/*
 * Step 2. A character device that keeps up to MAX_SIZE bytes.
 *
 * The device behaves like a small file. A write stores bytes at the file position, a read
 * returns them from the file position. Opening it for writing with O_TRUNC, which is what
 * "echo text > /dev/mydev" does, empties it first.
 *
 * register_chrdev() only reserves a major number. It does not create a node in /dev, so this
 * step still needs "mknod /dev/mydev c <major> 0". Step 3 lets the kernel create the node.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/fs.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/string.h>
#include <linux/uaccess.h>

#define DEVICE_NAME "mydev"
#define MAX_SIZE 100

static int major_num;
static char message[MAX_SIZE];
static size_t message_len;
/* read() and write() can run on two CPUs at once. Everything above is touched under this lock. */
static DEFINE_MUTEX(message_lock);

static int device_open(struct inode *inode, struct file *filp)
{
	if ((filp->f_mode & FMODE_WRITE) && (filp->f_flags & O_TRUNC)) {
		if (mutex_lock_interruptible(&message_lock))
			return -ERESTARTSYS;
		memset(message, 0, sizeof(message));
		message_len = 0;
		mutex_unlock(&message_lock);
	}
	return 0;
}

static ssize_t device_write(struct file *filp, const char __user *buffer, size_t length,
			    loff_t *offset)
{
	ssize_t ret;

	if (mutex_lock_interruptible(&message_lock))
		return -ERESTARTSYS;

	if (filp->f_flags & O_APPEND)
		*offset = message_len;

	/*
	 * A full device must say so. Returning 0 here would make "cat file > /dev/mydev" call
	 * write() again and again with the bytes that did not fit.
	 */
	if (*offset >= MAX_SIZE) {
		ret = -ENOSPC;
		goto out;
	}

	length = min_t(size_t, length, MAX_SIZE - *offset);
	if (copy_from_user(message + *offset, buffer, length)) {
		ret = -EFAULT;
		goto out;
	}

	*offset += length;
	if (*offset > message_len)
		message_len = *offset;
	ret = length;
out:
	mutex_unlock(&message_lock);
	return ret;
}

static ssize_t device_read(struct file *filp, char __user *buffer, size_t length, loff_t *offset)
{
	ssize_t ret;

	if (mutex_lock_interruptible(&message_lock))
		return -ERESTARTSYS;
	/* Copies at most message_len - *offset bytes, advances *offset, returns 0 at the end. */
	ret = simple_read_from_buffer(buffer, length, offset, message, message_len);
	mutex_unlock(&message_lock);
	return ret;
}

static const struct file_operations fops = {
	/*
	 * Without .owner the kernel does not count open files against the module. rmmod would
	 * then succeed while a process still holds the device open, and the next call through
	 * that file would run code that is no longer there.
	 */
	.owner = THIS_MODULE,
	.open = device_open,
	.read = device_read,
	.write = device_write,
};

static int __init char_driver_init(void)
{
	/* 0 asks the kernel to pick a free major number, which is the return value. */
	major_num = register_chrdev(0, DEVICE_NAME, &fops);
	if (major_num < 0) {
		pr_err("failed to register the device: %d\n", major_num);
		return major_num;
	}

	pr_info("loaded with major number %d\n", major_num);
	return 0;
}

static void __exit char_driver_exit(void)
{
	unregister_chrdev(major_num, DEVICE_NAME);
	pr_info("unloaded\n");
}

module_init(char_driver_init);
module_exit(char_driver_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Ahmet Göker");
MODULE_DESCRIPTION("A simple character driver");
