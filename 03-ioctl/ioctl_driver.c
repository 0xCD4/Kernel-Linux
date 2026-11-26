// SPDX-License-Identifier: GPL-2.0
/*
 * Step 3. A character device with two ioctl commands and a node the kernel creates itself.
 *
 * WR_VALUE stores a 32-bit number in the driver, RD_VALUE returns it. class_create() and
 * device_create() announce the device to user space, so /dev/ioctl_dev appears on its own
 * (through devtmpfs or udev) and nobody has to run mknod.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/device.h>
#include <linux/fs.h>
#include <linux/kernel.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/uaccess.h>
#include <linux/version.h>

#include "ioctl_driver.h"

#define DEVICE_NAME "ioctl_dev"
#define CLASS_NAME "ioctl_class"

/* class_create() lost its first argument, the owning module, in Linux 6.4. */
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 4, 0)
#define lab_class_create(name) class_create(name)
#else
#define lab_class_create(name) class_create(THIS_MODULE, name)
#endif

static int major_num;
static __s32 value;
static DEFINE_MUTEX(value_lock);
static struct class *ioctl_class;
static struct device *ioctl_device;

static long device_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	void __user *argp = (void __user *)arg;
	__s32 tmp;

	switch (cmd) {
	case WR_VALUE:
		/* Copy to a local first: copy_from_user() can sleep and can fail half way. */
		if (copy_from_user(&tmp, argp, sizeof(tmp)))
			return -EFAULT;
		mutex_lock(&value_lock);
		value = tmp;
		mutex_unlock(&value_lock);
		pr_info("wrote value %d\n", tmp);
		return 0;
	case RD_VALUE:
		mutex_lock(&value_lock);
		tmp = value;
		mutex_unlock(&value_lock);
		if (copy_to_user(argp, &tmp, sizeof(tmp)))
			return -EFAULT;
		pr_info("read value %d\n", tmp);
		return 0;
	default:
		/* ENOTTY is the answer to a command the device does not have. */
		return -ENOTTY;
	}
}

static int device_open(struct inode *inode, struct file *file)
{
	pr_info("device opened\n");
	return 0;
}

static int device_release(struct inode *inode, struct file *file)
{
	pr_info("device closed\n");
	return 0;
}

static const struct file_operations fops = {
	.owner = THIS_MODULE,
	.open = device_open,
	.release = device_release,
	.unlocked_ioctl = device_ioctl,
	/*
	 * A 32-bit program on a 64-bit kernel arrives through compat_ioctl. Without this line
	 * its call fails with ENOTTY before the driver sees it. Both commands take a pointer to
	 * a fixed size integer, so the generic helper is enough: it widens the pointer and calls
	 * device_ioctl().
	 */
	.compat_ioctl = compat_ptr_ioctl,
};

static int __init ioctl_driver_init(void)
{
	int ret;

	major_num = register_chrdev(0, DEVICE_NAME, &fops);
	if (major_num < 0) {
		pr_err("failed to register a major number: %d\n", major_num);
		return major_num;
	}

	ioctl_class = lab_class_create(CLASS_NAME);
	if (IS_ERR(ioctl_class)) {
		ret = PTR_ERR(ioctl_class);
		pr_err("failed to register the device class: %d\n", ret);
		goto err_chrdev;
	}

	ioctl_device = device_create(ioctl_class, NULL, MKDEV(major_num, 0), NULL, DEVICE_NAME);
	if (IS_ERR(ioctl_device)) {
		ret = PTR_ERR(ioctl_device);
		pr_err("failed to create the device: %d\n", ret);
		goto err_class;
	}

	pr_info("/dev/%s is ready, major number %d\n", DEVICE_NAME, major_num);
	return 0;

	/* Undo in reverse order whatever was set up before the failure. */
err_class:
	class_destroy(ioctl_class);
err_chrdev:
	unregister_chrdev(major_num, DEVICE_NAME);
	return ret;
}

static void __exit ioctl_driver_exit(void)
{
	device_destroy(ioctl_class, MKDEV(major_num, 0));
	/* class_destroy() unregisters the class itself. Calling class_unregister() as well would do it twice. */
	class_destroy(ioctl_class);
	unregister_chrdev(major_num, DEVICE_NAME);
	pr_info("unloaded\n");
}

module_init(ioctl_driver_init);
module_exit(ioctl_driver_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("ShadowIntel");
MODULE_DESCRIPTION("A simple IOCTL driver");
