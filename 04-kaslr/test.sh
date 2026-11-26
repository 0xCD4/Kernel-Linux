# Step 4 in the guest: read the KASLR offset and check it against what the kernel itself says.
. /kl/lib.sh

MAP=/kl/System.map
KPTR=/proc/sys/kernel/kptr_restrict
PERF=/proc/sys/kernel/perf_event_paranoid

stext_runtime() {
	awk '$3 == "_stext" { print $1; exit }' /proc/kallsyms
}

# offset_of   the number on the "KASLR Offset:" line of the program's output
offset_of() {
	sed -n 's/^KASLR Offset: \(0x[0-9a-f]*\).*/\1/p'
}

# as_nobody <command>   run a command as the unprivileged user
as_nobody() {
	su nobody -s /bin/sh -c "$1"
}

case $1 in
default)
	OUT=$(./kernel_address -m $MAP)
	is $? 0 "the program exits 0 as root"
	echo "$OUT" | sed 's/^/    /'
	WANT=$(printf '0x%x' $((0x$(stext_runtime) - 0x$(awk '$3 == "_stext" { print $1 }' $MAP))))
	# KASLR picks offset 0 now and then. The program then adds a remark to the line, so only
	# the number is compared.
	is "$(echo "$OUT" | offset_of)" "$WANT" "the offset equals kallsyms _stext minus System.map _stext"
	is "$(./kernel_address | offset_of)" "$WANT" "the built-in x86_64 link address gives the same offset"
	check "the offset is a multiple of 2 MiB, the alignment of the kernel image" [ $((WANT & 0x1fffff)) -eq 0 ]
	check "the offset is below 1 GiB, the size of the kernel image area" [ $((WANT)) -lt $((0x40000000)) ]

	# Who may see kernel addresses? Rows: kptr_restrict, perf_event_paranoid, user.
	echo "    kptr_restrict perf_event_paranoid user   _stext in /proc/kallsyms"
	for combo in "0 2 root shown" "0 2 nobody hidden" "0 1 nobody shown" "1 2 root shown" \
		"1 1 nobody hidden" "2 2 root hidden" "2 1 nobody hidden"; do
		set -- $combo
		echo "$1" > $KPTR
		echo "$2" > $PERF
		if [ "$3" = root ]; then ADDR=$(stext_runtime); else ADDR=$(as_nobody "awk '\$3 == \"_stext\" { print \$1; exit }' /proc/kallsyms"); fi
		if [ "$ADDR" = 0000000000000000 ]; then SEEN=hidden; else SEEN=shown; fi
		echo "    $1             $2                   $3 $ADDR"
		is "$SEEN" "$4" "kptr_restrict=$1 perf_event_paranoid=$2: the address is $4 for $3"
	done

	echo 0 > $KPTR
	echo 2 > $PERF
	as_nobody "/kl/$STEP/kernel_address -m $MAP" > /tmp/out 2> /tmp/err
	is $? 2 "the program exits 2 when the addresses are hidden from it"
	check "and says why" grep -q "hides symbol addresses" /tmp/err
	echo 2 > $KPTR
	./kernel_address -m $MAP > /tmp/out 2> /tmp/err
	is $? 2 "with kptr_restrict=2 it exits 2 even as root"
	echo 0 > $KPTR
	;;

kaslr-on)
	# The kernel prints its own offset when it panics. Read ours first, then make it panic.
	OUT=$(./kernel_address -m $MAP)
	echo "$OUT" | sed 's/^/    /'
	OFFSET=$(echo "$OUT" | offset_of)
	LINK=$(echo "$OUT" | sed -n 's/^_stext at link time: \(0x[0-9a-f]*\).*/\1/p')
	dmesg -n 8
	expect_later "Kernel Offset: $OFFSET from $LINK"
	echo c > /proc/sysrq-trigger
	;;

kaslr-off)
	# Booted with "nokaslr": the offset must be 0, and the panic message must agree.
	OUT=$(./kernel_address -m $MAP)
	is $? 0 "the program exits 0 when KASLR is off"
	echo "$OUT" | sed 's/^/    /'
	is "$(echo "$OUT" | tail -n 1)" "KASLR Offset: 0x0 (the kernel runs at its link address)" "the offset is 0 under nokaslr"
	dmesg -n 8
	expect_later "Kernel Offset: disabled"
	echo c > /proc/sysrq-trigger
	;;
esac
