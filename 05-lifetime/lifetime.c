// SPDX-License-Identifier: GPL-2.0
/*
 * Step 5. What keeps a module's code in memory?
 *
 * rmmod frees the code and the data of a module. Whatever still points into them afterwards
 * points at nothing. This module hands two such pointers to the kernel and has one switch for
 * each to leave it behind on purpose:
 *
 *   keep_owner=0   the file_operations carry no .owner. An open file then does not count as a
 *                  user of the module, rmmod succeeds, and the file keeps a pointer to the
 *                  freed file_operations.
 *   stop_timer=0   the exit function does not stop the timer that the init function started.
 *                  The timer stays queued after rmmod, while its timer_list and its function
 *                  are in memory that has been freed.
 *
 * With the defaults (both 1) the module is correct. Reading /dev/lifetime returns the number
 * of timer ticks so far.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/atomic.h>
#include <linux/fs.h>
#include <linux/jiffies.h>
#include <linux/kernel.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/timer.h>
#include <linux/uaccess.h>
#include <linux/version.h>

/* del_timer_sync() was renamed to timer_delete_sync() in Linux 6.2 and removed in 6.15. */
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 2, 0)
#define lab_timer_delete_sync(t) timer_delete_sync(t)
#else
#define lab_timer_delete_sync(t) del_timer_sync(t)
#endif

#define TICK (HZ / 10)

static bool keep_owner = true;
module_param(keep_owner, bool, 0444);
MODULE_PARM_DESC(keep_owner, "Set .owner in the file_operations (0 leaves open files unaccounted)");

static bool stop_timer = true;
module_param(stop_timer, bool, 0444);
MODULE_PARM_DESC(stop_timer, "Stop the timer in the exit function (0 leaves it armed)");

static struct timer_list lifetime_timer;
static atomic_long_t ticks;

static void lifetime_tick(struct timer_list *timer)
{
	atomic_long_inc(&ticks);
	mod_timer(timer, jiffies + TICK);
}

static ssize_t lifetime_read(struct file *filp, char __user *buffer, size_t length, loff_t *offset)
{
	char text[32];
	int n;

	n = scnprintf(text, sizeof(text), "%ld\n", atomic_long_read(&ticks));
	return simple_read_from_buffer(buffer, length, offset, text, n);
}

/* Not const: the init function fills in .owner according to keep_owner. */
static struct file_operations lifetime_fops = {
	.read = lifetime_read,
};

static struct miscdevice lifetime_misc = {
	.minor = MISC_DYNAMIC_MINOR,
	.name = "lifetime",
	.fops = &lifetime_fops,
};

static int __init lifetime_init(void)
{
	int ret;

	if (keep_owner)
		lifetime_fops.owner = THIS_MODULE;

	/* A misc device gets its /dev node from the kernel, like the class device of step 3. */
	ret = misc_register(&lifetime_misc);
	if (ret) {
		pr_err("failed to register the device: %d\n", ret);
		return ret;
	}

	timer_setup(&lifetime_timer, lifetime_tick, 0);
	mod_timer(&lifetime_timer, jiffies + TICK);

	pr_info("loaded, keep_owner=%d stop_timer=%d\n", keep_owner, stop_timer);
	return 0;
}

static void __exit lifetime_exit(void)
{
	misc_deregister(&lifetime_misc);
	/*
	 * The _sync variant also waits for a timer function that is running on another CPU
	 * right now. After it returns nothing will call lifetime_tick() again.
	 */
	if (stop_timer)
		lab_timer_delete_sync(&lifetime_timer);
	pr_info("unloaded\n");
}

module_init(lifetime_init);
module_exit(lifetime_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("ShadowIntel");
MODULE_DESCRIPTION("What an open file and a timer do to a module that is being removed");
