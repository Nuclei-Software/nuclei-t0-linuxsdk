# Nuclei T0 Linux SDK

[![Build Linux SDK](https://github.com/Nuclei-Software/nuclei-t0-linuxsdk/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/Nuclei-Software/nuclei-t0-linuxsdk/actions/workflows/build.yml)

This document provides a practical overview of the Nuclei T0 Linux SDK. It covers the T0 SoC architecture, source download and build flow, the SDK directory layout and configuration points, generated output artifacts, and a quick Linux runtime example.

For the full step-by-step usage guides, also maintained on [doc.nucleisys.com](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/quickstart/index.html), see:

- [Nuclei T0 Linux SDK Quick Start 快速上手](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/quickstart/index.html) / [Development Manual 开发手册](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/manual/index.html)
- [Nuclei T0 Linux SDK Quick Start (English)](https://doc.nucleisys.com/ecochip_t0/en/html/linuxsdk/quickstart/index.html) / [Development Manual (English)](https://doc.nucleisys.com/ecochip_t0/en/html/linuxsdk/manual/index.html)

> For detailed hardware-specific information such as boot mode, pin configuration, DDR mapping, cluster memory layout, and exact startup behavior, please refer to the [Nuclei T0 Ecosystem Chip](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html) documentation.

## Contents

1. [T0 SoC Overview](#1-t0-soc-overview)
2. [Linux SDK Source Download and Build](#2-linux-sdk-source-download-and-build)
3. [Linux SDK Source Tree and Configuration](#3-linux-sdk-source-tree-and-configuration)
4. [Linux Runtime Demo](#4-linux-runtime-demo)
5. [FAQ](#5-faq)
6. [Reference](#6-reference)

---

## 1. T0 SoC Overview

The T0 SoC is a high-performance microprocessor unit (MPU) designed for embedded security computing, industrial control, and edge intelligence applications. It can be used both as a customer-specific SoC and as an ecosystem validation platform for Nuclei IP products in real system scenarios.

This is the T0 SoC architecture diagram.

![T0 SoC overview](docs/images/t0_soc_overview.png)

### 1.1 Core Architecture

The T0 SoC integrates one N300 core, one `cluster1` based on `ux900fd` SMP2, and one `cluster2` based on `ux900fdv` SMP2. The two clusters have similar overall behavior but differ in ISA and feature support: `cluster1` does not support the `V` extension, while `cluster2` supports both the `V` extension and the Nuclei NICE extension.

- `N300`: system control and startup core
- `cluster1`: based on `ux900fd` SMP2, treated as one runtime domain
- `cluster2`: based on `ux900fdv` SMP2, similar to `cluster1` but with different ISA / feature support

`cluster1` and `cluster2` are independent runtime domains. They cannot run as a single shared system because the two clusters do not support hardware cache coherence. The two clusters can still communicate through the `IDU` interconnect. Depending on the use case, the two clusters may run two independent Linux systems, two RTOS instances, or a mix of Linux and RTOS workloads. If both clusters are active at the same time, the DDR memory regions and peripheral resources must be planned carefully to avoid overlap and conflicts, ensuring that each cluster runs in its own execution domain.

### 1.2 Boot Flow

The T0 SoC supports multiple boot modes. In the common flash boot configuration, the boot-mode pins select flash as the boot source. After power-on, the N300 core starts from BootROM, initializes the clock tree, DDR memory, and basic peripherals, then jumps to the flash entry at `0xfb8000000` to continue execution and releases `cluster1` and `cluster2` for boot.

The current startup configuration uses:

- `cluster1` start address: `0xfb8180000`
- `cluster2` start address: `0xfb8080000`

These addresses are configurable in the N300 startup image and are not fixed hardware constants.

For the flash boot mode, the boot flow can be summarized as:

`BootROM -> flash entry at 0xfb8000000 -> DDR initialization and cluster boot-address configuration -> cluster release -> Linux boots from the selected start address`

---

## 2. Linux SDK Source Download and Build

### 2.1 Recommended Host Environment

- Host OS: Ubuntu 20.04/22.04 x86_64
- Build dependencies: see `.github/apt.txt` and `.github/pipreq.txt`
- OpenOCD: Nuclei prebuilt version (recommended >= 2025.10)
- `mtools`: version >= 4.0.24

### 2.2 Install Dependencies

Run the following commands on the host machine:

```bash
sudo xargs apt-get install -y < .github/apt.txt
sudo pip3 install -r .github/pipreq.txt
```

### 2.3 Install Nuclei Toolchain / OpenOCD

Download the prebuilt OpenOCD tool from the [Nuclei Development Tools page](https://www.nucleisys.com/download.php) and add it to `PATH`:

```bash
export PATH=/path/to/openocd/bin:$PATH
which openocd
```

> A recent Nuclei OpenOCD release is required. If needed, install the Nuclei Studio package, which already includes the toolchain and OpenOCD binaries.

### 2.4 Download the Source Code

Clone the SDK repository:

```bash
git clone -b main https://github.com/Nuclei-Software/nuclei-t0-linuxsdk
cd nuclei-t0-linuxsdk
git submodule update --recursive --init
```

If a network issue occurs, retry with shallow clone support:

```bash
git submodule update --recursive --init --depth=1
```

After checkout, verify the status:

```bash
git status
```

A clean working tree on the `main` branch should be reported.

### 2.5 Build Commands

Show available build targets:

```bash
make help
```

Build the first-stage bootloader:

```bash
make freeloader
```

If the Linux SDK is required to run on `cluster2`, recompile the freeloader with the cluster selection parameter:

```bash
make freeloader CLUSTER_ID=2
```

Generate SD-card boot artifacts:

```bash
make bootimages
```

`make bootimages` builds with the default configuration files under `conf/t0soc/`. If you need to change that configuration, use the corresponding `menuconfig` targets:

```bash
make buildroot_initramfs-menuconfig   # Buildroot packages
make linux-menuconfig                 # Linux kernel
make uboot-menuconfig                 # U-Boot
```

After you exit `menuconfig`, the updated configuration is written back to the corresponding config file under `conf/t0soc/`, so the change is kept for subsequent builds.

What to rebuild afterwards depends on what was changed:

- After `make uboot-menuconfig`, rebuild the freeloader with `make freeloader` and re-flash it to the board.
- After `make linux-menuconfig` or `make buildroot_initramfs-menuconfig`, rebuild the boot artifacts with `make bootimages`.

### 2.6 Build Output Overview

The SDK generates output files under the `work/` directory. For a T0 build, the important artifacts include:

- `work/t0soc/freeloader/freeloader.elf`
- `work/t0soc/boot/boot.scr`
- `work/t0soc/boot/uImage.lz4`
- `work/t0soc/boot/uInitrd.lz4`
- `work/t0soc/boot/kernel.dtb`
- `work/t0soc/boot.zip`

The files under `work/t0soc/boot/` are typically copied to the root of the SD card. In contrast, `work/t0soc/freeloader/freeloader.elf` is a first-stage bootloader image that must be programmed into the onboard NOR flash via JTAG.

The SD card should be formatted to `FAT32` with a single partition.

---

## 3. Linux SDK Source Tree and Configuration

### 3.1 Source Tree Overview

The Linux SDK is organized as a top-level build environment that wraps the Linux kernel, bootloader stack, buildroot, and SoC-specific configuration files. The overall directory layout is:

```text
.
├── .github
├── buildroot
├── conf
├── freeloader
├── LICENSE
├── linux
├── Makefile
├── Makefile.core
├── opensbi
├── README.md
├── u-boot
└── work
```

The most important directories are:

- `.github/`: CI assets and build helpers, including the host dependency lists (`apt.txt`, `pipreq.txt`), the CI build scripts (`build_sdk.sh`, `build_multiple_freeloader.sh`, `utils.sh`), the developer Docker image (`linuxsdk.Dockerfile`), and the GitHub Actions workflows under `.github/workflows/`
- `buildroot/`: root filesystem build environment and generated rootfs content
- `conf/`: SoC-specific configuration files for the SDK, including board and platform settings
- `freeloader/`: first-stage bootloader sources and build-related files
- `linux/`: Linux kernel source tree
- `opensbi/`: OpenSBI firmware sources
- `u-boot/`: U-Boot source tree
- `work/`: generated build outputs such as freeloader images, DTBs, and boot artifacts

The `conf/t0soc/` directory is the main entry point for platform configuration and startup customization. Its contents are described in section 3.2.

### 3.2 Configuration Files and Modifications

All platform-level configuration lives under `conf/t0soc/`. The main entries are:

- `Makefile`: top-level build entry that selects the SoC, boot mode, and core defaults
- `conf/t0soc/freeloader.mk`: freeloader and startup parameters, including flash base, cluster start addresses, CPU setup, cache, and SMP settings
- `conf/t0soc/build.mk`: parameters used by the Linux SDK build system
- `conf/t0soc/*.dts`: device tree sources for the board and platform
- `conf/t0soc/*config`: U-Boot, Linux kernel, and Buildroot `defconfig` files
- `conf/t0soc/*.cfg`: OpenOCD configuration files used for JTAG programming and debugging
- `conf/t0soc/uboot.cmd`: U-Boot boot script source, used to generate `boot.scr`
- `conf/t0soc/opensbi/*.c`: OpenSBI platform initialization files. `customsoc.c` is copied into `opensbi/platform/generic/nuclei` during the build, which keeps platform-related handling convenient.

#### 3.2.1 `Makefile`

The default build settings are:

- `SOC ?= t0soc`
- `BOOT_MODE ?= sd`
- `CORE ?= ux900fd`

`CLUSTER_ID` is the main user-facing option in the current SDK. Other build options are intentionally kept at their default values and should only be changed for a deeper platform port.

In the current SDK, `CLUSTER_ID=2` sets `FLASH_BASE` to `0xfb8080000` in `conf/t0soc/freeloader.mk` when the freeloader is built, which matches the configured startup address of `cluster2`; `CLUSTER_ID=1` sets it back to `0xfb8180000`. The file is only rewritten when the value really changes and it is a prerequisite of `freeloader.elf`, so the freeloader is relinked automatically. Only the freeloader needs to be rebuilt for this change.

#### 3.2.2 `conf/t0soc/freeloader.mk`

This file holds the freeloader and startup parameters: DDR base, flash base (cluster start addresses), CPU configuration, cache setup, and SMP-related settings.

> Any change to `conf/t0soc/freeloader.mk` requires rebuilding the freeloader image and re-flashing it to the board; otherwise the new configuration does not take effect.

#### 3.2.3 `conf/t0soc/*.dts`

Device tree sources describe the platform and the board, and are used to generate the DTB bundled in the freeloader image.

To try the RISC-V vector feature on `cluster2`, change the ISA string in the DTS from `rv64imafdc` to `rv64imafdcv`, then rebuild the freeloader with the `V` extension enabled:

```bash
make freeloader CLUSTER_ID=2 ARCH_EXT=v
```

`ARCH_EXT=v` is needed because `freeloader/freeloader.S` enables the vector unit only when the `__riscv_vector` macro is defined, which requires `-march` to contain `v`. This is a hardware/ISA-related change, so apply it carefully.

### 3.3 Generated Boot Artifacts and Their Roles

`freeloader.elf` is the first-stage bootloader image used to boot Linux on a cluster. It contains the freeloader code together with the OpenSBI, U-Boot, and DTB binaries. At boot time it enables the I/D cache, loads those images from NOR flash into DDR, and jumps to the OpenSBI entry point.

The artifacts under `work/t0soc/boot/` have the following roles:

- `boot.scr`: required; U-Boot boot script generated from `conf/t0soc/uboot.cmd`
- `uImage.lz4`: required; LZ4-compressed Linux kernel image
- `uInitrd.lz4`: required; LZ4-compressed root filesystem image
- `kernel.dtb`: optional; only needed when a custom DTB is required for the Linux kernel. By default the DTB embedded in the freeloader image is used.
- `boot.zip`: packaged copy of the SD-card boot artifacts above

### 3.4 Current Driver Status

The current Linux driver status is as follows.

Supported drivers include:

- `CLK`
- `PINCTRL`
- `LGPIO`
- `SPI`
- `UART`
- `I2C`
- `SDIO`
- `DMA`
- `MAILBOX`
- `XEC`
- `IDU`
- `CAN`
- `PWM`

Other drivers are still under active development.

---

## 4. Linux Runtime Demo

### 4.1 Boot Method

After the freeloader is programmed and the SD card image is ready, power on the board. U-Boot loads the kernel and initramfs from the SD card and starts Linux automatically.

### 4.2 Serial Console Settings

- UART: `ttyNUC0`
- Baudrate: `115200`
- Data bits: `8`
- Parity: `None`
- Stop bits: `1`
- Flow control: `Disabled`

### 4.3 Typical Boot Log

A typical boot log is shown below:

> This may be out of date.

```text
/*****training status:*****/
db0_mstr_obs: byp_mode=0, half_clk_mode=0, dly_enc_avg=0x98
db1_mstr_obs: byp_mode=0, half_clk_mode=0, dly_enc_avg=0x9c
cbt_status:0 (r0_grp0_cslvl_err=0, r0_grp0_calvl_err=0)
cbt_status:0 (r1_grp0_cslvl_err=0, r1_grp0_calvl_err=0)
db0_lvl_status=0 (r0_wrlvl_err=0, r0_gtlvl_err=0, r0_rdlvl_err=0, r0_wdqlvl_err=0)
db0_lvl_status=0 (r1_wrlvl_err=0, r1_gtlvl_err=0, r1_rdlvl_err=0, r1_wdqlvl_err=0)
db1_lvl_status=0 (r0_wrlvl_err=0, r0_gtlvl_err=0, r0_rdlvl_err=0, r0_wdqlvl_err=0)
db1_lvl_status=0 (r1_wrlvl_err=0, r1_gtlvl_err=0, r1_rdlvl_err=0, r1_wdqlvl_err=0)
idt_lvl_status:0 (r0_wrlvl_err=0, r0_gtlvl_err=0, r0_rdlvl_err=0, r0_wdqlvl_err=0, r0_calvl_err=0)
idt_lvl_status:0 (r1_wrlvl_err=0, r1_gtlvl_err=0, r1_rdlvl_err=0, r1_wdqlvl_err=0, r1_calvl_err=0)
================================
DDR PHY training is succeeded!!!
PLL freq:1400MHZ, active rank:3
================================
phy_init_vref=0x4040, wr_ensclie=0xc, rd_enslice=0x4, rd_tsel_en=1, pvt_code=0x504
trained db0_vref=0x2f2f, trained db1_vref=0x3030
ca_odt=0x0, r0_ca_vref(phy reg)=0x71, r0_MR12=0x71, r1_ca_vref(phy reg)=0x71, r1_MR12=0x71
dq_odt=0x3, r0_dq_vref(phy reg)=0x2c, r0_MR14=0x2c, r1_dq_vref(phy reg)=0x29, r1_MR14=0x29
dis_auto_ctrlupd=0, phymstr_en=1, srf_en=1, powerdown_en=1, sr_powerdown_en=1
config done ok usb top

OpenSBI v1.3
Build time: 2026-11-02 17:59:06 +0800
Build compiler: gcc version 14.2.1 20240816 (g47ade337c)
   ____                    _____ ____ _____
  / __ \                  / ____|  _ \_   _|
 | |  | |_ __   ___ _ __ | (___ | |_) || |
 | |  | | '_ \ / _ \ '_ \ \___ \|  _ < | |
 | |__| | |_) |  __/ | | |____) | |_) || |_
  \____/| .__/ \___|_| |_|_____/|___/_____|
        | |
        |_|

Platform Name             : nuclei,t0soc
Platform Features         : medeleg
Platform HART Count       : 2
Platform IPI Device       : aclint-mswi
Platform Timer Device     : aclint-mtimer @ 1000000Hz
Platform Console Device   : nuclei_uart
Platform HSM Device       : ---
Platform PMU Device       : ---
Platform Reboot Device    : nuclei_reset
Platform Shutdown Device  : nuclei_reset
Platform Suspend Device   : ---
Platform CPPC Device      : ---
Firmware Base             : 0x0
Firmware Size             : 332 KB
Firmware RW Offset        : 0x40000
Firmware RW Size          : 76 KB
Firmware Heap Offset      : 0x4a000
Firmware Heap Size        : 36 KB (total), 2 KB (reserved), 9 KB (used), 24 KB (free)
Firmware Scratch Size     : 4096 B (total), 760 B (used), 3336 B (free)
Runtime SBI Version       : 1.0

Domain0 Name              : root
Domain0 Boot HART         : 1
Domain0 HARTs             : 0*,1*
Domain0 Region00          : 0x0000000f90030000-0x0000000f9003ffff M: (I,R,W) S/U: ()
Domain0 Region01          : 0x0000000000040000-0x000000000005ffff M: (R,W) S/U: ()
Domain0 Region02          : 0x0000000000000000-0x000000000003ffff M: (R,X) S/U: ()
Domain0 Region03          : 0x0000000000000000-0xffffffffffffffff M: (R,W,X) S/U: (R,W,X)
Domain0 Next Address      : 0x0000000000200000
Domain0 Next Arg1         : 0x0000000008000000
Domain0 Next Mode         : S-mode
Domain0 SysReset          : yes
Domain0 SysSuspend        : yes

Boot HART ID              : 1
Boot HART Domain          : root
Boot HART Priv Version    : v1.12
Boot HART Base ISA        : rv64imafdcbpk
Boot HART ISA Extensions  : sscofpmf,time,sstc
Boot HART PMP Count       : 8
Boot HART PMP Granularity : 4096
Boot HART PMP Address Bits: 34
Boot HART MHPM Count      : 4
Boot HART MIDELEG         : 0x0000000000002222
Boot HART MEDELEG         : 0x000000000000b109


U-Boot 2024.01-g5b84ffddaaa (Nov 02 2026 - 17:59:05 +0800)

CPU:   rv64imafdc_zicbom_svpbmt_sstc_sscofpmf
Model: nuclei,t0soc
DRAM:  2 GiB
Board: Initialized
Core:  26 devices, 12 uclasses, devicetree: board
MMC:   nuclei_mmc: 0
Loading Environment from nowhere... OK
In:    serial@f9c250000
Out:   serial@f9c250000
Err:   serial@f9c250000
Hit any key to stop autoboot:  0
clk_div:1f4-bebc200-61a80
clk_div:1f4-bebc200-61a80
clk_div:4-bebc200-2faf080
switch to partitions #0, OK
mmc0 is current device
Scanning mmc 0:1...
Found U-Boot script /boot.scr
719 bytes read in 18 ms (38.1 KiB/s)
## Executing script at 00200000
Boot images located in .
Loading kernel: ./uImage.lz4
4396688 bytes read in 637 ms (6.6 MiB/s)
Loading ramdisk: ./uInitrd.lz4
9574091 bytes read in 1362 ms (6.7 MiB/s)
Loading dtb: ./kernel.dtb
12158 bytes read in 18 ms (659.2 KiB/s)
Starts booting from SD
## Booting kernel from Legacy Image at 03000000 ...
   Image Name:   Linux
   Image Type:   RISC-V Linux Kernel Image (lz4 compressed)
   Data Size:    4396624 Bytes = 4.2 MiB
   Load Address: 00400000
   Entry Point:  00400000
   Verifying Checksum ... OK
## Loading init Ramdisk from Legacy Image at 08300000 ...
   Image Name:   Initrd
   Image Type:   RISC-V Linux RAMDisk Image (lz4 compressed)
   Data Size:    9574027 Bytes = 9.1 MiB
   Load Address: 00000000
   Entry Point:  00000000
   Verifying Checksum ... OK
## Flattened Device Tree blob at 08000000
   Booting using the fdt blob at 0x8000000
Working FDT set to 8000000
   Uncompressing Kernel Image
   Using Device Tree in place at 0000000008000000, end 0000000008005f7d
Working FDT set to 8000000

Starting kernel ...

[    0.000000] Linux version 6.6.143+ (guibing@whml1.corp.nucleisys.com) (riscv64-unknown-linux-gnu-gcc (g47ade337c) 14.2.1 20240816, GNU ld (GNU Binutils) 2.44) #1 SMP Mon Nov  2 18:03:50 CST 2026
[    0.000000] Machine model: nuclei,t0soc
[    0.000000] SBI specification v1.0 detected
[    0.000000] SBI implementation ID=0x1 Version=0x10003
[    0.000000] SBI TIME extension detected
[    0.000000] SBI IPI extension detected
[    0.000000] SBI RFENCE extension detected
[    0.000000] SBI SRST extension detected
[    0.000000] earlycon: sbi0 at I/O port 0x0 (options '')
[    0.000000] printk: bootconsole [sbi0] enabled
[    0.000000] efi: UEFI not found.
[    0.000000] OF: reserved mem: 0x0000000000000000..0x000000000003ffff (256 KiB) nomap non-reusable mmode_resv1@0
[    0.000000] OF: reserved mem: 0x0000000000040000..0x000000000005ffff (128 KiB) nomap non-reusable mmode_resv0@40000
[    0.000000] OF: reserved mem: 0x000000007e000000..0x000000007e037fff (224 KiB) nomap non-reusable region@7E000000
[    0.000000] OF: reserved mem: 0x000000007e038000..0x000000007e06ffff (224 KiB) nomap non-reusable region@7E038000
[    0.000000] OF: reserved mem: 0x000000007e070000..0x000000007e077fff (32 KiB) nomap non-reusable region@7E070000
[    0.000000] OF: reserved mem: 0x000000007e078000..0x000000007e07ffff (32 KiB) nomap non-reusable region@7E078000
[    0.000000] OF: reserved mem: 0x000000007e080000..0x000000007e0fffff (512 KiB) nomap non-reusable region@7E080000
[    0.000000] OF: reserved mem: 0x000000007e100000..0x000000007e10ffff (64 KiB) nomap non-reusable rpmsg@7E100000
[    0.000000] Reserved memory: created DMA memory pool at 0x000000007e110000, size 0 MiB
[    0.000000] OF: reserved mem: initialized node rpmsg_dma@7E110000, compatible id shared-dma-pool
[    0.000000] OF: reserved mem: 0x000000007e110000..0x000000007e1fffff (960 KiB) nomap non-reusable rpmsg_dma@7E110000
[    0.000000] Zone ranges:
[    0.000000]   DMA32    [mem 0x0000000000000000-0x000000007fffffff]
[    0.000000]   Normal   empty
[    0.000000] Movable zone start for each node
[    0.000000] Early memory node ranges
[    0.000000]   node   0: [mem 0x0000000000000000-0x000000000005ffff]
[    0.000000]   node   0: [mem 0x0000000000060000-0x000000007dffffff]
[    0.000000]   node   0: [mem 0x000000007e000000-0x000000007e1fffff]
[    0.000000]   node   0: [mem 0x000000007e200000-0x000000007fffffff]
[    0.000000] Initmem setup node 0 [mem 0x0000000000000000-0x000000007fffffff]
[    0.000000] SBI HSM extension detected
[    0.000000] Falling back to deprecated "riscv,isa"
[    0.000000] riscv: base ISA extensions acdfim
[    0.000000] riscv: ELF capabilities acdfim
[    0.000000] percpu: Embedded 16 pages/cpu s25064 r8192 d32280 u65536
[    0.000000] Kernel command line: earlycon=sbi console=ttyNUC0 clk_ignore_unused
[    0.000000] Dentry cache hash table entries: 262144 (order: 9, 2097152 bytes, linear)
[    0.000000] Inode-cache hash table entries: 131072 (order: 8, 1048576 bytes, linear)
[    0.000000] Built 1 zonelists, mobility grouping on.  Total pages: 517120
[    0.000000] mem auto-init: stack:all(zero), heap alloc:off, heap free:off
[    0.000000] Memory: 2037008K/2097152K available (5090K kernel code, 4749K rwdata, 2048K rodata, 2133K init, 311K bss, 60144K reserved, 0K cma-reserved)
[    0.000000] SLUB: HWalign=64, Order=0-3, MinObjects=0, CPUs=2, Nodes=1
[    0.000000] rcu: Hierarchical RCU implementation.
[    0.000000] rcu:     RCU restricting CPUs from NR_CPUS=64 to nr_cpu_ids=2.
[    0.000000] rcu: RCU calculated value of scheduler-enlistment delay is 10 jiffies.
[    0.000000] rcu: Adjusting geometry for rcu_fanout_leaf=16, nr_cpu_ids=2
[    0.000000] NR_IRQS: 64, nr_irqs: 64, preallocated irqs: 0
[    0.000000] riscv-intc: 64 local interrupts mapped
[    0.000000] plic: interrupt-controller@f94000000: mapped 127 interrupts with 2 handlers for 4 contexts.
[    0.000000] riscv: providing IPIs using SBI IPI extension
[    0.000000] rcu: srcu_init: Setting srcu_struct sizes based on contention.
[    0.000000] clocksource: riscv_clocksource: mask: 0xffffffffffffffff max_cycles: 0x1d854df40, max_idle_ns: 3526361616960 ns
[    0.000002] sched_clock: 64 bits at 1000kHz, resolution 1000ns, wraps every 2199023255500ns
[    0.008021] riscv-timer: Timer interrupt in S-mode is available via sstc extension
[    0.015731] Calibrating delay loop (skipped), value calculated using timer frequency.. 2.00 BogoMIPS (lpj=10000)
[    0.025014] pid_max: default: 32768 minimum: 301
[    0.030207] Mount-cache hash table entries: 4096 (order: 3, 32768 bytes, linear)
[    0.036610] Mountpoint-cache hash table entries: 4096 (order: 3, 32768 bytes, linear)
[    0.054876] riscv: ELF compat mode supported
[    0.054969] ASID allocator using 16 bits (65536 entries)
[    0.063672] rcu: Hierarchical SRCU implementation.
[    0.067455] rcu:     Max phase no-delay instances is 1000.
[    0.073934] EFI services will not be available.
[    0.078244] smp: Bringing up secondary CPUs ...
[    0.137759] cpu1: Ratio of byte access time to unaligned word access is 0.16, unaligned accesses are slow
[    0.146130] smp: Brought up 1 node, 2 CPUs
[    0.154560] devtmpfs: initialized
[    0.169795] clocksource: jiffies: mask: 0xffffffff max_cycles: 0xffffffff, max_idle_ns: 19112604462750000 ns
[    0.177779] futex hash table entries: 512 (order: 3, 32768 bytes, linear)
[    0.185040] pinctrl core: initialized pinctrl subsystem
[    0.193150] NET: Registered PF_NETLINK/PF_ROUTE protocol family
[    0.199454] DMA: preallocated 256 KiB GFP_KERNEL pool for atomic allocations
[    0.205170] DMA: preallocated 256 KiB GFP_KERNEL|GFP_DMA32 pool for atomic allocations
[    0.272730] cpu0: Ratio of byte access time to unaligned word access is 0.16, unaligned accesses are slow
[    0.281834] nuclei rpmsg driver is registered.
[    0.299961] nuclei-ccu f9c880000.clock-controller: Nuclei CCU registered, 164 clock slots
[    0.310653] nuclei-t0-pinctrl f9ca00000.iomuxc: initialized NUCLEI pinctrl driver
[    0.341200] pps_core: LinuxPPS API ver. 1 registered
[    0.344509] pps_core: Software ver. 5.3.6 - Copyright 2005-2007 Rodolfo Giometti <giometti@linux.it>
[    0.353507] PTP clock support registered
[    0.360957] clocksource: Switched to clocksource riscv_clocksource
[    0.375408] NET: Registered PF_INET protocol family
[    0.379531] IP idents hash table entries: 32768 (order: 6, 262144 bytes, linear)
[    0.393573] tcp_listen_portaddr_hash hash table entries: 1024 (order: 2, 16384 bytes, linear)
[    0.400382] Table-perturb hash table entries: 65536 (order: 6, 262144 bytes, linear)
[    0.407902] TCP established hash table entries: 16384 (order: 5, 131072 bytes, linear)
[    0.415809] TCP bind hash table entries: 16384 (order: 7, 524288 bytes, linear)
[    0.428220] TCP: Hash tables configured (established 16384 bind 16384)
[    0.433454] UDP hash table entries: 1024 (order: 3, 32768 bytes, linear)
[    0.439578] UDP-Lite hash table entries: 1024 (order: 3, 32768 bytes, linear)
[    0.447090] NET: Registered PF_UNIX/PF_LOCAL protocol family
[    0.458551] Trying to unpack rootfs image as initramfs...
[    0.481089] workingset: timestamp_bits=62 max_order=19 bucket_order=0
[    0.651111] NET: Registered PF_ALG protocol family
[    0.654474] io scheduler mq-deadline registered
[    0.658650] io scheduler kyber registered
[    0.662727] io scheduler bfq registered
[    0.725838] gpio-nuclei f9c480000.lgpio: probed, ngpio=32, mask=0xff00000f, parent_irq=12
[    0.735894] nuclei-dmac f9c900000.sys_udma: dma mem channels 8, pa channels 0, dma requests 8
[    0.746503] nuclei-dmac f9c900000.sys_udma: NUCLEI DMAC driver (8 vchan) (8 pchan)
[    0.753078] nuclei-dmac f9c910000.acc_udma0: dma mem channels 2, pa channels 13, dma requests 103
[    0.799902] debugfs: Directory 'f9c910000.acc_udma0' with parent 'dmaengine' already present!
[    0.806731] nuclei-dmac f9c910000.acc_udma0: NUCLEI DMAC driver (103 vchan) (15 pchan)
[    0.815029] nuclei-dmac f9c920000.acc_udma1: dma mem channels 2, pa channels 12, dma requests 94
[    0.859820] debugfs: Directory 'f9c920000.acc_udma1' with parent 'dmaengine' already present!
[    0.866635] nuclei-dmac f9c920000.acc_udma1: NUCLEI DMAC driver (94 vchan) (14 pchan)
[    1.293231] f9c250000.serial: ttyNUC0 at MMIO 0xf9c250000 (irq = 16, base_baud = 6250000) is a Nuclei UART v0
[    1.301437] printk: console [ttyNUC0] enabled
[    1.301437] printk: console [ttyNUC0] enabled
[    1.309604] printk: bootconsole [sbi0] disabled
[    1.309604] printk: bootconsole [sbi0] disabled
[    1.418517] brd: module loaded
[    1.452963] loop: module loaded
[    1.457944] nuclei_spi f9c200000.spi: mapped; irq=17, cs=4
[    1.459056] Freeing initrd memory: 9344K
[    1.468551] spi-nor spi0.0: unrecognized JEDEC id bytes: ff ff ff ff ff ff
[    1.476600] CAN device driver interface
[    1.482675] nuclei_canfd_platform f9c270000.canfd: nuclei_canfd device registered (irq=18, version=0x20300)
[    1.536096] nuclei-xec f9c210000.xec eth0: using MII interface
[    1.541385] Generic PHY f9c210000.xec-ffffffff:01: attached PHY driver (mii_bus:phy_addr=f9c210000.xec-ffffffff:01, irq=POLL)
[    1.551011] nuclei-xec f9c210000.xec eth0: XEC mac at 0xf9c210000 irq 19
[    1.579717] nuclei-xec f9cdc0000.xec eth1: using GMII interface
[    1.584592] Generic PHY f9cdc0000.xec-ffffffff:00: attached PHY driver (mii_bus:phy_addr=f9cdc0000.xec-ffffffff:00, irq=POLL)
[    1.594775] nuclei-xec f9cdc0000.xec eth1: XEC mac at 0xf9cdc0000 irq 20
[    1.602679] i2c_dev: i2c /dev entries driver
[    1.608983] nuclei-mmc f99f04000.mmc: Got CD GPIO
[    1.654905] NET: Registered PF_INET6 protocol family
[    1.664530] Segment Routing with IPv6
[    1.666806] In-situ OAM (IOAM) with IPv6
[    1.670535] sit: IPv6, IPv4 and MPLS over IPv4 tunneling driver
[    1.678929] NET: Registered PF_PACKET protocol family
[    1.682315] can: controller area network core
[    1.686535] NET: Registered PF_CAN protocol family
[    1.691002] can: raw protocol
[    1.693734] can: broadcast manager protocol
[    1.697717] can: netlink gateway - max_hops=1
[    1.790258] clk: Not disabling unused clocks
[    1.797964] Freeing unused kernel image (initmem) memory: 2132K
[    1.802590] Run /init as init process
[    2.016967] mmc0: host does not support reading read-only switch, assuming write-enable
[    2.027761] mmc0: new high speed SDHC card at address aaaa
[    2.034250] mmcblk0: mmc0:aaaa SC16G 14.8 GiB
[    2.051477]  mmcblk0: p1
Saving 256 bits of non-creditable seed for next boot
Starting syslogd: OK
Starting klogd: OK
Running sysctl: OK
Configure eth0!
Configure eth1!
udhcpc: started, v1.37.0
udhcpc: started, v1.37.0
Starting mdev... OK
udhcpc: broadcasting discover
udhcpc: broadcasting discover
udhcpc: broadcasting discover
udhcpc: broadcasting discover
modprobe: can't change directory to '/lib/modules': No such file or directory
Starting haveged: haveged: command socket is listening at fd 3
OK
Starting crond: OK

Welcome to Nuclei System Technology
nucleisys login: [    7.741690] random: crng init done
udhcpc: broadcasting discover
udhcpc: broadcasting discover
udhcpc: no lease, forking to background
udhcpc: no lease, forking to background

Welcome to Nuclei System Technology
nucleisys login: root
Password:
# cat /proc/cpuinfo
processor       : 0
hart            : 1
isa             : rv64imafdc_zicbom_zicntr_zicsr_zifencei_zihpm_sscofpmf_sstc_svpbmt
mmu             : sv39
mvendorid       : 0x536
marchid         : 0x900
mimpid          : 0x40000

processor       : 1
hart            : 0
isa             : rv64imafdc_zicbom_zicntr_zicsr_zifencei_zihpm_sscofpmf_sstc_svpbmt
mmu             : sv39
mvendorid       : 0x536
marchid         : 0x900
mimpid          : 0x40000

# uname -a
Linux nucleisys 6.6.143+ #1 SMP Mon Nov  2 18:03:50 CST 2026 riscv64 GNU/Linux
#
```

The default login is:

- username: `root`
- password: `nuclei`

---

## 5. FAQ

### Q1: How do I switch to `cluster2`?

Rebuild the freeloader with `CLUSTER_ID=2`:

```bash
make freeloader CLUSTER_ID=2
```

Only the freeloader needs to be rebuilt; the kernel does not change. See section 3.2 for details on the related configuration.

### Q2: Can `cluster1` and `cluster2` run as a single Linux system?

No. They are independent runtime domains and should not be treated as a single shared Linux system image. If both are active, DDR memory regions and peripheral assignments must be planned carefully and must not overlap.

### Q3: Why do I need to check the Nuclei T0 Ecosystem Chip documentation?

Because SoC-level details such as boot mode, memory map, startup address, DDR usage, and cluster-specific feature support are hardware-specific and may vary by implementation. See the [Nuclei T0 Ecosystem Chip](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html) documentation for details.

### Q4: The build reports missing `libgmp.so.3`

If you see an error like:

```bash
error while loading shared libraries: libgmp.so.3: cannot open shared object file: No such file or directory
```

fix it with:

```bash
sudo ln -s /lib/x86_64-linux-gnu/libgmp.so /lib/x86_64-linux-gnu/libgmp.so.3
```

### Q5: Build or submodule download fails

Retry the submodule update:

```bash
git submodule update --recursive --init --depth=1
```

If the network is unstable, try again later or use a better mirror / network path.

### Q6: Which configurations are safe to modify?

For current SDK usage, the primary user-facing option is `CLUSTER_ID`. Other settings are intentionally fixed by default. For deeper SoC tuning, refer to the [Nuclei T0 Ecosystem Chip](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html) documentation and the corresponding SoC configuration files.

### Q7: Where can I report a problem?

If you run into an issue, please [create a new issue](https://github.com/Nuclei-Software/nuclei-t0-linuxsdk/issues/new) and include the error message, the command you ran, and the related log output.

---

## 6. Reference

- [Nuclei T0 Ecosystem Chip Documentation](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html)
- [Nuclei T0 Linux SDK Quick Start (中文)](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/quickstart/index.html)
- [Nuclei T0 Linux SDK 开发手册 (中文)](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/manual/index.html)
- [Nuclei T0 Linux SDK Quick Start (English)](https://doc.nucleisys.com/ecochip_t0/en/html/linuxsdk/quickstart/index.html)
- [Nuclei T0 Linux SDK Development Manual (English)](https://doc.nucleisys.com/ecochip_t0/en/html/linuxsdk/manual/index.html)
- [Buildroot Manual](https://buildroot.org/downloads/manual/manual.html)
- [OpenSBI Documentation](https://github.com/riscv/opensbi#documentation)
- [U-Boot Documentation](https://www.denx.de/wiki/U-Boot/Documentation)
- [Linux Kernel Documentation](https://www.kernel.org/doc/html/latest/)

---

This README is intended as a quick start and architecture overview. For hardware-specific details, use the [Nuclei T0 Ecosystem Chip](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html) documentation as the authority.
