# Shared settings for the lab scripts. Sourced, not executed.
#
# KL_CACHE    where kernel sources, kernel builds and logs go (default: .cache in the repository)
# KL_ACCEL    QEMU accelerator (default: tcg, the only one the published results were produced with)
# KMAKE_ARGS  extra arguments for every kernel make, for example HOSTCFLAGS=-I/opt/elf/include
# CC          compiler for the kernel, the modules and the test programs (default: gcc)
# JOBS        parallel make jobs (default: number of CPUs)

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CACHE=${KL_CACHE:-$ROOT/.cache}
JOBS=${JOBS:-$(nproc)}
CC=${CC:-gcc}
STEPS=$(cd "$ROOT" && ls -d [0-9][0-9]-*/ | tr -d /)

die() {
	echo "error: $*" >&2
	exit 1
}

# kmake <source dir> <build dir> <make arguments...>
kmake() {
	local src=$1 out=$2
	shift 2
	# shellcheck disable=SC2086
	make -C "$src" O="$out" CC="$CC" ${KMAKE_ARGS:-} "$@"
}

# build_dir <version> [flavour]
build_dir() {
	echo "$CACHE/build/$1${2:+-$2}"
}
