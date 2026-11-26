// SPDX-License-Identifier: CC-BY-NC-4.0
/*
 * Step 4. How far did KASLR move the kernel at this boot?
 *
 * The kernel image is linked for one fixed address. With KASLR the boot code moves it by a
 * random offset. This program reads the run-time address of _stext, the first byte of kernel
 * code, from /proc/kallsyms and subtracts the address the image was linked for.
 *
 *   kernel_address                  link address from /boot/System.map-<release> if readable,
 *                                   otherwise the x86_64 default
 *   kernel_address -m System.map    link address from this System.map
 *
 * Exit status
 *   0  offset printed (0 is a valid offset: KASLR is off or was disabled with "nokaslr")
 *   1  usage or I/O error
 *   2  the kernel hides symbol addresses from this process
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/utsname.h>
#include <unistd.h>

#define KALLSYMS_PATH "/proc/kallsyms"
#define KPTR_RESTRICT_PATH "/proc/sys/kernel/kptr_restrict"
#define MAX_LINE_LENGTH 1024

/*
 * _stext of an x86_64 kernel built with the default CONFIG_PHYSICAL_START of 0x1000000:
 * __START_KERNEL_map (0xffffffff80000000) plus that value.
 */
#define X86_64_DEFAULT_STEXT 0xffffffff81000000UL

/* Find "<address> <type> _stext" in a kallsyms or System.map file. Returns 0 when found. */
static int find_stext(const char *path, unsigned long *addr)
{
	char line[MAX_LINE_LENGTH], symbol[MAX_LINE_LENGTH];
	unsigned long value;
	char type;
	FILE *file;

	file = fopen(path, "r");
	if (!file) {
		fprintf(stderr, "cannot open %s: %s\n", path, strerror(errno));
		return -1;
	}
	while (fgets(line, sizeof(line), file)) {
		if (sscanf(line, "%lx %c %1023s", &value, &type, symbol) == 3 &&
		    strcmp(symbol, "_stext") == 0) {
			fclose(file);
			*addr = value;
			return 0;
		}
	}
	fclose(file);
	fprintf(stderr, "no _stext symbol in %s\n", path);
	return -1;
}

static void explain_hidden(void)
{
	char value[8] = "?";
	FILE *file = fopen(KPTR_RESTRICT_PATH, "r");

	if (file) {
		if (fscanf(file, "%7s", value) != 1)
			strcpy(value, "?");
		fclose(file);
	}
	fprintf(stderr,
		"%s shows _stext at address 0: the kernel hides symbol addresses from this process.\n"
		"kptr_restrict is %s. At 0 and 1 a process with CAP_SYSLOG sees them, and root has it.\n"
		"At 0 every process sees them when perf_event_paranoid is 1 or lower. At 2 none does.\n",
		KALLSYMS_PATH, value);
}

int main(int argc, char **argv)
{
	unsigned long runtime, link;
	const char *source;
	char boot_map[300];
	struct utsname uts;

	if (argc != 1 && !(argc == 3 && strcmp(argv[1], "-m") == 0)) {
		fprintf(stderr, "usage: %s [-m System.map]\n", argv[0]);
		return 1;
	}
	if (uname(&uts) != 0) {
		perror("uname failed");
		return 1;
	}

	if (find_stext(KALLSYMS_PATH, &runtime) != 0)
		return 1;
	if (runtime == 0) {
		explain_hidden();
		return 2;
	}

	snprintf(boot_map, sizeof(boot_map), "/boot/System.map-%s", uts.release);
	if (argc == 3) {
		source = argv[2];
		if (find_stext(source, &link) != 0)
			return 1;
	} else if (access(boot_map, R_OK) == 0 && find_stext(boot_map, &link) == 0) {
		source = boot_map;
	} else if (strcmp(uts.machine, "x86_64") == 0) {
		source = "x86_64 default";
		link = X86_64_DEFAULT_STEXT;
	} else {
		fprintf(stderr, "no built-in link address for %s, pass the kernel's System.map with -m\n",
			uts.machine);
		return 1;
	}
	if (link == 0) {
		fprintf(stderr, "%s lists _stext at address 0, it is not a usable System.map\n",
			source);
		return 1;
	}

	printf("_stext at run time:  0x%lx (%s)\n", runtime, KALLSYMS_PATH);
	printf("_stext at link time: 0x%lx (%s)\n", link, source);
	if (runtime == link)
		printf("KASLR Offset: 0x0 (the kernel runs at its link address)\n");
	else
		printf("KASLR Offset: 0x%lx\n", runtime - link);
	return 0;
}
