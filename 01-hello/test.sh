# Step 1 in the guest: load, look, unload.
. /kl/lib.sh
[ "$1" = default ] || exit 0

insmod hello_world.ko
is $? 0 "insmod succeeds"
check "the kernel log has the greeting" log_has "hello_world: Hello, World!"
check "the module is listed in /proc/modules" loaded hello_world
is "$(cat /sys/module/hello_world/parameters/whom)" "World" "the parameter is readable in sysfs"
# Bit 12 (4096) is the "out-of-tree module was loaded" taint flag.
check "loading it set the out-of-tree taint flag" [ $(($(cat /proc/sys/kernel/tainted) & 4096)) -eq 4096 ]

rmmod hello_world
is $? 0 "rmmod succeeds"
check "the kernel log has the farewell" log_has "hello_world: Goodbye!"
check_not "the module is gone from /proc/modules" loaded hello_world

insmod hello_world.ko whom=QEMU
check "a parameter given to insmod reaches the module" log_has "hello_world: Hello, QEMU!"
rmmod hello_world
