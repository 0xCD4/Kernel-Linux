# Step 3. Build with "make" against the running kernel, or "make KDIR=<kernel build tree>".
# STATIC=1 links test_ioctl statically, which the lab guest needs.
ifneq ($(KERNELRELEASE),)

obj-m := ioctl_driver.o

else

KDIR ?= /lib/modules/$(shell uname -r)/build
USER_CFLAGS ?= -O2 -Wall -Wextra
USER_LDFLAGS := $(if $(STATIC),-static)

all: modules test_ioctl ioctl32

modules:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

test_ioctl: test_ioctl.c ioctl_driver.h
	$(CC) $(USER_CFLAGS) -o $@ $< $(USER_LDFLAGS)

# A 32-bit program without a C library, see the comment at the top of ioctl32.c.
# With -m32 gcc skips the 64-bit multiarch directory, which is where Debian and Ubuntu keep
# <asm/*.h>. Those headers serve both word sizes, so the directory is added back by hand.
MULTIARCH := $(shell $(CC) -print-multiarch 2>/dev/null)
ioctl32: ioctl32.c ioctl_driver.h
	$(CC) -m32 -O1 -Wall -Wextra -static -nostdlib -ffreestanding -fno-pic -no-pie \
		-fno-stack-protector -fno-asynchronous-unwind-tables \
		-idirafter /usr/include/$(MULTIARCH) -o $@ $<

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
	rm -f test_ioctl ioctl32

.PHONY: all modules clean

endif
