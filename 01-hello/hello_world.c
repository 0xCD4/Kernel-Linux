// SPDX-License-Identifier: GPL-2.0
/*
 * Step 1. The smallest loadable module.
 *
 * hello_init() runs once when the module is loaded, hello_exit() once when it is removed.
 * Both write one line to the kernel log, which dmesg shows.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/module.h>

/*
 * "insmod hello_world.ko whom=QEMU" changes the name.
 * /sys/module/hello_world/parameters/whom shows the current value.
 */
static char *whom = "World";
module_param(whom, charp, 0444);
MODULE_PARM_DESC(whom, "Name to greet in the kernel log");

static int __init hello_init(void)
{
	pr_info("Hello, %s!\n", whom);
	return 0;
}

static void __exit hello_exit(void)
{
	pr_info("Goodbye!\n");
}

module_init(hello_init);
module_exit(hello_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("ShadowIntel");
MODULE_DESCRIPTION("A simple Hello World kernel module");
MODULE_VERSION("0.2");
