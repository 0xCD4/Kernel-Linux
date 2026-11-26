# Step 5. Build with "make" against the running kernel, or "make KDIR=<kernel build tree>".
ifneq ($(KERNELRELEASE),)

obj-m := lifetime.o

else

KDIR ?= /lib/modules/$(shell uname -r)/build

all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean

.PHONY: all clean

endif
