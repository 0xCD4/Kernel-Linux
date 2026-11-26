#!/usr/bin/env bash
# Take pictures of the guest's own screen for the README.
#
#   docs/capture.sh 6.18.65            every picture, light and dark
#   docs/capture.sh 6.18.65 oops       only the named pictures
#
# Needs the kernel flavours "screen" and "kcsan+screen" (lab/kernel.sh <version> <flavour>) and
# python3. For each picture QEMU boots one scenario with a graphical console. The guest sets the
# two console colours of the theme and clears the screen (lab/guest/init, kl.theme). When the
# scenario has reached its end, QEMU's "screendump" command writes the framebuffer to a PNG file.
# Nothing is drawn on the picture afterwards. docs/crop.py only cuts a rectangle out of it.
#
# Full screens go to $KL_CACHE/screens/<version>/, next to the serial log of the same boot.
set -euo pipefail
. "$(dirname "$0")/../lab/common.sh"

ver=${1:?usage: docs/capture.sh <version> [picture...]}
shift
only=" $* "
accel=${KL_ACCEL:-tcg}
out=$CACHE/screens/$ver
sock=$out/qmp.sock
mkdir -p "$out"

# 0x39a is 3840x2160 with 32 bits per pixel in the mode list of QEMU's VGA BIOS. With the
# 16x32 console font that is 240 columns and 67 rows.
mode=0x39a

# picture <name> <flavour> <scenario> <steps> <text in the serial log that ends the wait> [cmdline]
picture() {
	local name=$1 flavour=$2 scenario=$3 steps=$4 marker=$5 extra=${6:-}
	local kdir image theme log pid waited
	[ "$only" = "  " ] || [[ $only == *" $name "* ]] || return 0
	kdir=$(build_dir "$ver" "$flavour")
	image=$(bash "$ROOT/lab/guest.sh" "$ver" "$flavour")

	for theme in light dark; do
		log=$out/$name-$theme.log
		rm -f "$sock" "$log"
		# shellcheck disable=SC2086
		qemu-system-x86_64 ${QEMU_ARGS:-} \
			-machine q35 -accel "$accel" -cpu max -smp 2 -m 1G \
			-vga none -device VGA,vgamem_mb=64 \
			-kernel "$kdir/arch/x86/boot/bzImage" -initrd "$image" \
			-append "console=ttyS0 console=tty0 vga=$mode fbcon=font:TER16x32 panic=0 kl.theme=$theme kl.scenario=$scenario kl.steps=$steps $extra" \
			-display none -monitor none -serial "file:$log" -qmp "unix:$sock,server,nowait" -no-reboot < /dev/null &
		pid=$!
		waited=0
		until grep -qF -- "$marker" "$log" 2>/dev/null; do
			sleep 1
			waited=$((waited + 1))
			if [ "$waited" -gt 600 ] || ! kill -0 "$pid" 2>/dev/null; then
				kill "$pid" 2>/dev/null || true
				die "$name ($theme): \"$marker\" never appeared in $log"
			fi
		done
		sleep 2
		python3 "$ROOT/docs/qmp.py" "$sock" screendump "{\"filename\": \"$out/$name-$theme.png\", \"format\": \"png\"}" >/dev/null
		python3 "$ROOT/docs/qmp.py" "$sock" quit >/dev/null || true
		wait "$pid" 2>/dev/null || true
		echo "$out/$name-$theme.png"
	done
}

picture oops screen stale-file 05-lifetime "end Kernel panic" oops=panic
picture kcsan kcsan+screen race 06-race "KL-HOLD"
picture kaslr screen default 04-kaslr "KL-HOLD"
