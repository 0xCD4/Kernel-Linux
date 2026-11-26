#!/usr/bin/env bash
# Build every step against one kernel and pack the guest: a static busybox, lab/guest/init,
# and for each step its test script, its modules and its programs.
#
#   lab/guest.sh 6.18.65 [flavour]     prints the path of the initramfs
#
# Exit status 3 means that this kernel flavour has not been built yet.
set -euo pipefail
. "$(dirname "$0")/common.sh"

ver=${1:?usage: lab/guest.sh <version> [flavour]}
flavour=${2:-}
kdir=$(build_dir "$ver" "$flavour")
tree=$CACHE/stage/$ver/${flavour:-plain}
root=$tree/root
image=$tree/initramfs.cpio.gz

[ -f "$kdir/arch/x86/boot/bzImage" ] || exit 3

# lab/run.sh boots several scenarios from the same image and passes the same KL_RUN_ID each time.
if [ -n "${KL_RUN_ID:-}" ] && [ "$(cat "$tree/.run-id" 2>/dev/null)" = "$KL_RUN_ID" ]; then
	echo "$image"
	exit 0
fi

busybox=${BUSYBOX:-$(command -v busybox || true)}
[ -n "$busybox" ] || die "no busybox in PATH; set BUSYBOX to a statically linked busybox"
if ldd "$busybox" >/dev/null 2>&1; then
	die "$busybox is dynamically linked; the guest has no shared libraries"
fi
command -v cpio >/dev/null || die "cpio not found"

rm -rf "$tree"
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
# Link-time addresses of the kernel image, for step 4.
grep -E ' (_text|_stext|_etext)$' "$kdir/System.map" > "$root/kl/System.map"

: > "$tree/warnings"
for step in $STEPS; do
	cp -r "$ROOT/$step" "$tree/src/$step"
	make -s -C "$tree/src/$step" KDIR="$kdir" CC="$CC" STATIC=1 > "$tree/src/$step.log" 2>&1 || {
		cat "$tree/src/$step.log" >&2
		die "$step does not build against linux-$ver${flavour:+ ($flavour)}"
	}
	grep 'warning:' "$tree/src/$step.log" >> "$tree/warnings" || true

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

(cd "$root" && find . -print0 | cpio --null --quiet -o -H newc -R 0:0 | gzip -1) > "$image"
echo "${KL_RUN_ID:-}" > "$tree/.run-id"
echo "$image"
