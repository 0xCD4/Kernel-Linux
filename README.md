<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/img/oops-dark.png">
    <img src="docs/img/oops-light.png" width="100%" alt="Text console of a Linux 6.18.65 guest in QEMU. Two test lines say that an open file did not raise the module's reference count and that rmmod succeeded. Then the kernel prints: BUG: unable to handle page fault, supervisor read access in kernel mode, Oops, RIP in __x64_sys_ioctl.">
  </picture>
</p>

<sub>Screen of the QEMU guest, Linux 6.18.65, first 15 lines of the scenario <code>stale-file</code>. A module was removed while another process had its device open, and the next system call on that file crashed the kernel. Captured with QEMU's <code>screendump</code>. How it was cut and framed is in <a href="docs/SOURCES.md">docs/SOURCES.md</a>.</sub>

# Kernel-Linux

Six small steps into the Linux kernel, each with a test that boots a real kernel in QEMU.

The steps start with a module that prints one line and end with a data race that the kernel reports by itself. All six build and pass on six kernel releases from 5.15 to 7.3, and on the same releases built with KASAN, lockdep and KCSAN. Four scenarios end in a kernel panic on purpose, and the test checks what the kernel says while it goes down.

## The steps

| Step | What it builds | What its test establishes |
|---|---|---|
| [01-hello](01-hello) | A module with an init function, an exit function and one parameter | The two log lines appear, the parameter arrives, loading sets the out-of-tree taint flag |
| [02-chardev](02-chardev) | A character device that keeps 100 bytes | It behaves like a small file, a full device answers `ENOSPC`, `rmmod` is refused while it is open, a reader on a second CPU never sees a half written line |
| [03-ioctl](03-ioctl) | A device with two ioctl commands and a `/dev` node the kernel creates | A 32-bit and a 64-bit caller compute the same command numbers and both get their value back |
| [04-kaslr](04-kaslr) | A program that prints how far KASLR moved the kernel | The number equals the one the kernel prints in a panic, and a table shows who may read kernel addresses |
| [05-lifetime](05-lifetime) | A module that owns an open file and a timer | What the kernel does when `rmmod` leaves a pointer into the module behind |
| [06-race](06-race) | A counter that two CPUs update | Exact with a mutex. Without it additions are lost and KCSAN names the two racing lines |

## Run it

You need an x86_64 Linux machine, and WSL2 is enough. On Debian or Ubuntu the tools are in `build-essential flex bison bc libelf-dev libssl-dev cpio curl xz-utils qemu-system-x86 busybox-static`.

```sh
make kernel KERNEL=6.18.65   # fetch from kernel.org, compare the SHA-256, build
make test KERNEL=6.18.65     # build the steps against it, boot QEMU, run every scenario
```

One kernel build took between two and four minutes on a 22 thread machine. A test run prints one line per check and ends with a count.

```text
linux-6.18.65, QEMU emulator version 10.2.1 (Debian 1:10.2.1+ds-1ubuntu3.3), accel=tcg, gcc (Ubuntu 15.2.0-16ubuntu1) 15.2.0

scenario default
  ok - 01-hello: insmod succeeds
  ok - 01-hello: the kernel log has the greeting
  [67 more checks]
  ok - host: the guest booted and started the tests
  ok - host: the guest ran to the end and powered off
  ok - host: the kernel log has no bug report

scenario kaslr-on
  ok - host: the log then says "Kernel Offset: 0x18000000 from 0xffffffff81000000"
  ok - host: the guest booted and started the tests
  ok - host: the kernel panicked before the guest finished, as this scenario intends

  [six more scenarios]

linux-6.18.65: 238 passed, 0 failed
```

`make matrix` does both for every release in [lab/versions](lab/versions). Sources, kernels, guests and logs stay under `.cache/`.

Two more kernel flavours let the kernel check the modules while the tests run. Once they are built, `make test` runs their scenarios as well.

```sh
bash lab/kernel.sh 6.18.65 debug   # KASAN and lockdep
bash lab/kernel.sh 6.18.65 kcsan   # KCSAN
```

Without the lab, `make modules` builds every step for the kernel you are running, and `make modules KDIR=<kernel build tree>` for another one. Both use the kernel's own build system for external modules [6].

