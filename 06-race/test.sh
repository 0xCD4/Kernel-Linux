# Step 6 in the guest: two writers on two CPUs, one counter.
. /kl/lib.sh

DEV=/dev/race
BLOCKS=256
WANT=$((2 * BLOCKS * 4096))

# two_writers   two processes write BLOCKS blocks of 4096 bytes each, at the same time
two_writers() {
	dd if=/dev/zero of=$DEV bs=4096 count=$BLOCKS 2>/dev/null &
	_a=$!
	dd if=/dev/zero of=$DEV bs=4096 count=$BLOCKS 2>/dev/null &
	wait $_a $!
}

case $1 in
default)
	is "$(nproc)" 2 "the guest has two CPUs"
	insmod race.ko
	is $? 0 "insmod succeeds"
	two_writers
	is "$(cat $DEV)" "$WANT" "with the mutex, two writers of $((WANT / 2)) bytes each count $WANT"
	rmmod race
	is $? 0 "rmmod succeeds"
	;;

race)
	# Same load without the mutex, on a kernel built with KCSAN.
	insmod race.ko locked=0
	expect_later "BUG: KCSAN: data-race in race_write"
	two_writers
	GOT=$(cat $DEV)
	echo "    without the mutex: counted $GOT of $WANT, $((WANT - GOT)) additions lost"
	check "without the mutex some additions are lost" [ "$GOT" -lt "$WANT" ]
	rmmod race
	;;
esac
