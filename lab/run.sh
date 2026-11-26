#!/usr/bin/env bash
# Build every step against one kernel, boot it in QEMU and judge the results.
#
#   lab/run.sh 6.18.65                 all scenarios in lab/scenarios
#   lab/run.sh 6.18.65 default         only the named scenarios
#
# Needs a kernel built by lab/kernel.sh, qemu-system-x86_64, cpio and a statically linked busybox
# (first "busybox" in PATH, or the file named by BUSYBOX). QEMU_ARGS is prepended to the QEMU
# command line. Logs go to $KL_CACHE/logs/<version>/.
set -euo pipefail
. "$(dirname "$0")/common.sh"

ver=${1:?usage: lab/run.sh <version> [scenario...]}
shift
only=" $* "

accel=${KL_ACCEL:-tcg}
limit=${KL_TIMEOUT:-600}
logs=$CACHE/logs/$ver
summary=$logs/summary.txt
export KL_RUN_ID=$$

command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 not found"
# Old logs of this version go, the output of lab/survey.sh in the same directory stays.
mkdir -p "$logs"
find "$logs" -maxdepth 1 -type f ! -name 'survey*' -delete

total_ok=0
total_bad=0
skipped=
warnings=

say() {
	echo "$*" | tee -a "$summary"
}

# host <0|1> <description>: one check made on the host, from the serial log
host() {
	if [ "$1" -eq 0 ]; then
		say "  ok - host: $2"
		total_ok=$((total_ok + 1))
	else
		say "  not ok - host: $2"
		total_bad=$((total_bad + 1))
	fi
}

# judge <end> <log>: print one line per check, count passes and failures
judge() {
	local end=$1 log=$2 txt=$2.txt lineno text line
	tr -d '\r' < "$log" > "$txt"

	while IFS= read -r line; do
		say "  ${line#KL: }"
		case $line in
		"KL: ok "*) total_ok=$((total_ok + 1)) ;;
		*) total_bad=$((total_bad + 1)) ;;
		esac
	done < <(grep -E '^KL: (ok|not ok) ' "$txt" || true)

	while IFS=: read -r lineno text; do
		text=${text#KL-EXPECT }
		if tail -n +"$((lineno + 1))" "$txt" | grep -qF -- "$text"; then
			host 0 "the log then says \"$text\""
		else
			host 1 "the log then says \"$text\""
		fi
	done < <(grep -n '^KL-EXPECT ' "$txt" || true)

	if ! grep -q '^KL-START ' "$txt"; then
		host 1 "the guest booted and started the tests (last line: $(tail -n 1 "$txt" | cut -c1-100))"
		return
	fi
	host 0 "the guest booted and started the tests"

	case $end in
	done | report)
		if grep -q '^KL-DONE' "$txt"; then
			host 0 "the guest ran to the end and powered off"
		else
			host 1 "the guest ran to the end and powered off"
		fi
		;;
	panic)
		if grep -q 'Kernel panic - not syncing' "$txt" && ! grep -q '^KL-DONE' "$txt"; then
			host 0 "the kernel panicked before the guest finished, as this scenario intends"
		else
			host 1 "the kernel panicked before the guest finished, as this scenario intends"
		fi
		;;
	esac

	if [ "$end" = done ]; then
		# Nothing after the start of the tests may look like a kernel bug report.
		#
		# One known report is set aside and listed instead of counted. Linux 5.15 reads
		# owner->on_cpu without a marker in mutex_spin_on_owner() (kernel/locking/mutex.c),
		# and KCSAN reports that now and then when two CPUs want the same mutex. The race is
		# inside the kernel's own lock. From 6.1 on the read is marked with READ_ONCE().
		sed -n '/^KL-START /,$p' "$txt" | sed 's/^\[ *[0-9.]*\] //' |
			grep -E 'BUG:|WARNING:|Oops|Call Trace:|general protection|UBSAN:|KASAN:|KCSAN:|refcount_t:|sleeping function called|circular locking' > "$log.dirty" || true
		grep -E '^BUG: KCSAN: data-race in mutex_spin_on_owner\+[0-9a-fx/]+$' "$log.dirty" | sort -u > "$log.kernel-races" || true
		if grep -v -x -F -f "$log.kernel-races" "$log.dirty" | grep -q .; then
			host 1 "the kernel log has no bug report (see $(basename "$log").dirty)"
		else
			rm -f "$log.dirty"
			host 0 "the kernel log has no bug report"
		fi
		while IFS= read -r line; do
			say "  note - host: known KCSAN report in the kernel's mutex code, not counted: ${line#BUG: KCSAN: }"
		done < "$log.kernel-races"
		[ -s "$log.kernel-races" ] || rm -f "$log.kernel-races"
	fi
}

: > "$summary"
say "linux-$ver, $(qemu-system-x86_64 --version | head -n1), accel=$accel, $($CC --version | head -n1)"

while read -r name steps flavour end extra; do
	case $name in '' | '#'*) continue ;; esac
	[ "$only" = "  " ] || [[ $only == *" $name "* ]] || continue
	[ "$steps" = all ] && steps=
	[ "$flavour" = - ] && flavour=
	[ "$extra" = - ] && extra=

	say ""
	say "scenario $name${flavour:+ (kernel flavour: $flavour)}"
	rc=0
	image=$(bash "$ROOT/lab/guest.sh" "$ver" "$flavour" < /dev/null) || rc=$?
	if [ "$rc" -eq 3 ]; then
		say "  NOT RUN: this kernel is not built; build it with: bash lab/kernel.sh $ver${flavour:+ $flavour}"
		skipped="$skipped $name${flavour:+($flavour)}"
		continue
	fi
	[ "$rc" -eq 0 ] || exit "$rc"
	if [ -s "$(dirname "$image")/warnings" ]; then
		warnings=$(dirname "$image")/warnings
	fi

	kdir=$(build_dir "$ver" "$flavour")
	log=$logs/$name${flavour:+-$flavour}.log
	rc=0
	# shellcheck disable=SC2086
	timeout --foreground -k 5 "$limit" qemu-system-x86_64 ${QEMU_ARGS:-} \
		-machine q35 -accel "$accel" -cpu max -smp 2 -m 1G \
		-kernel "$kdir/arch/x86/boot/bzImage" -initrd "$image" \
		-append "console=ttyS0 panic=-1 kl.scenario=$name ${steps:+kl.steps=$steps} $extra" \
		-display none -monitor none -serial "file:$log" -no-reboot < /dev/null || rc=$?
	if [ "$rc" -eq 124 ]; then
		host 1 "QEMU finished within $limit seconds"
	fi
	judge "$end" "$log"
done < "$ROOT/lab/scenarios"

say ""
say "linux-$ver: $total_ok passed, $total_bad failed${skipped:+, not run:$skipped}"
if [ -n "$warnings" ]; then
	say "linux-$ver: the steps did not build without compiler warnings:"
	sort -u "$warnings" | tee -a "$summary"
fi
[ "$total_bad" -eq 0 ] && [ "$total_ok" -gt 0 ]
