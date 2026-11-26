// SPDX-License-Identifier: GPL-2.0
/*
 * Step 6. Two CPUs and one counter.
 *
 * Every byte written to /dev/race adds one to a counter, and a read returns the counter.
 * Adding one is three operations: load the value, add, store it back. Two CPUs that do this
 * at the same time can both load the same value, and one of the two additions is lost.
 *
 *   locked=1 (default)   the counter is only touched under a mutex
 *   locked=0             it is touched without one
 *
 * On a kernel built with KCSAN the unlocked variant makes the kernel print
 * "BUG: KCSAN: data-race in race_write / race_write".
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/compiler.h>
#include <linux/fs.h>
#include <linux/kernel.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/uaccess.h>

static bool locked = true;
module_param(locked, bool, 0444);
MODULE_PARM_DESC(locked, "Take the mutex around every access to the counter (0 does not)");

static unsigned long counter;
static DEFINE_MUTEX(counter_lock);

static ssize_t race_write(struct file *filp, const char __user *buffer, size_t length,
			  loff_t *offset)
{
	size_t i;

	if (locked && mutex_lock_interruptible(&counter_lock))
		return -ERESTARTSYS;

	for (i = 0; i < length; i++) {
		counter++;
		/* Keeps the compiler from turning the loop into a single "counter += length". */
		barrier();
	}

	if (locked)
		mutex_unlock(&counter_lock);
	return length;
}

static ssize_t race_read(struct file *filp, char __user *buffer, size_t length, loff_t *offset)
{
	unsigned long value;
	char text[32];
	int n;

	if (locked && mutex_lock_interruptible(&counter_lock))
		return -ERESTARTSYS;
	value = counter;
	if (locked)
		mutex_unlock(&counter_lock);

	n = scnprintf(text, sizeof(text), "%lu\n", value);
	return simple_read_from_buffer(buffer, length, offset, text, n);
}

static const struct file_operations race_fops = {
	.owner = THIS_MODULE,
	.read = race_read,
	.write = race_write,
};

static struct miscdevice race_misc = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "race",
	.fops = &race_fops,
};

static int __init race_init(void)
{
	int ret;

	ret = misc_register(&race_misc);
	if (ret) {
		pr_err("failed to register the device: %d\n", ret);
		return ret;
	}
	pr_info("loaded, locked=%d\n", locked);
	return 0;
}

static void __exit race_exit(void)
{
	misc_deregister(&race_misc);
	pr_info("unloaded, counter=%lu\n", counter);
}

module_init(race_init);
module_exit(race_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Ahmet Göker");
MODULE_DESCRIPTION("A counter that two CPUs update with and without a lock");