## How a run is judged

Every step has a `test.sh` that runs inside the guest and prints `KL: ok` or `KL: not ok` for each check. [lab/run.sh](lab/run.sh) boots the guest once for every line of [lab/scenarios](lab/scenarios) and reads the serial log.

A scenario that should finish fails if the guest does not power off, and it also fails if the kernel log holds anything that looks like a bug report, such as `BUG:`, `WARNING:` or a call trace. That second rule is what makes the KASAN, lockdep and KCSAN runs count.

A scenario that should crash prints `KL-EXPECT <text>` before it pulls the trigger. The host then requires that text further down in the log, and requires the panic.

## Notes on each step

### 01-hello

`hello_init()` runs at `insmod`, `hello_exit()` at `rmmod`, and both write to the kernel log. The test also reads `/proc/sys/kernel/tainted`. Bit 12, value 4096, is set after the first module from outside the kernel tree is loaded [1].

### 02-chardev

`register_chrdev()` reserves a major number and creates nothing in `/dev`, so this step still needs `mknod`. The device keeps 100 bytes and follows the file position. `echo text > /dev/mydev` replaces the content because the shell opens with `O_TRUNC`, `>>` appends, and a write past the end fails with `ENOSPC`.

`read()` and `write()` share a buffer and a length, and two CPUs can be inside them at once. `hammer.c` runs a writer and a reader on two CPUs for two seconds. With the mutex in place no read returned a half written line.

```text
    hammer: 1127909 reads, 0 torn
```

### 03-ioctl

`class_create()` and `device_create()` make `/dev/ioctl_dev` appear without `mknod`. The two commands carry a 32-bit integer.

The last argument of `_IOW()` is the type of the data, and the macro stores its size in the command number [2]. `ioctl32.c` is a 32-bit program without a C library that makes its system calls with `int $0x80`, so the build machine needs no 32-bit libc. The test runs it next to the 64-bit caller and compares the numbers both computed.

```text
    ioctl32: pointer size 4, WR_VALUE 0x40046161, RD_VALUE 0x80046162
    ioctl32: ioctl(WR_VALUE) returned 0
    ioctl32: ioctl(RD_VALUE) returned 0, value -4321
    test_ioctl: pointer size 8, WR_VALUE 0x40046161, RD_VALUE 0x80046162
```

A 32-bit program on a 64-bit kernel reaches a driver through `.compat_ioctl`. Both commands take a pointer to a fixed size integer, so `compat_ptr_ioctl()` is enough [2].

### 04-kaslr

The kernel image is linked for one address and moved by a random offset at boot. `kernel_address` reads `_stext` from `/proc/kallsyms` and subtracts the link address, which it takes from a `System.map` or, on x86_64, from the default of `0xffffffff81000000`.

The kernel prints the same offset itself when it panics [7]. The scenario `kaslr-on` reads the offset, forces a panic with `echo c > /proc/sysrq-trigger`, and the host compares the two. `kaslr-off` boots with `nokaslr` and expects 0 from the program and `Kernel Offset: disabled` from the kernel.

```text
    _stext at run time:  0xffffffff99000000 (/proc/kallsyms)
    _stext at link time: 0xffffffff81000000 (/kl/System.map)
    KASLR Offset: 0x18000000
KL-EXPECT Kernel Offset: 0x18000000 from 0xffffffff81000000
[    2.607753] Kernel Offset: 0x18000000 from 0xffffffff81000000 (relocation range: 0xffffffff80000000-0xffffffffbfffffff)
```

Whether a process sees real addresses in `/proc/kallsyms` depends on two settings. The test goes through seven combinations as root and as an unprivileged user.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/img/kaslr-dark.png">
    <img src="docs/img/kaslr-light.png" width="100%" alt="Console of the guest during step 4. The program prints the run-time and link-time address of _stext and the KASLR offset. A table follows with kptr_restrict, perf_event_paranoid, user and the address of _stext each of them read from /proc/kallsyms.">
  </picture>
</p>

<sub>Screen of the QEMU guest, Linux 6.18.65, scenario <code>default</code> with only step 4. With <code>kptr_restrict=0</code> and <code>perf_event_paranoid=1</code> the user <code>nobody</code> reads the real address of <code>_stext</code>.</sub>

