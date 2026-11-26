# Step 8 in the guest: five addresses that KASLR chooses at boot.
. /kl/lib.sh

# The module area of an x86-64 kernel built with CONFIG_RANDOMIZE_BASE: MODULES_VADDR and
# MODULES_END in arch/x86/include/asm/pgtable_64_types.h.
MODULES_START=ffffffffc0000000
MODULES_END=ffffffffff000000

# before <a> <b>   true when address a is below address b (both 16 hex digits)
before() {
	awk -v a="x$1" -v b="x$2" 'BEGIN { exit !(a < b) }'
}

# measure   load the module and read the five addresses
measure() {
	insmod layout.ko || return 1
	TEXT=$(awk '$3 == "_stext" { print $1; exit }' /proc/kallsyms)
	MODULE=$(awk '$1 == "layout" { sub(/^0x/, "", $6); print $6 }' /proc/modules)
	DIRECT=$(awk '$1 == "direct_map" { print $2 }' /proc/kl_layout)
	VMALLOC=$(awk '$1 == "vmalloc" { print $2 }' /proc/kl_layout)
	VMEMMAP=$(awk '$1 == "vmemmap" { print $2 }' /proc/kl_layout)
	echo "KL-DATA text=$TEXT module=$MODULE direct_map=$DIRECT vmalloc=$VMALLOC vmemmap=$VMEMMAP"
}

case $1 in
default)
	measure
	is $? 0 "insmod succeeds"
	check "all five addresses could be read" [ -n "$TEXT" -a -n "$MODULE" -a -n "$DIRECT" -a -n "$VMALLOC" -a -n "$VMEMMAP" ]
	check_not "an unprivileged user cannot read /proc/kl_layout" su nobody -s /bin/sh -c "cat /proc/kl_layout" 2>/dev/null
	check "the areas lie in the documented order: direct map, vmalloc, vmemmap, image, modules" \
		eval 'before $DIRECT $VMALLOC && before $VMALLOC $VMEMMAP && before $VMEMMAP $TEXT && before $TEXT $MODULE'
	check "the module was loaded inside the module area" \
		eval '! before $MODULE $MODULES_START && before $MODULE $MODULES_END'
	is "${MODULE#?????????????}" "000" "the module starts on a page boundary"
	rmmod layout
	is $? 0 "rmmod succeeds"
	check_not "/proc/kl_layout is gone" [ -e /proc/kl_layout ]
	;;

layout-off)
	# Booted with "nokaslr": every address must be the one the documentation lists.
	if grep -qw la57 /proc/cpuinfo; then
		LEVELS=5 D=ff11000000000000 V=ffa0000000000000 M=ffd4000000000000
	else
		LEVELS=4 D=ffff888000000000 V=ffffc90000000000 M=ffffea0000000000
	fi
	measure
	is "$DIRECT" "$D" "nokaslr: the direct map starts at the documented address for $LEVELS-level paging"
	is "$VMALLOC" "$V" "nokaslr: the vmalloc area starts at the documented address"
	is "$VMEMMAP" "$M" "nokaslr: vmemmap starts at the documented address"
	is "$TEXT" "ffffffff81000000" "nokaslr: the kernel image is at its link address"
	is "$MODULE" "$MODULES_START" "nokaslr: the first module is loaded at the start of the module area"
	rmmod layout
	;;

survey)
	# One boot of lab/survey.sh: print the addresses and nothing else.
	measure
	;;
esac
