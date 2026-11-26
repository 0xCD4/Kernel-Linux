# Step 5 in the guest: an open file and a timer against rmmod.
. /kl/lib.sh

DEV=/dev/lifetime
REFCNT=/sys/module/lifetime/refcnt

case $1 in
default)
	insmod lifetime.ko
	is $? 0 "insmod succeeds"
	is "$(cat $REFCNT)" 0 "nobody uses the module yet: reference count 0"
	exec 3< $DEV
	is "$(cat $REFCNT)" 1 "an open file holds one reference"
	rmmod lifetime 3<&- 2>/dev/null
	check "rmmod is refused while the file is open" [ $? -ne 0 ]
	exec 3<&-
	is "$(cat $REFCNT)" 0 "closing the file drops the reference"

	sleep 1
	check "the timer has been ticking for a second" [ "$(cat $DEV)" -ge 5 ]

	rmmod lifetime
	is $? 0 "rmmod succeeds once the file is closed"
	# Ten more ticks would have been due by now. The host checks that the kernel log stayed clean.
	sleep 1
	check_not "the module is gone" loaded lifetime
	;;

stale-file)
	insmod lifetime.ko keep_owner=0
	# A second process opens the device now, says so, and uses the file again when told to.
	mkfifo /tmp/opened /tmp/go
	(
		echo opened > /tmp/opened
		read _ < /tmp/go
		head -c 1 <&3
	) 3< $DEV &
	read _ < /tmp/opened
	is "$(cat $REFCNT)" 0 "without .owner an open file does not raise the reference count"
	rmmod lifetime
	is $? 0 "rmmod succeeds although another process has the file open"
	dmesg -n 8
	expect_later "BUG: unable to handle page fault"
	expect_later "[last unloaded: lifetime"
	# That file still points at the file_operations of the removed module.
	echo go > /tmp/go
	sleep 2
	t_fail "the kernel survived a system call on the stale file"
	;;

stale-timer)
	insmod lifetime.ko stop_timer=0
	sleep 1
	dmesg -n 8
	expect_later "[last unloaded: lifetime"
	expect_later "Kernel panic - not syncing: Fatal exception in interrupt"
	rmmod lifetime
	# The timer is due within a tenth of a second. Its timer_list and its function are freed.
	sleep 2
	t_fail "the kernel survived a timer whose function was removed"
	;;
esac
