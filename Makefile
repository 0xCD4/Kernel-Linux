# Kernel-Linux: small steps into the Linux kernel, each one tested in QEMU.
#
#   make modules                 build every step against the running kernel
#   make modules KDIR=<dir>      build against another prepared kernel build tree
#   make kernel KERNEL=6.18.65   fetch and build that kernel for the lab (into .cache/)
#   make test KERNEL=6.18.65     build the steps against it, boot QEMU, run the tests
#   make matrix                  kernel and test for every version in lab/versions
#   make survey KERNEL=6.18.65   boot it 32 times and tabulate where KASLR put things (BOOTS=n)
#   make clean                   remove build products from the step directories

STEPS := $(sort $(wildcard [0-9][0-9]-*))
KDIR ?= /lib/modules/$(shell uname -r)/build
KERNEL ?= $(firstword $(shell grep -v '^\#' lab/versions))

modules:
	@for s in $(STEPS); do $(MAKE) -C $$s KDIR=$(KDIR) || exit 1; done

kernel:
	bash lab/kernel.sh $(KERNEL)

test:
	bash lab/run.sh $(KERNEL)

matrix:
	@for v in $$(grep -v '^#' lab/versions); do bash lab/kernel.sh $$v && bash lab/run.sh $$v || exit 1; done

survey:
	bash lab/survey.sh $(KERNEL) $(BOOTS)

clean:
	@for s in $(STEPS); do $(MAKE) -C $$s KDIR=$(KDIR) clean; done

.PHONY: modules kernel test matrix survey clean
