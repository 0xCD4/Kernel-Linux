# Step 7. Build with "make" against the running kernel, or "make KDIR=<kernel build tree>".
ifneq ($(KERNELRELEASE),)

obj-m := abi.o

else

KDIR ?= /lib/modules/$(shell uname -r)/build

# The caller is built twice from one source, without a C library (see abi_call.c).
# With -m32 gcc skips the 64-bit multiarch directory, which is where Debian and Ubuntu keep
# <asm/*.h>. Those headers serve both word sizes, so the directory is added back by hand.
MULTIARCH := $(shell $(CC) -print-multiarch 2>/dev/null)
FREESTANDING := -O1 -Wall -Wextra -static -nostdlib -ffreestanding -fno-pic -no-pie \
	-fno-stack-protector -fno-asynchronous-unwind-tables -idirafter /usr/include/$(MULTIARCH)

all: modules abi64 abi32

modules:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

abi64: abi_call.c abi.h
	$(CC) -m64 $(FREESTANDING) -o $@ $<

abi32: abi_call.c abi.h
	$(CC) -m32 $(FREESTANDING) -o $@ $<

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
	rm -f abi64 abi32

.PHONY: all modules clean

endif
