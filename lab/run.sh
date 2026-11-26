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
limit=${KL_TIMEOUT:-180}
stage=$CACHE/stage/$ver
logs=$CACHE/logs/$ver

busybox=${BUSYBOX:-$(command -v busybox || true)}
[ -n "$busybox" ] || die "no busybox in PATH; set BUSYBOX to a statically linked busybox"
if ldd "$busybox" >/dev/null 2>&1; then
	die "$busybox is dynamically linked; the guest has no shared libraries"
fi
command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 not found"
command -v cpio >/dev/null || die "cpio not found"

rm -rf "$stage" "$logs"
mkdir -p "$stage" "$logs"

# build_guest <flavor>: compile the steps against that kernel build and pack the initramfs.
build_guest() {
	local flavor=$1 kdir tree root step f
	kdir=$(build_dir "$ver" "$flavor")
	tree=$stage/${flavor:-plain}
	root=$tree/root
	[ -f "$tree/initramfs.cpio.gz" ] && return 0
	[ -f "$kdir/arch/x86/boot/bzImage" ] || return 1

	mkdir -p "$root"/{bin,kl,proc,sys,dev,tmp,etc} "$tree/src"
	cp "$busybox" "$root/bin/busybox"
	for f in $("$busybox" --list); do
		[ "$f" = busybox ] || ln -sf busybox "$root/bin/$f"
	done
	printf 'root:x:0:0:root:/:/bin/sh\nnobody:x:65534:65534:nobody:/tmp:/bin/sh\n' > "$root/etc/passwd"
	printf 'root:x:0:\nnobody:x:65534:\n' > "$root/etc/group"
	cp "$ROOT/lab/guest/init" "$root/init"
	cp "$ROOT/lab/guest/lib.sh" "$root/kl/lib.sh"
	chmod 755 "$root/init"
	# Link-time addresses of the kernel image, for the programs that compare them with run time.
	grep -E ' (_text|_stext|_etext)$' "$kdir/System.map" > "$root/kl/System.map"

	for step in $STEPS; do
		cp -r "$ROOT/$step" "$tree/src/$step"
		make -s -C "$tree/src/$step" KDIR="$kdir" CC="$CC" STATIC=1 > "$tree/src/$step.log" 2>&1 || {
			cat "$tree/src/$step.log" >&2
			die "$step does not build against linux-$ver${flavor:+ ($flavor)}"
		}
		if grep -q 'warning:' "$tree/src/$step.log"; then
			echo "compiler warnings in $step:" >&2
			grep 'warning:' "$tree/src/$step.log" >&2
			warned=1
		fi
		# The guest gets the test script, the modules and the programs the step built.
		mkdir -p "$root/kl/$step"
		for f in "$tree/src/$step"/*; do
			case ${f##*/} in
			test.sh | *.ko) cp "$f" "$root/kl/$step/" ;;
			*.* | Makefile) ;;
			*) [ -f "$f" ] && [ "$(head -c 4 "$f" | tail -c 3)" = ELF ] && cp "$f" "$root/kl/$step/" ;;
			esac
		done
	done

	(cd "$root" && find . -print0 | cpio --null --quiet -o -H newc -R 0:0 | gzip -1) > "$tree/initramfs.cpio.gz"
}

total_ok=0
total_bad=0
warned=0
summary=$logs/summary.txt
: > "$summary"

say() {
	echo "$*" | tee -a "$summary"
}

