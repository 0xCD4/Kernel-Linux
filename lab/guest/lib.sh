# Helpers for the test scripts that run inside the guest (busybox sh).
#
# Every result is one line on the serial console:
#   KL: ok - <step>: <what was checked>
#   KL: not ok - <step>: <what was checked> (<detail>)
# A line "KL-EXPECT <text>" asks the host to find <text> later in the same log. Tests use it
# for things the guest cannot report itself, such as the kernel's last words in a panic.

t_ok() {
	echo "KL: ok - $STEP: $1"
}

t_fail() {
	echo "KL: not ok - $STEP: $1${2:+ ($2)}"
}

t_skip() {
	echo "KL: ok - $STEP: $1 # SKIP $2"
}

# check <description> <command...>   passes when the command succeeds
check() {
	_d=$1
	shift
	if "$@"; then t_ok "$_d"; else t_fail "$_d"; fi
}

# check_not <description> <command...>   passes when the command fails
check_not() {
	_d=$1
	shift
	if "$@"; then t_fail "$_d"; else t_ok "$_d"; fi
}

# is <got> <want> <description>
is() {
	if [ "$1" = "$2" ]; then t_ok "$3"; else t_fail "$3" "got '$1', want '$2'"; fi
}

# expect_later <text>   the host fails the run unless <text> shows up after this line
expect_later() {
	echo "KL-EXPECT $1"
}

# log_has <text>   true when the kernel log contains <text>
log_has() {
	dmesg | grep -qF -- "$1"
}

# loaded <module>   true when the module is in /proc/modules
loaded() {
	grep -q "^$1 " /proc/modules
}

# major_of <name>   major number of a character device registered under <name>
major_of() {
	awk -v n="$1" '$2 == n { print $1; exit }' /proc/devices
}
