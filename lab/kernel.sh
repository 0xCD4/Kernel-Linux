#!/usr/bin/env bash
# Fetch, check and build one Linux release for the lab.
#
#   lab/kernel.sh 6.18.65          x86_64_defconfig plus lab/lab.config
#   lab/kernel.sh 6.18.65 kcsan    the same, plus lab/kcsan.config, in its own build directory
#
# The tarball comes from cdn.kernel.org. Its SHA-256 is compared with the value in kernel.org's
# sha256sums.asc. The PGP signature on that list is not checked here.
set -euo pipefail
. "$(dirname "$0")/common.sh"

ver=${1:?usage: lab/kernel.sh <version> [flavor]}
flavor=${2:-}
major=${ver%%.*}
url=https://cdn.kernel.org/pub/linux/kernel/v$major.x
src=$CACHE/src/linux-$ver
tarball=$CACHE/src/linux-$ver.tar.xz
sums=$CACHE/src/sha256sums-$major.asc
out=$(build_dir "$ver" "$flavor")

mkdir -p "$CACHE/src" "$out"

if [ ! -d "$src" ]; then
	if [ ! -f "$tarball" ]; then
		echo "fetching linux-$ver.tar.xz"
		curl -fsSL -o "$tarball.part" "$url/linux-$ver.tar.xz"
		mv "$tarball.part" "$tarball"
	fi
	curl -fsSL -o "$sums" "$url/sha256sums.asc"
	want=$(awk -v f="linux-$ver.tar.xz" '$2 == f { print $1 }' "$sums")
	have=$(sha256sum "$tarball" | cut -d' ' -f1)
	[ -n "$want" ] || die "linux-$ver.tar.xz is not listed in $url/sha256sums.asc"
	[ "$want" = "$have" ] || die "SHA-256 of $tarball is $have, kernel.org lists $want"
	echo "sha256 $have matches kernel.org"
	tar -C "$CACHE/src" -xf "$tarball"
fi

frags=("$ROOT/lab/lab.config")
if [ -n "$flavor" ]; then
	[ -f "$ROOT/lab/$flavor.config" ] || die "no lab/$flavor.config"
	frags+=("$ROOT/lab/$flavor.config")
fi

stamp=$out/.lab-config
want_stamp=$(cat "${frags[@]}" | sha256sum | cut -d' ' -f1)
if [ ! -f "$out/.config" ] || [ "$(cat "$stamp" 2>/dev/null)" != "$want_stamp" ]; then
	kmake "$src" "$out" x86_64_defconfig >/dev/null
	(cd "$out" && "$src/scripts/kconfig/merge_config.sh" -m -O "$out" "$out/.config" "${frags[@]}" >/dev/null)
	kmake "$src" "$out" olddefconfig >/dev/null
	# An option that a fragment asks for and that Kconfig dropped would make a test meaningless.
	for opt in $(grep -h '^CONFIG_[A-Z0-9_]*=y' "${frags[@]}" | cut -d= -f1); do
		grep -q "^$opt=y" "$out/.config" || die "$opt=y was requested but is not in the final config of linux-$ver"
	done
	echo "$want_stamp" > "$stamp"
fi

echo "building linux-$ver${flavor:+ ($flavor)} with $($CC --version | head -n1)"
kmake "$src" "$out" -j"$JOBS" bzImage modules > "$out/build.log" 2>&1 || {
	grep -n 'error' "$out/build.log" | head -n 20 >&2
	die "kernel build failed, full log in $out/build.log"
}
echo "kernel ready: $out/arch/x86/boot/bzImage"