With `kptr_restrict` at 0 an unprivileged user gets the real addresses as soon as `perf_event_paranoid` is 1 or lower. The code that decides this is `kallsyms_show_value()` [3], and the sysctl documentation describes the two settings [4].

### 05-lifetime

`rmmod` frees the code and the data of a module. This step hands the kernel two pointers into the module and has one switch for each to leave it behind.

With `keep_owner=0` the `file_operations` have no `.owner`. An open file takes its reference on the module through that field [8]. Without it the file does not count as a user, `rmmod` succeeds, and the file keeps pointing at freed memory. The picture at the top is that scenario. Its log continues like this.

```text
[    2.626460] Modules linked in: [last unloaded: lifetime(O)]
[    2.630054] Kernel panic - not syncing: Fatal exception
```

With `stop_timer=0` the exit function does not stop the timer. The timer stays queued, and its `timer_list` lived in the module's data. A tenth of a second after `rmmod` the kernel comes to that timer and faults while writing to the freed structure.

```text
[    3.635114] BUG: unable to handle page fault for address: ffffffffc03be1c8
[    3.635793] #PF: supervisor write access in kernel mode
[    3.638459] RIP: 0010:__run_timers+0xd5/0x280
[    3.644461] Modules linked in: [last unloaded: lifetime(O)]
[    3.648077] Kernel panic - not syncing: Fatal exception in interrupt
```

With both switches at their default the test opens the device, watches the reference count go from 0 to 1, sees `rmmod` refused, closes the file and removes the module.

### 06-race

Every byte written to `/dev/race` adds one to a counter. Two processes write 1,048,576 bytes each at the same time. With the mutex the counter ends at 2,097,152 on every kernel in the table below.

The scenario `race` loads the module with `locked=0` on a KCSAN kernel.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/img/kcsan-dark.png">
    <img src="docs/img/kcsan-light.png" width="100%" alt="Console of the guest during the race scenario. The kernel prints BUG: KCSAN: data-race in race_write / race_write, with the call stack of a write on cpu 0 and of a read on cpu 1. The report ends with the line Reported by Kernel Concurrency Sanitizer.">
  </picture>
</p>

<sub>Screen of the QEMU guest, Linux 6.18.65 built with KCSAN, scenario <code>race</code>. The numbers differ between the light and the dark picture because each is a boot of its own.</sub>

KCSAN reports the two accesses with their call stacks [5]. The count that the test prints afterwards is short of the expected one.

```text
    without the mutex: counted 1679051 of 2097152, 418101 additions lost
```

## What the first version got wrong

The first version of this repository had four of these steps and no tests. Built and run as published (commit `b9fb20c`), it showed the following. Every row is fixed. All of them except the double unregistration, which has no visible effect on these kernels, are covered by a check.

| Where | What happened | Evidence |
|---|---|---|
| Directory names | `Hello_world#1` does not build on 5.15.226 and 6.1.193 | `fixdep: error opening file: .../Hello_world: No such file or directory` |
| Character driver, ioctl driver | No `.owner`, so `rmmod` succeeded with the device open and the kernel crashed when that file was used | `BUG: unable to handle page fault`, `RIP: filp_flush+0x22` on 6.18.65 |
| Character driver | `write()` ignored the file position | 12 bytes in three calls left `ijkl`, a 150 byte write left 50 bytes |
| Character driver | No lock around the buffer | `hammer` counted 157,135 torn reads out of 1,593,798, and KCSAN reported `data-race in device_read / device_write` |
| ioctl driver | `_IOW('a', 'a', int32_t *)` put the size of a pointer into the number, and there was no `.compat_ioctl` | A 32-bit caller computed `0x40046161`, the driver expected `0x40086161`, the call returned `ENOTTY` |
| ioctl driver | `class_create(name)` with one argument | Does not compile before 6.4. `macro 'class_create' requires 2 arguments` on 5.15.226 and 6.1.193 |
| ioctl driver | `class_unregister()` followed by `class_destroy()` | The class is unregistered twice. No visible effect on 6.18.65, where the second call finds nothing and returns |
| KASLR program | Printed nothing under `nokaslr`, and `Could not find _stext symbol` under `kptr_restrict=2` | Exit status 0 in both cases |

