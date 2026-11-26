# Step 4. A user space program, no kernel module. STATIC=1 links it statically for the lab guest.
USER_CFLAGS ?= -O2 -Wall -Wextra
USER_LDFLAGS := $(if $(STATIC),-static)

all: kernel_address

kernel_address: kernel_address.c
	$(CC) $(USER_CFLAGS) -o $@ $< $(USER_LDFLAGS)

clean:
	rm -f kernel_address

.PHONY: all clean
