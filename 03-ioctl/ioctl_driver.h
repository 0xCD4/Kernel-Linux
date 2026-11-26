/* SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note */
/*
 * Step 3. The ioctl commands of /dev/ioctl_dev, shared by the driver and its callers.
 */
#ifndef IOCTL_DRIVER_H
#define IOCTL_DRIVER_H

#include <linux/ioctl.h>
#include <linux/types.h>

/*
 * The last argument of _IOW() and _IOR() is the type of the data, not a pointer to it. The
 * macro stores sizeof(type) inside the command number. Written with "int32_t *", the number
 * would carry the size of a pointer, which is 8 in a 64-bit program and 4 in a 32-bit one,
 * and the two programs would no longer agree on the number of the same command.
 */
#define WR_VALUE _IOW('a', 'a', __s32)
#define RD_VALUE _IOR('a', 'b', __s32)

#endif