The tests of this version were also run against those first sources, to make sure they can fail. Against the first sources 31 of 68 checks fail and three of the five boots never finish. Some of the step 3 failures are a side effect, since the new callers use the corrected command numbers and the old driver does not know them. The full output is in [docs/results/first-version.txt](docs/results/first-version.txt), and the build output of the first sources on each kernel in [docs/results/first-version-build.txt](docs/results/first-version-build.txt).

## Results

Passed checks per boot. Every kernel was built from the kernel.org tarball by `lab/kernel.sh`, and the run was `make matrix` on a fresh clone.

| Scenario | Kernel | 5.15.226 | 6.1.193 | 6.6.163 | 6.12.119 | 6.18.65 | 7.3.6 |
|---|---|---|---|---|---|---|---|
| `default` | plain | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 |
| `kaslr-on` | plain | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 | 3 of 3 |
| `kaslr-off` | plain | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 | 5 of 5 |
| `stale-file` | plain | 6 of 6 | 6 of 6 | 6 of 6 | 6 of 6 | 6 of 6 | 6 of 6 |
| `stale-timer` | plain | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 |
| `default` | debug | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 |
| `default` | kcsan | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 | 72 of 72 |
| `race` | kcsan | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 | 4 of 4 |
| All | | 238 of 238 | 238 of 238 | 238 of 238 | 238 of 238 | 238 of 238 | 238 of 238 |

The summaries are in [docs/results](docs/results), one file per release. The serial logs of the 6.18.65 run are in [docs/results/logs](docs/results/logs). Each log starts at the first line the tests print, and the boot messages before it are left out.

## What was tested and what was not

Every scenario in `lab/scenarios` ran on the six releases above, on kernels built from the kernel.org tarballs with gcc 15.2.0, in QEMU 10.2.1 with software emulation (TCG) and two virtual CPUs. The host was Ubuntu 26.04 under WSL2. The steps compile without warnings on all six, and sparse reports nothing for the modules on 6.18.65.

KVM, real hardware, a distribution kernel with its own headers, clang, a 32-bit kernel, module signing with Secure Boot, and releases older than 5.15 were not tested. `make modules` was only run with `KDIR` pointing at a kernel built by the lab. On arm64 `kernel_address` needs a `System.map`, and that path was read but never run. The tarballs were compared with kernel.org's SHA-256 list. The PGP signature on that list was not checked. The tools came from Ubuntu packages unpacked into a home directory, so the package list above was not installed with `apt` as written.

## Project layout

```text
01-hello to 06-race  one directory per step with its source, Makefile and test.sh
lab/kernel.sh        fetch, check and build one kernel release
lab/guest.sh         build the steps against it and pack the initramfs
lab/run.sh           boot QEMU per scenario and judge the serial log
lab/scenarios        the list of boots
lab/guest/           init and test helpers that run inside the guest
lab/*.config         kernel configuration fragments (lab, debug, kcsan, screen)
docs/results/        summaries and logs of the published runs
docs/img/            the pictures above; docs/SOURCES.md says where each one comes from
```

## Sources

The file names refer to the Linux 6.18.65 source tree.

1. `Documentation/admin-guide/tainted-kernels.rst`, the table of taint flags.
2. `Documentation/driver-api/ioctl.rst`, sections on command number definitions and on 32-bit compat mode.
3. `kernel/ksyms_common.c`, function `kallsyms_show_value()`.
4. `Documentation/admin-guide/sysctl/kernel.rst`, entries `kptr_restrict` and `perf_event_paranoid`.
5. `Documentation/dev-tools/kcsan.rst`.
6. `Documentation/kbuild/modules.rst`, building external modules.
7. `arch/x86/kernel/setup.c`, function `dump_kernel_offset()`, which prints the `Kernel Offset` line.
8. `fs/char_dev.c`, function `chrdev_open()`, and the `fops_get()` macro in `include/linux/fs.h`, where an open takes its reference on `.owner`.

## Author

Ahmet Göker, [CSINT Research](https://csintresearch.org)
