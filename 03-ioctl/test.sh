# Step 3 in the guest: ioctl from a 64-bit and from a 32-bit program.
. /kl/lib.sh
[ "$1" = default ] || exit 0

DEV=/dev/ioctl_dev

insmod ioctl_driver.ko
is $? 0 "insmod succeeds"
check "device_create made /dev/ioctl_dev appear without mknod" [ -c $DEV ]
check "the class is visible in /sys/class" [ -d /sys/class/ioctl_class/ioctl_dev ]

is "$(./test_ioctl 1234)" "Value received from driver: 1234" "a 64-bit caller reads back the value it wrote"
is "$(./test_ioctl -77)" "Value received from driver: -77" "a negative value survives the round trip"
is "$(echo 55 | ./test_ioctl)" "Enter the value to send: Value received from driver: 55" "the interactive prompt still works"

OUT=$(./test_ioctl --unknown)
is "$?" 0 "a command the driver does not have fails with ENOTTY"
OUT=$(./test_ioctl --badptr)
is "$?" 0 "a pointer the kernel cannot read fails with EFAULT"

# The 32-bit program prints the command numbers it computed and then makes the same calls.
OUT=$(./ioctl32)
RC=$?
echo "$OUT" | sed 's/^/    ioctl32: /'
if [ $RC -eq 126 ] || [ $RC -eq 127 ]; then
	t_skip "the 32-bit caller" "this kernel cannot run 32-bit programs"
else
	NUM64=$(./test_ioctl --numbers)
	echo "    test_ioctl: $NUM64"
	is "$(echo "$OUT" | head -n 1 | cut -d, -f2-)" "$(echo "$NUM64" | cut -d, -f2-)" \
		"the 32-bit and the 64-bit caller compute the same command numbers"
	is "$RC" 0 "the 32-bit caller reads back the value it wrote"
	check "the driver saw the value the 32-bit caller sent" log_has "ioctl_driver: wrote value -4321"
fi

(
	exec 3< $DEV
	rmmod ioctl_driver 3<&- 2>/dev/null
	echo $? > /tmp/rmmod.rc
)
check "rmmod is refused while the device is open" [ "$(cat /tmp/rmmod.rc)" != 0 ]

rmmod ioctl_driver
is $? 0 "rmmod succeeds once the device is closed"
check_not "/dev/ioctl_dev is gone" [ -e $DEV ]
check_not "the class is gone from /sys/class" [ -e /sys/class/ioctl_class ]

insmod ioctl_driver.ko && rmmod ioctl_driver
is $? 0 "the module loads and unloads a second time"
