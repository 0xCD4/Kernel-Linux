# Step 2 in the guest: a 100 byte device that behaves like a small file.
. /kl/lib.sh
[ "$1" = default ] || exit 0

DEV=/dev/mydev

insmod simple_char_driver.ko
is $? 0 "insmod succeeds"
check_not "register_chrdev alone creates no node in /dev" [ -e $DEV ]
MAJOR=$(major_of mydev)
check "the major number is listed in /proc/devices" [ -n "$MAJOR" ]
mknod $DEV c "$MAJOR" 0

printf 'hello kernel' > $DEV
is "$(cat $DEV)" "hello kernel" "a read returns what was written"

printf 'short' > $DEV
is "$(cat $DEV)" "short" "opening with O_TRUNC drops the old content"

printf ' and more' >> $DEV
is "$(cat $DEV)" "short and more" "opening with O_APPEND adds to the end"

# Twelve bytes arriving as three write() calls of four bytes each.
printf 'abcdefghijkl' | dd of=$DEV bs=4 2>/dev/null
is "$(cat $DEV)" "abcdefghijkl" "a write split into three calls keeps every byte"

is "$(dd if=$DEV bs=1 skip=3 count=4 2>/dev/null)" "defg" "a read at an offset returns the bytes at that offset"
is "$(dd if=$DEV bs=5 2>/dev/null)" "abcdefghijkl" "a read in pieces of five bytes returns everything once"

# 150 bytes into a 100 byte device: the first 100 are kept, the rest is refused with ENOSPC.
head -c 150 /dev/zero | tr '\0' 'A' > /tmp/big
ERR=$(cat /tmp/big 2>&1 > $DEV)
is "$(wc -c < $DEV)" "100" "the device holds exactly its 100 bytes after a 150 byte write"
check "the bytes that did not fit are refused with ENOSPC" [ "${ERR%No space left on device}" != "$ERR" ]
is "$(tr -d A < $DEV | wc -c)" "0" "all 100 kept bytes are the ones that were written"

# Two writers and one reader at the same time, on two CPUs. The content must always be one
# writer's complete line.
printf '' > $DEV
(i=0; while [ $i -lt 300 ]; do printf 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' > $DEV; i=$((i + 1)); done) &
W1=$!
(i=0; while [ $i -lt 300 ]; do printf 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB' > $DEV; i=$((i + 1)); done) &
W2=$!
BAD=0
i=0
while [ $i -lt 300 ]; do
	case $(cat $DEV) in
	'' | AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA | BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB) ;;
	*) BAD=$((BAD + 1)) ;;
	esac
	i=$((i + 1))
done
wait $W1 $W2
is "$BAD" "0" "300 reads during 600 concurrent writes never saw a mixed or partial line"

# The module must stay while a process has the device open.
(
	exec 3< $DEV
	rmmod simple_char_driver 3<&- 2>/dev/null
	echo $? > /tmp/rmmod.rc
)
check "rmmod is refused while the device is open" [ "$(cat /tmp/rmmod.rc)" != 0 ]
check "the module is still loaded after the refused rmmod" loaded simple_char_driver

rmmod simple_char_driver
is $? 0 "rmmod succeeds once the device is closed"
check_not "the major number is gone from /proc/devices" [ -n "$(major_of mydev)" ]
rm -f $DEV