# judge <scenario> <end> <log>: print one line per check, count passes and failures.
judge() {
	local name=$1 end=$2 log=$3 txt=$3.txt lineno text line
	tr -d '\r' < "$log" > "$txt"

	while IFS= read -r line; do
		say "  ${line#KL: }"
		case $line in
		"KL: ok "*) total_ok=$((total_ok + 1)) ;;
		*) total_bad=$((total_bad + 1)) ;;
		esac
	done < <(grep -E '^KL: (ok|not ok) ' "$txt" || true)

	host() { # host <0|1> <description>
		if [ "$1" -eq 0 ]; then
			say "  ok - host: $2"
			total_ok=$((total_ok + 1))
		else
			say "  not ok - host: $2"
			total_bad=$((total_bad + 1))
		fi
	}

	while IFS=: read -r lineno text; do
		text=${text#KL-EXPECT }
		tail -n +"$((lineno + 1))" "$txt" | grep -qF -- "$text" && host 0 "the log then says \"$text\"" ||
			host 1 "the log then says \"$text\""
	done < <(grep -n '^KL-EXPECT ' "$txt" || true)

	if ! grep -q '^KL-START ' "$txt"; then
		host 1 "the guest booted and started the tests (last line: $(tail -n 1 "$txt" | cut -c1-100))"
		return
	fi
	host 0 "the guest booted and started the tests"
	case $end in
	done | report)
		grep -q '^KL-DONE' "$txt" && host 0 "the guest ran to the end and powered off" ||
			host 1 "the guest ran to the end and powered off"
		;;
	panic)
		grep -q 'Kernel panic - not syncing' "$txt" && ! grep -q '^KL-DONE' "$txt" &&
			host 0 "the kernel panicked before the guest finished, as this scenario intends" ||
			host 1 "the kernel panicked before the guest finished, as this scenario intends"
		;;
	esac
	if [ "$end" = done ]; then
		# Nothing after the start of the tests may look like a kernel bug report.
		if sed -n '/^KL-START /,$p' "$txt" | grep -E 'BUG:|WARNING:|Oops|Call Trace:|general protection|UBSAN:|KASAN:|KCSAN:|refcount_t:|sleeping function called|circular locking' > "$log.dirty"; then
			host 1 "the kernel log has no bug report (see $(basename "$log").dirty)"
		else
			rm -f "$log.dirty"
			host 0 "the kernel log has no bug report"
		fi
	fi
}

say "linux-$ver, $(qemu-system-x86_64 --version | head -n1), accel=$accel, $($CC --version | head -n1)"

while read -r name steps flavor end extra; do
	case $name in '' | '#'*) continue ;; esac
	[ "$only" = "  " ] || [[ $only == *" $name "* ]] || continue
	[ "$steps" = all ] && steps=
	[ "$flavor" = - ] && flavor=
	[ "$extra" = - ] && extra=

	say ""
	say "scenario $name${flavor:+ (kernel flavor: $flavor)}"
	if ! build_guest "$flavor"; then
		say "  NOT RUN: no kernel in $(build_dir "$ver" "$flavor"); build it with lab/kernel.sh $ver $flavor"
		skipped="${skipped:-} $name"
		continue
	fi
	kdir=$(build_dir "$ver" "$flavor")
	log=$logs/$name${flavor:+-$flavor}.log
	rc=0
	# shellcheck disable=SC2086
	timeout --foreground -k 5 "$limit" qemu-system-x86_64 ${QEMU_ARGS:-} \
		-machine q35 -accel "$accel" -cpu max -smp 2 -m 1G \
		-kernel "$kdir/arch/x86/boot/bzImage" -initrd "$stage/${flavor:-plain}/initramfs.cpio.gz" \
		-append "console=ttyS0 panic=-1 kl.scenario=$name ${steps:+kl.steps=$steps} $extra" \
		-display none -monitor none -serial "file:$log" -no-reboot < /dev/null || rc=$?
	if [ "$rc" -eq 124 ]; then
		say "  not ok - host: QEMU finished within $limit seconds"
		total_bad=$((total_bad + 1))
	fi
	judge "$name" "$end" "$log"
done < "$ROOT/lab/scenarios"

say ""
say "linux-$ver: $total_ok passed, $total_bad failed${skipped:+, scenarios not run:$skipped}"
[ "$warned" -eq 0 ] || say "linux-$ver: the build printed compiler warnings (listed above)"
[ "$total_bad" -eq 0 ] && [ "$total_ok" -gt 0 ]
