// SPDX-License-Identifier: GPL-2.0
/*
 * Step 8. Where the kernel put its memory areas at this boot.
 *
 * Step 4 measured how far the kernel image moved. KASLR on x86-64 moves more than the image:
 * the direct mapping of all physical memory, the vmalloc area and the page array (vmemmap) each
 * start at their own random address, and the first module is loaded a random number of pages
 * into the module area.
 *
 * The three area starts are kernel variables, and no file shows them. This module prints them
 * in /proc/kl_layout. The file is readable by root only, because these numbers are exactly
 * what KASLR keeps from other users. The image address comes from /proc/kallsyms and the module
 * address from /proc/modules, so the module does not have to print those.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/init.h>
#include <linux/kernel.h>
#include <linux/mm.h>
#include <linux/module.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>
#include <linux/vmalloc.h>

#define PROC_NAME "kl_layout"

static int layout_show(struct seq_file *m, void *v)
{
	/* On x86-64 with KASLR these three macros read variables that are set early at boot. */
	seq_printf(m, "direct_map %lx\n", (unsigned long)PAGE_OFFSET);
	seq_printf(m, "vmalloc %lx\n", (unsigned long)VMALLOC_START);
	seq_printf(m, "vmemmap %lx\n", (unsigned long)VMEMMAP_START);
	return 0;
}

static int __init layout_init(void)
{
	if (!proc_create_single(PROC_NAME, 0400, NULL, layout_show)) {
		pr_err("failed to create /proc/%s\n", PROC_NAME);
		return -ENOMEM;
	}
	pr_info("loaded, see /proc/%s\n", PROC_NAME);
	return 0;
}

static void __exit layout_exit(void)
{
	remove_proc_entry(PROC_NAME, NULL);
	pr_info("unloaded\n");
}

module_init(layout_init);
module_exit(layout_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("Ahmet Göker");
MODULE_DESCRIPTION("Shows where the direct map, the vmalloc area and vmemmap start");
