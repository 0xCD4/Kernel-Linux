#!/usr/bin/env bash
# Boot one kernel many times and tabulate where KASLR put things (step 8).
#
#   lab/survey.sh 6.18.65        32 boots
#   lab/survey.sh 6.18.65 100    100 boots
#
# One more boot with "nokaslr" shows the address each area has without randomisation. The table
# gives, for each area, the lowest and the highest address seen, how many different addresses
# there were, and the largest step that all of them are a multiple of apart. The raw lines and
# the table go to $KL_CACHE/logs/<version>/survey.txt.
set -euo pipefail
. "$(dirname "$0")/common.sh"

ver=${1:?usage: lab/survey.sh <version> [boots]}
boots=${2:-32}
accel=${KL_ACCEL:-tcg}
kdir=$(build_dir "$ver")
logs=$CACHE/logs/$ver
out=$logs/survey.txt
areas="text module direct_map vmalloc vmemmap"

command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 not found"
[ -f "$kdir/arch/x86/boot/bzImage" ] || die "linux-$ver is not built; run: bash lab/kernel.sh $ver"
image=$(bash "$ROOT/lab/guest.sh" "$ver")
mkdir -p "$logs"

# boot <extra kernel command line>: one boot, prints the KL-DATA line of the guest
boot() {
	local log=$logs/survey-boot.log
	# shellcheck disable=SC2086
	timeout --foreground -k 5 "${KL_TIMEOUT:-600}" qemu-system-x86_64 ${QEMU_ARGS:-} \
		-machine q35 -accel "$accel" -cpu max -smp 2 -m 1G \
		-kernel "$kdir/arch/x86/boot/bzImage" -initrd "$image" \
		-append "console=ttyS0 panic=-1 kl.scenario=survey kl.steps=08-layout $1" \
		-display none -monitor none -serial "file:$log" -no-reboot < /dev/null || true
	tr -d '\r' < "$log" | grep '^KL-DATA ' || die "a boot printed no KL-DATA line, see $log"
}

# value <KL-DATA line> <area>: the address of one area, as 16 hex digits
value() {
	echo "$1" | tr ' ' '\n' | sed -n "s/^$2=//p"
}

gcd() {
	local a=$1 b=$2 t
	while [ "$b" -ne 0 ]; do
		t=$((a % b))
		a=$b
		b=$t
	done
	echo "$a"
}

base=$(boot nokaslr)
{
	echo "linux-$ver, $(qemu-system-x86_64 --version | head -n1), accel=$accel"
	echo
	echo "one boot with nokaslr"
	echo "$base"
	echo
	echo "$boots boots with KASLR"
} | tee "$out"

lines=()
for _ in $(seq 1 "$boots"); do
	line=$(boot "")
	echo "$line" | tee -a "$out"
	lines+=("$line")
done

{
	echo
	echo "where each area started in $boots boots"
	printf '%-11s %-17s %-17s %-17s %-9s %s\n' area "with nokaslr" lowest highest different "apart by multiples of"
	for a in $areas; do
		# Kernel addresses are negative as signed 64-bit numbers. Their order and their
		# differences still come out right in shell arithmetic.
		sorted=$(for line in "${lines[@]}"; do echo $((16#$(value "$line" "$a"))); done | sort -n | uniq)
		low=$(echo "$sorted" | head -n 1)
		high=$(echo "$sorted" | tail -n 1)
		step=0
		for v in $sorted; do
			step=$(gcd "$step" $((v - low)))
		done
		if [ "$step" -eq 0 ]; then step="-"; else step=$(printf '0x%x' "$step"); fi
		printf '%-11s %-17s %-17x %-17x %-9s %s\n' "$a" "$(value "$base" "$a")" "$low" "$high" \
			"$(echo "$sorted" | grep -c .)" "$step"
	done
} | tee -a "$out"
