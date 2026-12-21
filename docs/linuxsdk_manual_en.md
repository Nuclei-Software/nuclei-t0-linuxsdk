# Nuclei T0 Linux SDK Development Manual

For the quick start (environment, building images, flashing/booting, building an
application) see [`linuxsdk_quickstart_en.md`](linuxsdk_quickstart_en.md); the Chinese
version of this manual is in [`linuxsdk_manual_zh.md`](linuxsdk_manual_zh.md). For hardware
details (boot mode pins, DDR mapping, pinmux, ...) see the
[Nuclei T0 Ecosystem Chip documentation](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html).

## Contents

1. [Code Structure](#1-code-structure)
2. [Build System](#2-build-system)
3. [Boot Flow](#3-boot-flow)
4. [SPL](#4-spl)
5. [U-Boot](#5-u-boot)
6. [OpenSBI](#6-opensbi)
7. [Linux Kernel](#7-linux-kernel)
8. [Root Filesystem](#8-root-filesystem)
9. [Peripheral Drivers](#9-peripheral-drivers)
10. [Development and Debugging](#10-development-and-debugging)

---

## 1. Code Structure

```text
nuclei-t0-linuxsdk/
├── .github/            CI scripts and host dependency lists (apt.txt, pipreq.txt, workflows)
├── buildroot/          Buildroot sources (generates the rootfs / initramfs)
├── conf/t0soc/         platform and board configuration (makefile fragments, dts, defconfig, openocd, uboot.cmd ...)
├── docs/               driver user guides, images and test scripts
├── freeloader/         first stage loader sources (freeloader.S + linker scripts + Makefile)
├── linux/              Linux 6.6.143 kernel sources
├── opensbi/            OpenSBI sources (incl. platform/generic/nuclei)
├── u-boot/             U-Boot 2024.01 sources
├── work/               build output (not tracked)
├── Makefile            top-level build entry
├── Makefile.core       CORE -> ISA/ABI mapping table
└── README.md
```

Main directories:

| Directory | Description |
| --- | --- |
| `.github/` | host dependency lists (`apt.txt`, `pipreq.txt`) and CI build scripts (`build_sdk.sh`, ...) |
| `buildroot/` | Buildroot sources; builds the initramfs root filesystem (external prebuilt glibc toolchain) |
| `conf/t0soc/` | single entry point for platform/board configuration, see the table below |
| `docs/` | driver user guides (clk/pinctrl/dma/pwm/sai/canfd/xec ...), quick start, manual, test scripts and images |
| `freeloader/` | first stage loader running from NOR flash; moves OpenSBI/U-Boot/DTB into DDR |
| `linux/` | Linux kernel sources, incl. `drivers/*/nuclei*`, `drivers/gpu/drm/nuclei`, `sound/soc/nuclei` |
| `opensbi/` | OpenSBI sources; `platform/generic/nuclei/` holds the Nuclei platform code |
| `u-boot/` | U-Boot sources, board directory `board/nuclei/generic` |
| `work/t0soc/` | build output: kernel, U-Boot, OpenSBI, buildroot, freeloader, SD card images, ... |

### 1.1 Contents of `conf/t0soc/`

| File | Description |
| --- | --- |
| `freeloader.mk` | freeloader / boot parameters: `DDR_BASE`, `FLASH_BASE`, `FLASH_SIZE`, `CACHE_CTRL`, `SPFL1DCTRL1/2`, `MERGL1DCTRL`, `ENABLE_SMP`, `ENABLE_L2`, `AMPFW_*`, ... |
| `build.mk` | `FW_TEXT_START`, `UIMAGE_AE_CMD`, `INITRAMFS_PRECMD`, per-core AMP image variables |
| `nuclei_t0soc.dtsi` | SoC device tree (CPUs, peripheral nodes, addresses, interrupts, clocks) |
| `nuclei_t0soc_evb.dts` | board device tree (chosen/bootargs, reserved-memory, pinmux, on-board devices); includes `nuclei_t0soc.dtsi` |
| `nuclei-t0-pinfunc.h` | pinmux macros |
| `linux_rv64imafdc_defconfig` | Linux kernel defconfig |
| `buildroot_initramfs_rv64imafdc_config` | Buildroot configuration (rootfs) |
| `uboot_rv64imafdc_sd_config` | U-Boot defconfig (SD card boot) |
| `uboot_rv64imafdc_flash_config` | U-Boot defconfig (flash boot, not supported yet) |
| `uboot.cmd` | U-Boot boot script source (generates `boot.scr`) |
| `uboot_ubuntu.cmd` | example boot script without initrd |
| `copyfiles.txt` / `preramfs.sh` / `initramfs.txt` | initramfs generation (copy list, pre-processing script, cpio list) |
| `S03net` / `S100reboot` | rootfs start scripts (network setup, timed reboot) |
| `openocd_t0_core0.cfg` | OpenOCD config: target N300 (core0), with flash bank at `0xb8000000` |
| `openocd_t0_cluster1.cfg` / `openocd_t0_cluster2.cfg` | OpenOCD config: target cluster1 / cluster2 |
| `opensbi/customsoc.c` | OpenSBI platform init code (copied into `opensbi/platform/generic/nuclei/` at build time) |

---

## 2. Build System

### 2.1 Top-level variables

| Variable | Default | Meaning |
| --- | --- | --- |
| `SOC` | `t0soc` | SoC; keep the default |
| `BOARD` | `nuclei_t0soc_evb` | board configuration, selects the dts |
| `CORE` | `ux900fd` | RISC-V core, selects ISA/ABI (see `Makefile.core`) |
| `CLUSTER_ID` | `1` | runtime domain: `1` = cluster1, `2` = cluster2; also selects `FLASH_BASE` |
| `ARCH_EXT` | empty | extra ISA extensions (e.g. `v` for the vector extension) |
| `BOOT_MODE` | `sd` | `sd`: flash holds the loader, SD card holds kernel/rootfs; `flash`: everything in NOR flash (not supported yet) |

CORE -> ISA/ABI mapping in `Makefile.core`:

| CORE | ARCH | ABI |
| --- | --- | --- |
| `ux600` / `ux900` | `rv64imac` | `lp64` |
| `ux600fd` / `ux900fd` / `ux1000fd` | `rv64imafdc` | `lp64d` |
| `u900` | `rv32imac` | `ilp32` |
| `u900fd` | `rv32imafdc` | `ilp32d` |

`make help` prints the current configuration (`SOC/CORE/CLUSTER_ID/BOOT_MODE/BOARD`)
and every supported target.

### 2.2 Toolchain

The build uses the external prebuilt glibc toolchain configured by
`BR2_TOOLCHAIN_EXTERNAL_URL` in `conf/t0soc/buildroot_initramfs_rv64imafdc_config`
(GCC 14.2.1), installed into:

```
work/t0soc/buildroot_initramfs/host/bin/riscv64-unknown-linux-gnu-gcc
```

Inside the Makefile:

```
RISCV ?= work/t0soc/buildroot_initramfs/host
CROSS_COMPILE := $(RISCV)/bin/riscv64-unknown-linux-gnu-
```

The build stamp `work/t0soc/.buildroot_toolchain` prevents re-running this step.

### 2.3 Build outputs and dependencies

```text
conf/t0soc/nuclei_t0soc_evb.dts (+ nuclei_t0soc.dtsi)
   └─ gcc -E preprocessing → work/t0soc/nuclei_t0soc_evb_rv64imafdc.dts.preprocessed
        ├─ dtc → work/t0soc/nuclei_t0soc_evb_rv64imafdc.dtb   (U-Boot control device tree)
        └─ dtc → work/t0soc/boot/kernel.dtb                   (Linux device tree)

linux/ + linux defconfig
   └─ Image (work/t0soc/linux/arch/riscv/boot/Image), vmlinux
        └─ lz4 -9 + mkimage → work/t0soc/boot/uImage.lz4     (load/entry 0x00400000)

buildroot + buildroot config
   └─ rootfs.tar → work/t0soc/buildroot_initramfs_sysroot
        └─ preramfs.sh(copyfiles.txt) → gen_initramfs.sh(initramfs.txt)
           → work/t0soc/initramfs.cpio.gz
        └─ lz4 -l + mkimage → work/t0soc/boot/uInitrd.lz4

u-boot + uboot defconfig (+ dtb)
   └─ work/t0soc/u-boot/u-boot.bin

opensbi + conf/opensbi/customsoc.c
   └─ work/t0soc/opensbi/.../fw_jump.bin

conf/t0soc/uboot.cmd + mkimage → work/t0soc/boot/boot.scr

freeloader.S + freeloader.mk
   ├─ depends on fw_jump.bin, u-boot.bin, dtb (+ uImage.lz4/uInitrd.lz4 in flash mode)
   └─ work/t0soc/freeloader/freeloader.elf
```

### 2.4 Common make targets

| Target | Description |
| --- | --- |
| `make freeloader` | builds `work/t0soc/freeloader/freeloader.elf` |
| `make bootimages` | builds the SD-card files under `work/t0soc/boot/` and `boot.zip` |
| `make linux` | builds the kernel only (`Image`) |
| `make initrd` | builds `work/t0soc/initramfs.cpio.gz` only |
| `make uboot` | builds U-Boot only |
| `make opensbi` | builds OpenSBI `fw_jump.bin` only |
| `make opensbi_payload` | builds a single ELF with OpenSBI + kernel + DTB (`fw_payload.elf`, for JTAG loading/debug) |
| `make linux-menuconfig` / `buildroot_initramfs-menuconfig` / `buildroot_busybox-menuconfig` / `uboot-menuconfig` | configure kernel / rootfs / busybox / U-Boot; written back to `conf/t0soc/` |
| `make upload_freeloader` | programs the freeloader into NOR flash via gdb + OpenOCD |
| `make run_openocd` | starts OpenOCD (gdb server) only |
| `make debug_freeloader` | attaches gdb with Linux/OpenSBI/U-Boot symbols |
| `make upload_sbipayload` / `make debug_sbipayload` | load/debug `fw_payload.elf` |
| `make clean*` | `cleanboot`, `cleanlinux`, `cleanbuildroot`, `cleansysroot`, `cleanuboot`, `cleanfreeloader`, `cleanopensbi`, `clean`, `distclean` |
| `make backup` / `make snapshot` | back up images into `GENERATED/backup/`, or pack a source snapshot |

### 2.5 Configuration flow (menuconfig)

```bash
make linux-menuconfig                 # kernel: savedefconfig writes back conf/t0soc/linux_rv64imafdc_defconfig
make buildroot_initramfs-menuconfig   # rootfs: writes back conf/t0soc/buildroot_initramfs_rv64imafdc_config
make buildroot_busybox-menuconfig     # busybox: saved in work/t0soc/busybox.config.saved, restored automatically
make uboot-menuconfig                 # U-Boot: writes back conf/t0soc/uboot_rv64imafdc_<BOOT_MODE>_config
```

What to rebuild afterwards:

| Changed | Rebuild | Then |
| --- | --- | --- |
| kernel / rootfs | `make bootimages` | replace the files on the SD card |
| U-Boot | `make freeloader` | re-flash the freeloader |
| device tree (`conf/t0soc/*.dts`, `*.dtsi`, `nuclei-t0-pinfunc.h`) | `make bootimages` (+ `make freeloader` if U-Boot needs it too) | replace `kernel.dtb` on SD; re-flash the freeloader if it changed |

### 2.6 Device tree preprocessing

The device tree is first run through the C preprocessor, then compiled by `dtc`:

```make
DTS_DEFINES += -I$(confdir) -I$(linux_srcdir)/include
$(target_gcc) -E -nostdinc -undef -x assembler-with-cpp $(DTS_DEFINES) $(platform_dts) -o $(platform_preproc_dts)
dtc -O dtb -o $(platform_dtb) $(platform_preproc_dts)
```

- preprocessed output: `work/t0soc/nuclei_t0soc_evb_rv64imafdc.dts.preprocessed` (handy when debugging dts);
- tracked dependencies: `conf/t0soc/*.dtsi`, `conf/t0soc/*.h`.

### 2.7 initramfs / SD image generation details

1. Buildroot produces `rootfs.tar`, unpacked into `work/t0soc/buildroot_initramfs_sysroot`
   (excluding `./dev` and `./usr/share/locale`);
2. `bash conf/t0soc/preramfs.sh conf/t0soc <sysroot> copyfiles.txt` copies the files listed in
   `copyfiles.txt` into the sysroot (format `src dst_dir`, e.g. `S03net etc/init.d/`);
3. `linux/usr/gen_initramfs.sh -o work/t0soc/initramfs.cpio.gz conf/t0soc/initramfs.txt <sysroot>`;
4. `lz4 -9 -l initramfs.cpio.gz` + `mkimage -A riscv -T ramdisk -C lz4 -n Initrd` -> `boot/uInitrd.lz4`;
5. kernel: `lz4 -9 Image` + `mkimage -A riscv -O linux -T kernel -C lz4 -a 0x00400000 -e 0x00400000 -n Linux` -> `boot/uImage.lz4`;
6. script: `mkimage -A riscv -T script -O linux -C none -a 0 -e 0 -n bootscript -d conf/t0soc/uboot.cmd boot/boot.scr`;
7. finally zipped into `work/t0soc/boot.zip`.

### 2.8 Main outputs under `work/t0soc/`

| Path | Description |
| --- | --- |
| `freeloader/freeloader.elf` | first stage loader (programmed into NOR flash) |
| `boot/boot.scr`, `uImage.lz4`, `uInitrd.lz4`, `kernel.dtb` | SD card boot files |
| `boot.zip` | zip package of the four files above |
| `linux/` | kernel build directory (`vmlinux`, `arch/riscv/boot/Image`) |
| `u-boot/u-boot.bin` | U-Boot image (embedded into the freeloader) |
| `opensbi/platform/generic/firmware/fw_jump.bin` | OpenSBI (embedded into the freeloader) |
| `opensbi/.../fw_payload.elf` | output of `make opensbi_payload` |
| `nuclei_t0soc_evb_rv64imafdc.dtb` / `.dts.preprocessed` | platform DTB and preprocessed DTS |
| `buildroot_initramfs/` | Buildroot output (`host/` is the cross toolchain) |
| `buildroot_initramfs_sysroot/` | rootfs tree |
| `initramfs.cpio.gz` (and `.lz4`) | initramfs image |
| `vmlinux_payload.bin` | kernel with built-in initramfs (used by `opensbi_payload`) |

### 2.9 Incremental build notes

- the kernel target is forced (`FORCE`) so every `make` enters kbuild; kbuild decides
  whether a rebuild is actually needed;
- the Buildroot `.config` is refreshed only when it differs from
  `conf/t0soc/buildroot_initramfs_rv64imafdc_config`, so `menuconfig` results are kept;
- `buildroot_busybox-menuconfig` results are saved in `work/t0soc/busybox.config.saved`
  and restored automatically if Buildroot reverts busybox to its shipped config;
- when `CLUSTER_ID` changes, the Makefile rewrites `FLASH_BASE` in
  `conf/t0soc/freeloader.mk` with `sed` and relinks the freeloader.

---

## 3. Boot Flow

Using booting Linux from flash xip2 as an example (boot mode DIP switch selects flash2):

```text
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

### 3.1 DDR layout

| Address | Content | Description |
| --- | --- | --- |
| `0x0000_0000` | OpenSBI | copied from NOR flash by the freeloader |
| `0x0020_0000` | U-Boot | copied by the freeloader; U-Boot `CONFIG_TEXT_BASE` is `0x200000` too |
| `0x0101_0000` | boot flag / SMP flag / reboot counter | defined in freeloader.S |
| `0x0300_0000` | `uImage.lz4` | U-Boot `fatload` target |
| `0x0040_0000` | decompressed kernel Image | `mkimage -a/-e 0x00400000` |
| `0x0800_0000` | DTB | copied by freeloader + U-Boot `fatload ./kernel.dtb` |
| `0x0810_0000` | scratch area | defined in freeloader.S |
| `0x0830_0000` | `uInitrd.lz4` | U-Boot `fatload` target |
| `0x7E00_0000` | reserved area (rpmsg / syscache non-cacheable, 2MB) | `reserved-memory` and OpenSBI setup |

### 3.2 NOR flash layout (approximate)

The OpenOCD flash bank base is `0xb8000000` (N300 view, i.e. `0xfb8000000` from the
cluster view), `FLASH_SIZE` defaults to 8M (`conf/t0soc/freeloader.mk`):

| Offset | Content | Description |
| --- | --- | --- |
| `0x000000` | N300 image (`docs/t0_core0_boot.elf` reference) | loaded by the BootROM according to the boot mode |
| `0x080000` | cluster2 freeloader | `FLASH_BASE = 0xfb8080000` when `CLUSTER_ID=2` |
| `0x180000` | cluster1 freeloader | `FLASH_BASE = 0xfb8180000` when `CLUSTER_ID=1` |

### 3.3 Boot arguments

The kernel command line comes from `/chosen/bootargs` in the device tree
(`conf/t0soc/nuclei_t0soc_evb.dts`):

```
bootargs = "earlycon=sbi console=ttyNUC0 clk_ignore_unused";
stdout-path = "serial0";
```

---

## 4. SPL

This T0 Linux SDK does **not** use SPL: there is no SPL configuration and no SPL
binary in the repository; U-Boot runs as a single stage (`CONFIG_RISCV_SMODE=y`,
`CONFIG_TEXT_BASE=0x200000`).

If SPL is required, refer to the `dev_nuclei_6.6_v3_spl_fit` branch of the Nuclei Linux
SDK on GitHub
(<https://github.com/Nuclei-Software/nuclei-linux-sdk/tree/dev_nuclei_6.6_v3_spl_fit>):
that branch boots with **U-Boot SPL** (together with FIT images), where the SPL performs
the basic initialisation and then loads OpenSBI / U-Boot. The current T0 Linux SDK does
not use this approach; refer to that branch when SPL support is needed.

In this SDK the first-stage role is covered by the following two parts, see chapter 3
and quick start section 4.1:

1. **N300 image** (`docs/t0_core0_boot.elf`, built with the bare-metal SDK): loaded by
   the N300 BootROM according to the boot mode; it sets up clocks, initialises DDR,
   configures the cluster1/cluster2 boot addresses and releases both clusters;
2. **freeloader** (`freeloader/` in this SDK): runs from NOR flash, enables the cache,
   copies OpenSBI / U-Boot / DTB into DDR and jumps to OpenSBI.

---

## 5. U-Boot

- Version: U-Boot 2024.01; runs in S-mode (`CONFIG_RISCV_SMODE=y`);
- board code: `u-boot/board/nuclei/generic/generic.c`, `CONFIG_TARGET_NUCLEI_GENERIC_SOC=y`;
- defconfig: `conf/t0soc/uboot_rv64imafdc_sd_config` (SD card boot) /
  `uboot_rv64imafdc_flash_config` (flash boot, not supported yet).

Key options (SD card configuration):

| Option | Value | Description |
| --- | --- | --- |
| `CONFIG_TEXT_BASE` | `0x200000` | U-Boot load address (placed there by the freeloader) |
| `CONFIG_SYS_LOAD_ADDR` | `0x200000` | |
| `CONFIG_BOOTCOMMAND` | `run distro_bootcmd` | actual load flow driven by `boot.scr` |
| `CONFIG_BOOTDELAY` | `5` | |
| `CONFIG_FIT` / `CONFIG_DISTRO_DEFAULTS` | `y` | |
| `CONFIG_MMC_NUCLEI` | `y` | SD card controller |
| `CONFIG_DM_MTD` + `CONFIG_SPI_FLASH_*` | `y` | NOR flash (SPI-NOR) |
| `CONFIG_CMD_SF` / `CONFIG_CMD_MTD` / `CONFIG_CMD_MTDPARTS` | `y` | flash commands |
| `CONFIG_FAT_WRITE` | `y` | writable FAT (SD card) |
| `# CONFIG_NET is not set` | — | no network stack in U-Boot |
| `# CONFIG_EFI_LOADER is not set` | — | |

### 5.1 Build

```make
uboot_bin: $(uboot_wrkdir)/.config $(platform_dtb)
    $(MAKE) -C u-boot O=work/t0soc/u-boot CROSS_COMPILE=... EXT_DTB=$(platform_dtb) all
```

- `.config` comes from `conf/t0soc/uboot_rv64imafdc_<BOOT_MODE>_config`;
- `EXT_DTB` makes the platform DTB the control device tree of U-Boot itself;
- the output `work/t0soc/u-boot/u-boot.bin` is embedded into the freeloader
  (`.ubootpayload`) and moved to DDR `0x200000` by the freeloader;
- after changing the U-Boot configuration, run `make freeloader` and re-flash NOR flash.

### 5.2 boot.scr and the load flow

`conf/t0soc/uboot.cmd` is packed into `boot.scr` with `mkimage -T script`:

```sh
test -z "${bootloc}"   && setenv bootloc .
test -z "${kernelimg}" && setenv kernelimg ${bootloc}/uImage.lz4
test -z "${rootfsimg}" && setenv rootfsimg ${bootloc}/uInitrd.lz4
test -z "${dtbimg}"    && setenv dtbimg    ${bootloc}/kernel.dtb

echo "Boot images located in ${bootloc}"
echo "Loading kernel: ${kernelimg}"
fatload mmc 0 0x3000000 ${kernelimg}
echo "Loading ramdisk: ${rootfsimg}"
fatload mmc 0 0x8300000 ${rootfsimg}
if test -e mmc 0 ${dtbimg} ; then
    echo "Loading dtb: ${dtbimg}"
    fatload mmc 0 0x8000000 ${dtbimg}
else
    echo "${dtbimg} not found, ignore it"
fi
echo "Starts booting from SD"
bootm 0x3000000 0x8300000 0x8000000
```

- load addresses: kernel `0x3000000`, initrd `0x8300000`, dtb `0x8000000`;
- `kernel.dtb` is optional: if missing, U-Boot uses the DTB from the freeloader image;
- `conf/t0soc/uboot_ubuntu.cmd` is a variant without initrd
  (`bootm 0x3000000 - 0x8000000`) for Ubuntu rootfs setups.

### 5.3 flash boot configuration (not supported yet)

`uboot_rv64imafdc_flash_config` uses `CONFIG_BOOTCOMMAND="bootm 0x3000000 0x8300000 0x8000000"`,
and the kernel/initrd are embedded into the freeloader as well (`make freeloader BOOT_MODE=flash`
requires a bigger flash). This mode is not supported yet and is kept for reference.

---

## 6. OpenSBI

- Version: OpenSBI v1.3 (`opensbi/`);
- build parameters: `PLATFORM=generic FW_TEXT_START=0x00000000`
  (`FW_TEXT_START` is defined in `conf/t0soc/build.mk`); `PLATFORM_RISCV_ISA/ABI/XLEN`
  follow `CORE`;
- output: `work/t0soc/opensbi/platform/generic/firmware/fw_jump.bin`
  (`fw_jump` jumps to U-Boot: `Next Address = 0x200000`, `a1 = DTB`);
- `make opensbi_payload` produces `fw_payload.elf` (OpenSBI + kernel + DTB in one ELF,
  kernel with built-in initramfs): in this case OpenSBI loads and runs the kernel directly,
  without U-Boot; it can be loaded into DDR over JTAG with `make upload_sbipayload`.

### 6.1 Platform code

At build time the files under `conf/t0soc/opensbi/` are copied into
`opensbi/platform/generic/nuclei/` (`customsoc.c` matches `nuclei,t0soc` /
`nuclei,customsoc`):

**early_init**

- `clint_offset_quirk = 0x1000` (the CLINT is not aligned to 0x10000);
- switch the mtime clock to `aond_sys_clk` 1MHz: write `0xf9c100000 + 0x104/0x108/0x110` (1 / 19 / 2).

**final_init** (cold boot)

- **syscache**: read `0xf9c490000 + 0xd8` (way enable); if `< 65535` syscache is present:
  - mark 2MB at `0x7E000000` as non-cacheable (`+0x608 = 0xffe00000`, `+0x408 = 0x7E000005`);
  - enable syscache (`+0x10` bit0);
- enable the cluster1/cluster2 req sysrst (`0xf9c100000 + 0xc80`, bit12/bit13);
- configure `mattri0` so the SoC region starting at `0xf80000000` is device memory
  (avoids address black holes);
- if `mcfg_info.tee` (CSR `0xfc2`) is set, configure spmp so U-mode can access all regions;
- mark 2MB at `0x7E000000` as non-cacheable (`mattri1`).

---

## 7. Linux Kernel

- Version: Linux 6.6.143 (`linux/`);
- defconfig: `conf/t0soc/linux_rv64imafdc_defconfig`;
- build: `make linux` (`O=work/t0soc/linux ARCH=riscv CROSS_COMPILE=... vmlinux Image`);
- outputs: `work/t0soc/linux/arch/riscv/boot/Image`, `work/t0soc/linux/vmlinux`.

### 7.1 Device tree and boot arguments

- DTS: `conf/t0soc/nuclei_t0soc_evb.dts` + `conf/t0soc/nuclei_t0soc.dtsi`
  (+ pinmux header `nuclei-t0-pinfunc.h`);
- compiled outputs: `work/t0soc/nuclei_t0soc_evb_rv64imafdc.dtb` and
  `work/t0soc/boot/kernel.dtb`; in the current SDK both are byte-for-byte identical:
  - `kernel.dtb` was originally meant for the kernel (placed on the SD card);
  - `nuclei_t0soc_evb_rv64imafdc.dtb` is embedded in the freeloader image and used by
    OpenSBI and U-Boot; when `kernel.dtb` is absent on the SD card, the kernel uses this
    DTB directly;
- the DTB is not only used by U-Boot, OpenSBI uses it as well (passed in `a1` at boot);
- kernel command line: `/chosen/bootargs` = `earlycon=sbi console=ttyNUC0 clk_ignore_unused`;
- default hostname: `CONFIG_DEFAULT_HOSTNAME="nucleisys"`.

> Note: `nuclei_t0soc_evb_rv64imafdc.dtb` is burned into flash inside the freeloader,
> while `kernel.dtb` lives on the SD card. When both come from the same dts, do **not**
> put `kernel.dtb` on the SD card: after changing the dts, `make freeloader` and re-flashing
> the freeloader updates the DTB in flash, but if the `kernel.dtb` on the SD card is not
> updated, the kernel still uses the stale DTB from the SD card and the new dts has no effect.

### 7.2 Main configuration options

| Function | Option | DT compatible |
| --- | --- | --- |
| clock / reset | `CONFIG_COMMON_CLK_NUCLEI` | `nuclei,ccu` |
| pinmux | `CONFIG_PINCTRL_NUCLEI_T0` | `nuclei,iomuxc` |
| GPIO | `CONFIG_GPIO_NUCLEI` | `nuclei,gpio` |
| UART | `CONFIG_SERIAL_NUCLEI` / `CONFIG_SERIAL_NUCLEI_CONSOLE` | `nuclei,uart0` |
| SPI | `CONFIG_SPI_NUCLEI` (+ `SPI_SPIDEV`) | `nuclei,spi` |
| I2C | `CONFIG_I2C_NUCLEI` (+ `I2C_CHARDEV`) | `nuclei,i2c` |
| SD/MMC | `CONFIG_MMC_NUCLEI` | `nuclei,mmc` |
| DMA | `CONFIG_NUCLEI_DMA` | `nuclei,dmac` |
| Ethernet | `CONFIG_NUCLEI_XEC` | `nuclei,xec` |
| CAN-FD | `CONFIG_CAN_NUCLEI_CANFD` / `CONFIG_CAN_NUCLEI_CANFD_PLATFORM` | `nuclei,n_canfd` |
| PWM | `CONFIG_PWM_NUCLEI_ADVTIMER` | `nuclei,advtimer-pwm` |
| SAI (audio) | `CONFIG_SND_SOC_NUCLEI_SAI` | `nuclei,sai-v1` |
| IPC | `CONFIG_NUCLEI_IDU` / `CONFIG_RPMSG_NUCLEI` | `nuclei,idu` / `nuclei,rpmsg` |
| display (DRM) | `CONFIG_DRM_NUCLEI` (disabled by default) | `nuclei,display` |

Others of interest: `CONFIG_SMP=y`, `CONFIG_DEBUG_FS=y`, `CONFIG_PRINTK_TIME=y`,
`CONFIG_OF_OVERLAY=y`, `CONFIG_MTD_SPI_NOR=y`, `CONFIG_SERIAL_EARLYCON_RISCV_SBI=y`.

> The default defconfig does not enable `CONFIG_KALLSYMS`, `CONFIG_FTRACE`,
> `CONFIG_MAGIC_SYSRQ`; enable them with `make linux-menuconfig` when needed.

### 7.3 Modifying the kernel

1. `make linux-menuconfig` to change the configuration (written back to the defconfig);
2. edit the sources (`linux/drivers/...` etc.);
3. `make bootimages` to regenerate `uImage.lz4` (and `uInitrd.lz4` if the rootfs changed);
4. copy to the SD card and power cycle.

---

## 8. Root Filesystem

The current rootfs is a Buildroot-generated **initramfs** (loaded into RAM; changes on
the board are lost on reboot).

### 8.1 Buildroot configuration highlights

`conf/t0soc/buildroot_initramfs_rv64imafdc_config`:

| Option | Value | Description |
| --- | --- | --- |
| `BR2_TOOLCHAIN_EXTERNAL_URL` | `.../nuclei_riscv_glibc_prebuilt_linux64_2026.11.tar.bz2` | Nuclei prebuilt glibc toolchain (GCC 14.2.1) |
| `BR2_TARGET_GENERIC_HOSTNAME` | `nucleisys` | hostname |
| `BR2_TARGET_GENERIC_ISSUE` | `Welcome to Nuclei System Technology` | login banner |
| `BR2_TARGET_GENERIC_ROOT_PASSWD` | `nuclei` | root password |
| `BR2_SYSTEM_BIN_SH_BASH` | `y` | default shell is bash |
| `BR2_SYSTEM_DHCP` | `eth0` | DHCP interface |
| `BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_MDEV` | `y` | dynamic device nodes (mdev) |

Selected packages: `busybox`, `alsa-utils` (amixer/aplay/speaker-test), `strace`,
`stress`, `stress-ng`, `duma`, `memstat`, `cache-calibrator`, `dosfstools`, `f2fs-tools`,
`mmc-utils`, `mtd` (mtd_debug/flash_erase ...), `minicom`, `haveged`, `can-utils`,
`ethtool`, `iperf`, `iperf3`, `iproute2`.

### 8.2 Generation flow

```text
buildroot_initramfs_rv64imafdc_config
  → buildroot build → work/t0soc/buildroot_initramfs/images/rootfs.tar
  → unpacked into work/t0soc/buildroot_initramfs_sysroot
  → preramfs.sh copies files listed in conf/t0soc/copyfiles.txt
       (default: S03net -> etc/init.d/)
  → linux/usr/gen_initramfs.sh -o work/t0soc/initramfs.cpio.gz \
       conf/t0soc/initramfs.txt work/t0soc/buildroot_initramfs_sysroot
  → lz4 -9 -l + mkimage → work/t0soc/boot/uInitrd.lz4
```

`conf/t0soc/initramfs.txt` defines the basic cpio layout:

```
dir /dev 755 0 0
nod /dev/console 644 0 0 c 5 1
nod /dev/null 644 0 0 c 1 3
slink /init /bin/busybox 755 0 0
```

### 8.3 Boot and init

- `/etc/inittab`: mounts proc/sys/tmp, runs `/etc/init.d/rcS`, starts
  `getty -L console 0 vt100` on the console;
- `/etc/init.d/rcS` runs in order: `S01seedrng`, `S01syslogd`, `S02klogd`, `S02sysctl`,
  `S03net`, `S10mdev`, `S21haveged`, `S50crond`;
- `S03net`: brings up `lo`, and if `eth0` / `eth1` exist runs `udhcpc -i ethX -b -R &`;
- login: user `root`, password `nuclei`; console device `ttyNUC0` (115200 8N1);
- there is no `/lib/modules`: all drivers are built into the kernel;
- the SD card is not automounted (`etc/fstab` only mounts `/proc`, `/dev/pts`, `/sys`,
  `/tmp`, `/run`, `/dev/shm`); mount it manually with `mount /dev/mmcblk0p1 /mnt`.

### 8.4 Adding files to the rootfs

- single files: put them under `conf/t0soc/` and add a line `file dst_dir` to
  `conf/t0soc/copyfiles.txt` (e.g. `hello usr/bin`), then `make bootimages`;
- packages: enable them in `make buildroot_initramfs-menuconfig` (written back to
  `conf/t0soc/buildroot_initramfs_rv64imafdc_config`), then `make bootimages`.

---

## 9. Peripheral Drivers

Driver sources live in `linux/drivers/*/nuclei*`, `linux/drivers/gpu/drm/nuclei` and
`linux/sound/soc/nuclei`; device tree nodes are in `conf/t0soc/nuclei_t0soc.dtsi`, and
board enablement / pinmux in `conf/t0soc/nuclei_t0soc_evb.dts` and `nuclei-t0-pinfunc.h`.

| Peripheral | Driver sources | DT compatible | Kconfig | User guide |
| --- | --- | --- | --- | --- |
| clock / reset | `drivers/clk/nuclei/` | `nuclei,ccu` | `COMMON_CLK_NUCLEI` | [clk_reset_driver_user_guide.md](clk_reset_driver_user_guide.md) |
| pinmux | `drivers/pinctrl/nuclei/` | `nuclei,iomuxc` | `PINCTRL_NUCLEI_T0` | [pinctrl_driver_user_guide.md](pinctrl_driver_user_guide.md) |
| GPIO | `drivers/gpio/gpio-nuclei.c` | `nuclei,gpio` | `GPIO_NUCLEI` | — |
| UART | `drivers/tty/serial/nuclei_uart.c` | `nuclei,uart0` | `SERIAL_NUCLEI` | — |
| SPI | `drivers/spi/spi-nuclei.c` | `nuclei,spi` | `SPI_NUCLEI` | — |
| I2C | `drivers/i2c/busses/i2c-nuclei.c` | `nuclei,i2c` | `I2C_NUCLEI` | — |
| SD/MMC | `drivers/mmc/host/nuclei-mmc.c` | `nuclei,mmc` | `MMC_NUCLEI` | — |
| DMA | `drivers/dma/nuclei-dma.c` | `nuclei,dmac` | `NUCLEI_DMA` | [dma_driver_user_guide.md](dma_driver_user_guide.md) |
| Ethernet | `drivers/net/ethernet/nuclei/xec.c` | `nuclei,xec` | `NUCLEI_XEC` | [xec_driver_user_guide.md](xec_driver_user_guide.md) |
| CAN-FD | `drivers/net/can/nuclei_canfd/` | `nuclei,n_canfd` | `CAN_NUCLEI_CANFD` / `CAN_NUCLEI_CANFD_PLATFORM` | [canfd_driver_user_guide.md](canfd_driver_user_guide.md) |
| PWM | `drivers/pwm/pwm-nuclei-advtimer.c` | `nuclei,advtimer-pwm` | `PWM_NUCLEI_ADVTIMER` | [pwm_advtimer_driver_user_guide.md](pwm_advtimer_driver_user_guide.md) |
| SAI (audio) | `sound/soc/nuclei/` | `nuclei,sai-v1` | `SND_SOC_NUCLEI_SAI` | [sai_driver_user_guide.md](sai_driver_user_guide.md) |
| mailbox / RPMsg | `drivers/mailbox/nuclei-idu.c`, `drivers/rpmsg/nuclei_rpmsg.c` | `nuclei,idu` / `nuclei,rpmsg` | `NUCLEI_IDU` / `RPMSG_NUCLEI` | — |
| display (DRM) | `drivers/gpu/drm/nuclei/` | `nuclei,display` | `DRM_NUCLEI` (disabled by default) | — |

`docs/` also contains test scripts: `dma_mem2mem_test.sh` (DMA mem2mem / dmatest),
`spi_nor_rw_test.sh` / `norflash_rw_test.sh` (SPI NOR read/write), and others.

---

## 10. Development and Debugging

### 10.1 JTAG / OpenOCD / gdb

| Config | Target |
| --- | --- |
| `conf/t0soc/openocd_t0_core0.cfg` | N300 (core0), to program the N300 image |
| `conf/t0soc/openocd_t0_cluster1.cfg` | cluster1 (with flash bank `0xfb8000000`) |
| `conf/t0soc/openocd_t0_cluster2.cfg` | cluster2 |

The Makefile flash/debug targets use `conf/t0soc/openocd.cfg`; copy the one matching
your target first (e.g. `cp conf/t0soc/openocd_t0_core0.cfg conf/t0soc/openocd.cfg`), then:

```bash
make run_openocd            # start OpenOCD (gdb server)
make upload_freeloader      # program the freeloader via gdb + OpenOCD
make debug_freeloader       # attach gdb with Linux/OpenSBI/U-Boot symbols
make opensbi_payload        # build fw_payload.elf (OpenSBI + kernel + DTB)
make upload_sbipayload      # load fw_payload.elf directly into DDR over JTAG
make debug_sbipayload       # debug fw_payload.elf
```

`GDBREMOTE` overrides the gdb remote connection (e.g. `GDBREMOTE=192.168.43.199:3333`).

If programming fails or verification fails, erase the affected sectors in gdb first:

```
(gdb) monitor flash                      # help for all flash sub-commands
(gdb) monitor flash info 0               # bank / sector layout (64KB per sector)
(gdb) monitor flash erase_sector 0 24 25 # erase sectors 24 and 25 (example)
```

### 10.2 Serial console

- `ttyNUC0`, 115200 8N1, no flow control;
- the base board Type-C port provides 5V power, JTAG and the serial console (the JTAG
  debugger has a built-in serial port).

### 10.3 Kernel logs and debugging tools

- `dmesg` / `cat /proc/sys/kernel/printk`; `CONFIG_PRINTK_TIME=y` by default;
- `/sys/kernel/debug/` (`CONFIG_DEBUG_FS=y`), e.g. `/sys/kernel/debug/dmaengine`;
- driver debug options: `CONFIG_I2C_DEBUG_CORE/ALGO/BUS`, `CONFIG_MMC_DEBUG`,
  `CONFIG_DMADEVICES_DEBUG` / `CONFIG_DMADEVICES_VDEBUG`;
- `CONFIG_KALLSYMS`, `CONFIG_FTRACE`, `CONFIG_MAGIC_SYSRQ` are not enabled by default;
  turn them on with `make linux-menuconfig` when you need stack traces / tracing / sysrq;
- the rootfs ships `strace`, `duma`, `memstat`, `stress-ng`, `iperf3`, `ethtool`,
  `can-utils`, `mmc-utils`, `mtd-utils`, `minicom`, ...

### 10.4 Device tree and boot troubleshooting

- preprocessed DTS: `work/t0soc/nuclei_t0soc_evb_rv64imafdc.dts.preprocessed`;
- U-Boot can be interrupted on the serial console (`Hit any key to stop autoboot`); use
  `printenv`, `fatload`, `md`, `bootm` to load images manually for verification;
- when boot fails, check: boot mode DIP switch (flash2), whether the freeloader has been
  programmed, whether the N300 image is in flash, and whether the four files are present
  on the SD card.
