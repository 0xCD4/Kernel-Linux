# Step 2. Build with "make" against the running kernel, or "make KDIR=<kernel build tree>".
# STATIC=1 links the test program statically, which the lab guest needs.
ifneq ($(KERNELRELEASE),)

obj-m := simple_char_driver.o

else

KDIR ?= /lib/modules/$(shell uname -r)/build
USER_CFLAGS ?= -O2 -Wall -Wextra
USER_LDFLAGS := $(if $(STATIC),-static)

all: modules hammer

modules:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules

hammer: hammer.c
	$(CC) $(USER_CFLAGS) -o $@ $< $(USER_LDFLAGS)

clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
	rm -f hammer

.PHONY: all modules clean

endif
