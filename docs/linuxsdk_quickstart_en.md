# Nuclei T0 Linux SDK Quick Start

This document is the short, hands-on entry point for the Nuclei T0 Linux SDK:
get to know the board, set up the host, build the boot images, program and boot
the board, and compile your first Linux application.

For a more complete overview of the architecture, configuration files and boot
log, see [`README.md`](../README.md). For hardware details (boot mode pins, DDR
mapping, pinmux, ...) see the
[Nuclei T0 Ecosystem Chip documentation](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html).

A Chinese version of this document is available in
[`linuxsdk_quickstart_zh.md`](linuxsdk_quickstart_zh.md).

## Contents

1. [Board Overview](#1-board-overview)
2. [Environment Setup](#2-environment-setup)
3. [Build the Images](#3-build-the-images)
4. [Program and Boot](#4-program-and-boot)
5. [Build and Run a Linux Application](#5-build-and-run-a-linux-application)

---

## 1. Board Overview

The T0 EVB consists of two boards: a **core board (SoM)** and a **base board**.
The core board is plugged onto the base board through board-to-board connectors.

![T0 EVB board](images/T0_EVB.png)

### 1.1 Core board

| Component | Description |
| --- | --- |
| T0 SoC | main processor |
| LPDDR4 | system memory |
| SD card slot | micro SD card, holds the boot images (see section 4.2) |
| eMMC | mounted on the back side of the core board |
| Type-C 5V power port | 5V power input (not needed when plugged onto the base board) |
| JTAG debug port | used to flash freeloader and for debugging; the JTAG debugger has a built-in serial port (see section 4.1; not needed when plugged onto the base board and powered from the base board 5V supply) |
| USB port | USB interface |
| boot mode pin | boot mode selection, set before power-on (see section 4.3) |
| Power management IC | on-board PMIC |

> When the core board is plugged onto the base board, no extra power supply or JTAG
> connection is needed: 5 V power, JTAG and the serial console are all provided by the
> base board Type-C port (see sections 1.2 and 2.4); if the base board power pin selects
> 12 V supply, the core board JTAG port can be used.

### 1.2 Base board

| Connector / component | Description |
| --- | --- |
| Ethernet port | RJ45 Ethernet port |
| LCD RGB interface | display output |
| USB Type-A | USB interface |
| Type-C | 5 V power input, also used for JTAG and the serial console (see section 2.4) |
| DC power jack | external power input |
| power pin | power selection: 12 V (DC power jack) or 5 V (Type-C); with 12 V supply the core board JTAG port can be used |
| Buttons / LEDs | reset button, status LEDs |
| Pin headers / sockets | extension and debug headers (GPIO, UART, ...) |

---

## 2. Environment Setup

### 2.1 Host requirements

| Item | Requirement |
| --- | --- |
| Host OS | Ubuntu 20.04 x86_64 (recommended) |
| Nuclei OpenOCD | prebuilt release, >= 2025.10, available in `PATH` |
| Others | `lz4`, `zip`, `mtools` (installed from the dependency list below) |

Install the build dependencies:

```bash
sudo xargs apt-get install -y < .github/apt.txt
sudo pip3 install -r .github/pipreq.txt
```

Install (or unpack) the Nuclei OpenOCD and add it to `PATH`:

```bash
export PATH=/path/to/openocd/bin:$PATH
openocd --version
```

### 2.2 RISC-V cross toolchain

No manual installation is needed. The buildroot configuration
(`conf/t0soc/buildroot_initramfs_rv64imafdc_config`) selects Nuclei's prebuilt
glibc toolchain:

```
BR2_TOOLCHAIN_EXTERNAL_URL=".../nuclei_riscv_glibc_prebuilt_linux64_2026.11.tar.bz2"
```

buildroot downloads and installs it into the SDK workspace on the first build:

```
work/t0soc/buildroot_initramfs/host/bin/riscv64-unknown-linux-gnu-gcc     (GCC 14.2.1)
work/t0soc/buildroot_initramfs/host/riscv64-buildroot-linux-gnu/sysroot   (sysroot)
```

The same toolchain is used to build freeloader, OpenSBI, U-Boot, Linux and your
own user space applications, so `make` and manual cross builds always agree.

### 2.3 Get the source

```bash
git clone -b main https://github.com/Nuclei-Software/nuclei-t0-linuxsdk
cd nuclei-t0-linuxsdk
git submodule update --recursive --init
# if the network is slow:
git submodule update --recursive --init --depth=1
```

### 2.4 Serial console

Connect the base board Type-C port to the host with a USB cable (it provides 5 V
power, JTAG and the serial console; the JTAG debugger has a built-in serial port, so
no extra USB-UART adapter is needed), and open a terminal at **115200 8N1, no flow
control**, e.g.:

```bash
minicom -D /dev/ttyUSB0 -b 115200
```

> If no serial device (e.g. `/dev/ttyUSB0`) shows up on the host, flip the Type-C
> plug over (rotate 180 degrees) and plug it in again.

---

## 3. Build the Images

### 3.1 Supported make options

| Variable | Default | Meaning |
| --- | --- | --- |
| `SOC` | `t0soc` | SoC; keep the default |
| `BOARD` | `nuclei_t0soc_evb` | board |
| `CORE` | `ux900fd` | RISC-V core (`rv64imafdc` / `lp64d`) |
| `CLUSTER_ID` | `1` | runtime domain: `1` = cluster1, `2` = cluster2 |
| `BOOT_MODE` | `sd` | `sd`: flash holds the loader, SD card holds kernel/rootfs; `flash`: everything in NOR flash (the `flash` mode is not supported yet) |

`make help` prints the current configuration and every supported target.

### 3.2 Build

```bash
make freeloader     # first stage loader -> work/t0soc/freeloader/freeloader.elf
make bootimages     # SD-card boot artifacts -> work/t0soc/boot/ and boot.zip
```

The very first build also downloads/installs the toolchain and builds buildroot,
OpenSBI, U-Boot and Linux, so it takes a while.

Build for cluster2:

```bash
make freeloader CLUSTER_ID=2
```

`CLUSTER_ID=2` makes `FLASH_BASE` in `conf/t0soc/freeloader.mk` become
`0xfb8080000` (the cluster2 start address); `CLUSTER_ID=1` restores
`0xfb8180000`. Only the freeloader changes; the kernel does not.

### 3.3 Build outputs

| File | Purpose |
| --- | --- |
| `work/t0soc/freeloader/freeloader.elf` | first stage loader, programmed into the onboard NOR flash via JTAG |
| `work/t0soc/boot/boot.scr` | U-Boot script, generated from `conf/t0soc/uboot.cmd` |
| `work/t0soc/boot/uImage.lz4` | LZ4 compressed Linux kernel |
| `work/t0soc/boot/uInitrd.lz4` | LZ4 compressed initramfs (busybox rootfs) |
| `work/t0soc/boot/kernel.dtb` | device tree for Linux |
| `work/t0soc/boot.zip` | zip package of the four SD-card files above |

### 3.4 Configuration changes

```bash
make linux-menuconfig                 # kernel, saved back to conf/t0soc/
make buildroot_initramfs-menuconfig   # rootfs packages, saved back to conf/t0soc/
make buildroot_busybox-menuconfig     # busybox
make uboot-menuconfig                 # U-Boot
```

What to rebuild afterwards:

| Changed | Rebuild | Then |
| --- | --- | --- |
| kernel / rootfs config | `make bootimages` | replace the files on the SD card |
| U-Boot config (`uboot-menuconfig`) | `make freeloader` | re-flash the freeloader |
| device tree (`conf/t0soc/*.dts`, `*.dtsi`) | `make bootimages` (+ `make freeloader` if U-Boot needs it too) | replace `kernel.dtb` on SD; re-flash the freeloader only if it changed |

---

## 4. Program and Boot

### 4.1 Flash the N300 image and the freeloader (JTAG)

After power-on the boot starts from the N300 BootROM: the BootROM loads the N300 image from
the storage medium selected by the boot mode; the N300 image sets up the clocks, initialises
DDR, configures the cluster1/cluster2 boot addresses and releases both clusters. Therefore the
N300 image has to be programmed via JTAG first, followed by the freeloader that runs on the
cluster side.

#### 4.1.1 N300 image

The N300 image that boots from flash xip2 on the T0 SoC can be taken from `docs/t0_core0_boot.elf`
(a reference image built with the bare-metal SDK). It is programmed via JTAG using the OpenOCD
config `conf/t0soc/openocd_t0_core0.cfg` (targets N300 / core0):

```bash
cp conf/t0soc/openocd_t0_core0.cfg conf/t0soc/openocd.cfg
```

Then program `docs/t0_core0_boot.elf` with gdb + OpenOCD (same flow as
`make upload_freeloader`: `monitor reset halt`, `load`, `monitor resume`).

#### 4.1.2 freeloader (cluster1 / cluster2)

The freeloader must be written into the onboard NOR flash once (and every time
`freeloader.elf` changes). The flash bank is declared in the OpenOCD config:

```
flash bank $_FLASHNAME0 nuspi 0xfb8000000 ...
```

`openocd_t0_cluster1.cfg` and `openocd_t0_cluster2.cfg` target cluster1 and cluster2
respectively. The Makefile targets use `conf/t0soc/openocd.cfg`, so copy the one matching
your cluster first:

```bash
cp conf/t0soc/openocd_t0_cluster1.cfg conf/t0soc/openocd.cfg   # cluster2: use openocd_t0_cluster2.cfg
make upload_freeloader
```

`upload_freeloader` runs gdb + OpenOCD (`monitor reset halt`, `load`,
`monitor resume`). Other useful targets:

```bash
make run_openocd        # start OpenOCD (gdb server) only
```

#### 4.1.3 If flashing fails, erase first

If programming fails (or the verify step fails), erase the affected sectors first and
then program again. In gdb, `monitor flash` (without arguments) prints the help of all
flash sub-commands; the most useful ones are:

- `monitor flash info <bank_id>`: show the bank and sector layout
- `monitor flash erase_sector <bank_id> <first_sector> [last_sector]`: erase by sector
- `monitor flash erase_address ['pad'] ['unlock'] <address> <length>`: erase by address range
- `monitor flash erase_check <bank_id>`: check whether the erase has completed

Example:

```
(gdb) monitor flash info 0
#0 : nuspi at 0xb8000000, size 0x01000000, buswidth 0, chipwidth 0
        #  0: 0x00000000 (0x10000 64kB) not protected
        #  1: 0x00010000 (0x10000 64kB) not protected
        ...
(gdb) monitor flash erase_sector 0  25        # erase sectors 24 and 25
```

`monitor flash info <bank_id>` lists every sector (64KB each) with its offset, so the
sector number for an address can be derived from it; erase with
`monitor flash erase_sector <bank_id> <first_sector> [last_sector]`.

For example the cluster1 start address `0xfb8180000` is at offset `0x180000` in the
flash, i.e. sectors 24 and 25 (`0x180000 / 0x10000 = 24`), so erase those two sectors:

```
(gdb) monitor flash erase_sector 0 24 25
```

### 4.2 Prepare the SD card

- Single partition, `FAT32`.
- Copy the *contents* of `work/t0soc/boot/` (or unzip `work/t0soc/boot.zip`) to
  the root of the SD card:

```
boot.scr  uImage.lz4  uInitrd.lz4  kernel.dtb
```

`kernel.dtb` is optional: if it is missing, the DTB from the freeloader image is
used (the DTB inside the freeloader image is used by OpenSBI and U-Boot).

### 4.3 Power on

1. Insert the SD card and connect the UART.
2. Set the boot mode DIP switch: Linux is booted from flash2 by default; put pin4 and pin5
   to the side closer to the SD card slot, and pin1, pin2 and pin3 to the side away from the SD card slot.
3. Power on the board (the boot-mode pins select NOR flash boot).

See the
[BootROM documentation](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/bootrom/nb.html)
for the power-on boot flow and boot mode selection.

### 4.4 Boot flow

The following uses booting Linux from flash xip2 as an example (i.e. the boot mode DIP
switch selects flash2 as described in section 4.3):

```
N300 BootROM
  └─ loads the N300 image from NOR flash according to the boot mode (flash xip2)
     └─ N300 image: sets up clocks, initialises DDR, configures cluster1/cluster2 boot
        addresses and releases both clusters
        ├─ cluster1 starts at 0xfb8180000   (CLUSTER_ID=1)
        └─ cluster2 starts at 0xfb8080000   (CLUSTER_ID=2)
           └─ each cluster starts executing the freeloader from its own start address
              (in NOR flash)
                 ├─ enables I/D cache
                 ├─ copies from NOR flash into DDR (DDR_BASE = 0x0):
                 │    OpenSBI  -> 0x0000_0000
                 │    U-Boot   -> 0x0020_0000
                 │    DTB      -> 0x0800_0000
                 └─ jumps to OpenSBI
                    └─ OpenSBI v1.3 (fw_jump) -> jumps to U-Boot @ 0x0020_0000, a1 = DTB
                       └─ U-Boot 2024.01 runs boot.scr from the SD card:
                            fatload ./uImage.lz4    -> 0x03000000
                            fatload ./uInitrd.lz4   -> 0x08300000
                            fatload ./kernel.dtb    -> 0x08000000  (if present)
                            bootm 0x03000000 0x08300000 0x08000000
                          └─ Linux 6.6 Image loaded and entered at 0x00400000
                             cmdline: earlycon=sbi console=ttyNUC0 clk_ignore_unused
                             rootfs : initramfs (busybox + buildroot sysroot)
```

What you should see on the serial console:

```
OpenSBI v1.3
...
U-Boot 2024.01-... (Nuclei T0)
...
Hit any key to stop autoboot:  0
...
Starting kernel ...

[    0.000000] Linux version 6.6.143+ ...
...
Starting syslogd: OK
Starting klogd: OK
Configure eth0!
udhcpc: started, v1.37.0
...
Welcome to Nuclei System Technology
nucleisys login:
```

Log in with:

- user: `root`
- password: `nuclei`

Note: the root filesystem is an initramfs (RAM). Files you create on the board
are lost on reboot; see section 5 for how to get your own binaries on the board.

---

## 5. Build and Run a Linux Application

### 5.1 Cross compile

```bash
export PATH=$PWD/work/t0soc/buildroot_initramfs/host/bin:$PATH
riscv64-unknown-linux-gnu-gcc -O2 -o hello hello.c
```

Useful details:

- glibc toolchain (`riscv64-unknown-linux-gnu-gcc`, GCC 14.2.1); add `-static`
  if you do not want to rely on the shared libraries in the rootfs.
- sysroot (for `-I` / `-L` of extra libraries):
  `work/t0soc/buildroot_initramfs/host/riscv64-buildroot-linux-gnu/sysroot`.
- There is no `/lib/modules` on the board: all current drivers are built into
  the kernel. `strace` is available in the rootfs.

### 5.2 Get the binary onto the board

**Option 1 — SD card (fastest for iteration)**

Copy `hello` to the root of the SD card together with the boot files. On the
board:

```bash
mount /dev/mmcblk0p1 /mnt
/mnt/hello
```

The SD card is not automounted: `etc/fstab` only mounts `/proc`, `/dev/pts`,
`/sys`, `/tmp`, `/run` and `/dev/shm`.

**Option 2 — bake it into the initramfs**

1. Put the binary under `conf/t0soc/` (e.g. `conf/t0soc/hello`).
2. Add one line to `conf/t0soc/copyfiles.txt` (format: `<src> <dst dir>`):

   ```
   hello usr/bin
   ```

3. Rebuild and copy the new initramfs to the SD card:

   ```bash
   make bootimages
   cp work/t0soc/boot/uInitrd.lz4 /media/sdcard/
   ```

4. Reboot the board; `hello` is now in `/usr/bin`.

### 5.3 Check the environment on the board

```bash
uname -a                 # Linux nucleisys 6.6.143+ ... riscv64 GNU/Linux
cat /proc/cpuinfo        # 2 harts (rv64imafdc ... svpbmt)
ip addr show eth0        # eth0 gets DHCP via /etc/init.d/S03net (udhcpc)
```
