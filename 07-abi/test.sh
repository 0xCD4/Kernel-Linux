# Step 7 in the guest: one request, three struct layouts, a 32-bit and a 64-bit caller.
. /kl/lib.sh
[ "$1" = default ] || exit 0

# field <output> <struct name> <column>   one word from the line of that struct
field() {
	echo "$1" | awk -v n="$2" -v c="$3" '$1 == n { print $c }'
}

# show <program name> <output>
show() {
	echo "$2" | sed "s/^/    $1: /"
}

insmod abi.ko
is $? 0 "insmod succeeds"
check "the kernel created /dev/abi" [ -c /dev/abi ]

OUT64=$(./abi64)
RC64=$?
show abi64 "$OUT64"
is "$RC64" 0 "the 64-bit caller gets its buffer filled through all three structs"

OUT32=$(./abi32)
RC32=$?
show abi32 "$OUT32"
if [ $RC32 -eq 126 ] || [ $RC32 -eq 127 ]; then
	t_skip "the 32-bit caller" "this kernel cannot run 32-bit programs"
	rmmod abi
	exit 0
fi

# What the two programs make of the same three declarations.
is "$(field "$OUT64" native 3) and $(field "$OUT32" native 3)" "16 and 8" \
	"abi_native, a pointer and a long, is 16 bytes in the 64-bit program and 8 in the 32-bit one"
is "$(field "$OUT64" padded 3) and $(field "$OUT32" padded 3)" "16 and 12" \
	"abi_padded, a __u32 before a __u64, is 16 bytes in the 64-bit program and 12 in the 32-bit one"
is "$(field "$OUT64" fixed 3) and $(field "$OUT32" fixed 3)" "16 and 16" \
	"abi_fixed is 16 bytes in both"
check "only abi_fixed gives both programs the same command number" [ \
	"$(field "$OUT64" native 5)" != "$(field "$OUT32" native 5)" -a \
	"$(field "$OUT64" padded 5)" != "$(field "$OUT32" padded 5)" -a \
	"$(field "$OUT64" fixed 5)" = "$(field "$OUT32" fixed 5)" ]

is "$RC32" 0 "with the compat handler translating, the 32-bit caller succeeds through all three"
rmmod abi

# The same driver with a compat handler that only widens the pointer to the struct.
insmod abi.ko translate=0
OUT32=$(./abi32)
show "abi32, translate=0" "$OUT32"
is "$(field "$OUT32" native 7)" "-25" "without translation abi_native from 32-bit fails with ENOTTY"
is "$(field "$OUT32" padded 7)" "-25" "without translation abi_padded from 32-bit fails with ENOTTY"
is "$(field "$OUT32" fixed 7) $(field "$OUT32" fixed 8)" "0 filled" \
	"abi_fixed needs no translation: the 32-bit caller's buffer is filled"
./abi64 > /dev/null
is $? 0 "the 64-bit caller is not affected"
rmmod abi
is $? 0 "rmmod succeeds"
