# Nuclei T0 Linux SDK 开发手册

快速上手（环境、构建镜像、烧写启动、编译 App）见
[`linuxsdk_quickstart_zh.md`](linuxsdk_quickstart_zh.md)；英文版手册见
[`linuxsdk_manual_en.md`](linuxsdk_manual_en.md)；硬件细节（启动模式引脚、DDR 映射、
pinmux 等）见
[Nuclei T0 Ecosystem Chip 文档](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html)。

## 目录

1. [代码目录结构](#1-代码目录结构)
2. [构建系统](#2-构建系统)
3. [启动流程](#3-启动流程)
4. [SPL](#4-spl)
5. [U-Boot](#5-u-boot)
6. [OpenSBI](#6-opensbi)
7. [Linux Kernel](#7-linux-kernel)
8. [根文件系统](#8-根文件系统)
9. [外设驱动](#9-外设驱动)
10. [开发调试](#10-开发调试)

---

## 1. 代码目录结构

```text
nuclei-t0-linuxsdk/
├── .github/            CI 脚本与主机依赖清单（apt.txt、pipreq.txt、workflows）
├── buildroot/          Buildroot 源码（生成 rootfs / initramfs）
├── conf/t0soc/         平台与板级配置（makefile 片段、dts、defconfig、openocd、uboot.cmd …）
├── docs/               驱动使用文档、图片与测试脚本
├── freeloader/        一级 loader 源码（freeloader.S + 链接脚本 + Makefile）
├── linux/              Linux 6.6.143 内核源码
├── opensbi/            OpenSBI 源码（含 platform/generic/nuclei）
├── u-boot/             U-Boot 2024.01 源码
├── work/               构建输出（不入库）
├── Makefile            顶层构建入口
├── Makefile.core       CORE → ISA/ABI 映射表
└── README.md
```

主要目录说明：

| 目录 | 说明 |
| --- | --- |
| `.github/` | 主机依赖（`apt.txt`、`pipreq.txt`）、CI 构建脚本（`build_sdk.sh` 等） |
| `buildroot/` | Buildroot 源码；用于生成 initramfs 根文件系统（外部预编译 glibc 工具链） |
| `conf/t0soc/` | 平台/板级配置的总入口，见下表 |
| `docs/` | 各驱动使用文档（clk/pinctrl/dma/pwm/sai/canfd/xec 等）、快速上手手册、测试脚本与图片 |
| `freeloader/` | NOR flash 中运行的一级 loader，负责把 OpenSBI/U-Boot/DTB 搬到 DDR |
| `linux/` | Linux 内核源码，含 `drivers/*/nuclei*`、`drivers/gpu/drm/nuclei`、`sound/soc/nuclei` |
| `opensbi/` | OpenSBI 源码；`platform/generic/nuclei/` 是 Nuclei 平台代码 |
| `u-boot/` | U-Boot 源码，板级目录 `board/nuclei/generic` |
| `work/t0soc/` | 构建输出：内核、U-Boot、OpenSBI、buildroot、freeloader、SD 卡镜像等 |

### 1.1 `conf/t0soc/` 一览

| 文件 | 说明 |
| --- | --- |
| `freeloader.mk` | freeloader / 启动参数：`DDR_BASE`、`FLASH_BASE`、`FLASH_SIZE`、`CACHE_CTRL`、`SPFL1DCTRL1/2`、`MERGL1DCTRL`、`ENABLE_SMP`、`ENABLE_L2`、`AMPFW_*` 等 |
| `build.mk` | `FW_TEXT_START`、`UIMAGE_AE_CMD`、`INITRAMFS_PRECMD`、AMP 各核镜像变量 |
| `nuclei_t0soc.dtsi` | SoC 级设备树（CPU、外设节点、地址、中断、时钟） |
| `nuclei_t0soc_evb.dts` | 板级设备树（chosen/bootargs、reserved-memory、pinmux、板载设备），include `nuclei_t0soc.dtsi` |
| `nuclei-t0-pinfunc.h` | pinmux 宏定义 |
| `linux_rv64imafdc_defconfig` | Linux 内核 defconfig |
| `buildroot_initramfs_rv64imafdc_config` | Buildroot 配置（rootfs） |
| `uboot_rv64imafdc_sd_config` | U-Boot defconfig（SD 卡启动） |
| `uboot_rv64imafdc_flash_config` | U-Boot defconfig（flash 启动，目前暂不支持） |
| `uboot.cmd` | U-Boot 启动脚本源文件（生成 `boot.scr`） |
| `uboot_ubuntu.cmd` | 无 initrd 的启动脚本示例 |
| `copyfiles.txt` / `preramfs.sh` / `initramfs.txt` | initramfs 生成相关（拷贝文件列表、预处理脚本、cpio 列表） |
| `S03net` / `S100reboot` | rootfs 启动脚本（网络配置、定时重启） |
| `openocd_t0_core0.cfg` | OpenOCD 配置：目标 N300（core0），含 flash bank `0xb8000000` |
| `openocd_t0_cluster1.cfg` / `openocd_t0_cluster2.cfg` | OpenOCD 配置：目标 cluster1 / cluster2 |
| `opensbi/customsoc.c` | OpenSBI 平台初始化代码（构建时拷入 `opensbi/platform/generic/nuclei/`） |

---

## 2. 构建系统

### 2.1 顶层变量

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `SOC` | `t0soc` | SoC，保持默认 |
| `BOARD` | `nuclei_t0soc_evb` | 板级配置，决定使用的 dts |
| `CORE` | `ux900fd` | RISC-V 核，决定 ISA/ABI（见 `Makefile.core`） |
| `CLUSTER_ID` | `1` | 运行域：`1` = cluster1，`2` = cluster2；同时决定 `FLASH_BASE` |
| `ARCH_EXT` | 空 | 附加扩展（如 `v` 表示带向量扩展） |
| `BOOT_MODE` | `sd` | `sd`：flash 放 loader，SD 卡放 kernel/rootfs；`flash`：全部放 NOR flash（目前暂不支持） |

`Makefile.core` 中的核 → ISA/ABI 映射：

| CORE | ARCH | ABI |
| --- | --- | --- |
| `ux600` / `ux900` | `rv64imac` | `lp64` |
| `ux600fd` / `ux900fd` / `ux1000fd` | `rv64imafdc` | `lp64d` |
| `u900` | `rv32imac` | `ilp32` |
| `u900fd` | `rv32imafdc` | `ilp32d` |

`make help` 会打印当前配置（`SOC/CORE/CLUSTER_ID/BOOT_MODE/BOARD`）和支持的所有目标。

### 2.2 工具链

构建使用 buildroot 的外部预编译工具链（glibc，GCC 14.2.1），由
`conf/t0soc/buildroot_initramfs_rv64imafdc_config` 中的
`BR2_TOOLCHAIN_EXTERNAL_URL` 指定，安装到：

```
work/t0soc/buildroot_initramfs/host/bin/riscv64-unknown-linux-gnu-gcc
```

Makefile 内部：

```
RISCV ?= work/t0soc/buildroot_initramfs/host
CROSS_COMPILE := $(RISCV)/bin/riscv64-unknown-linux-gnu-
```

工具链的构建戳文件是 `work/t0soc/.buildroot_toolchain`，之后不会重复执行。

### 2.3 构建产物与依赖关系

```text
conf/t0soc/nuclei_t0soc_evb.dts (+ nuclei_t0soc.dtsi)
   └─ gcc -E 预处理 → work/t0soc/nuclei_t0soc_evb_rv64imafdc.dts.preprocessed
        ├─ dtc → work/t0soc/nuclei_t0soc_evb_rv64imafdc.dtb   （U-Boot 控制设备树）
        └─ dtc → work/t0soc/boot/kernel.dtb                   （Linux 设备树）

linux/ + linux defconfig
   └─ Image (work/t0soc/linux/arch/riscv/boot/Image), vmlinux
        └─ lz4 -9 + mkimage → work/t0soc/boot/uImage.lz4     （加载/入口 0x00400000）

buildroot + buildroot 配置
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
   ├─ 依赖 fw_jump.bin、u-boot.bin、dtb（+ flash 模式下的 uImage.lz4/uInitrd.lz4）
   └─ work/t0soc/freeloader/freeloader.elf
```

### 2.4 常用 make 目标

| 目标 | 说明 |
| --- | --- |
| `make freeloader` | 生成 `work/t0soc/freeloader/freeloader.elf` |
| `make bootimages` | 生成 `work/t0soc/boot/` 下的 SD 卡镜像与 `boot.zip` |
| `make linux` | 只编译内核（`Image`） |
| `make initrd` | 只生成 `work/t0soc/initramfs.cpio.gz` |
| `make uboot` | 只编译 U-Boot |
| `make opensbi` | 只生成 OpenSBI `fw_jump.bin` |
| `make opensbi_payload` | 生成 OpenSBI + kernel + DTB 合一 ELF（`fw_payload.elf`，JTAG 直载调试用） |
| `make linux-menuconfig` / `buildroot_initramfs-menuconfig` / `buildroot_busybox-menuconfig` / `uboot-menuconfig` | 配置内核 / rootfs / busybox / U-Boot，退出后写回 `conf/t0soc/` |
| `make upload_freeloader` | 用 gdb + OpenOCD 烧写 freeloader 到 NOR flash |
| `make run_openocd` | 只启动 OpenOCD（gdb server） |
| `make debug_freeloader` | 连接 gdb 并加载 Linux/OpenSBI/U-Boot 符号 |
| `make upload_sbipayload` / `make debug_sbipayload` | 烧写/调试 `fw_payload.elf`（调试用） |
| `make clean*` | `cleanboot`、`cleanlinux`、`cleanbuildroot`、`cleansysroot`、`cleanuboot`、`cleanfreeloader`、`cleanopensbi`、`clean`、`distclean` |
| `make backup` / `make snapshot` | 备份镜像到 `GENERATED/backup/`，或打包源码快照 |

### 2.5 配置流程（menuconfig）

```bash
make linux-menuconfig                 # 内核：savedefconfig 后写回 conf/t0soc/linux_rv64imafdc_defconfig
make buildroot_initramfs-menuconfig   # rootfs：写回 conf/t0soc/buildroot_initramfs_rv64imafdc_config
make buildroot_busybox-menuconfig     # busybox：保存在 work/t0soc/busybox.config.saved，后续构建自动恢复
make uboot-menuconfig                 # U-Boot：写回 conf/t0soc/uboot_rv64imafdc_<BOOT_MODE>_config
```

配置文件的更新后需要重新构建对应产物：

| 修改内容 | 需要重新执行 | 之后 |
| --- | --- | --- |
| 内核 / rootfs | `make bootimages` | 替换 SD 卡上的文件 |
| U-Boot | `make freeloader` | 重新烧写 freeloader |
| 设备树（`conf/t0soc/*.dts`、`*.dtsi`、`nuclei-t0-pinfunc.h`） | `make bootimages`（U-Boot 侧也要同步时再 `make freeloader`） | 替换 SD 卡上的 `kernel.dtb`；freeloader 有变化时重烧 |

### 2.6 设备树预处理

设备树先经 C 预处理器，再由 `dtc` 编译：

```make
DTS_DEFINES += -I$(confdir) -I$(linux_srcdir)/include
$(target_gcc) -E -nostdinc -undef -x assembler-with-cpp $(DTS_DEFINES) $(platform_dts) -o $(platform_preproc_dts)
dtc -O dtb -o $(platform_dtb) $(platform_preproc_dts)
```

- 预处理结果：`work/t0soc/nuclei_t0soc_evb_rv64imafdc.dts.preprocessed`（调试 dts 时可直接看该文件）；
- 监听的依赖：`conf/t0soc/*.dtsi`、`conf/t0soc/*.h`。

### 2.7 initramfs / SD 镜像生成细节

1. Buildroot 生成 `rootfs.tar`，解包到 `work/t0soc/buildroot_initramfs_sysroot`（排除 `./dev`、`./usr/share/locale`）；
2. `bash conf/t0soc/preramfs.sh conf/t0soc <sysroot> copyfiles.txt`：把 `copyfiles.txt`
   中列出的文件拷进 sysroot（格式 `源 目标目录`，例如 `S03net etc/init.d/`）；
3. `linux/usr/gen_initramfs.sh -o work/t0soc/initramfs.cpio.gz conf/t0soc/initramfs.txt <sysroot>`；
4. `lz4 -9 -l initramfs.cpio.gz` + `mkimage -A riscv -T ramdisk -C lz4 -n Initrd` → `boot/uInitrd.lz4`；
5. 内核：`lz4 -9 Image` + `mkimage -A riscv -O linux -T kernel -C lz4 -a 0x00400000 -e 0x00400000 -n Linux` → `boot/uImage.lz4`；
6. 脚本：`mkimage -A riscv -T script -O linux -C none -a 0 -e 0 -n bootscript -d conf/t0soc/uboot.cmd boot/boot.scr`；
7. 最后 `zip` 打包成 `work/t0soc/boot.zip`。

### 2.8 `work/t0soc/` 主要产物

| 路径 | 说明 |
| --- | --- |
| `freeloader/freeloader.elf` | 一级 loader（烧到 NOR flash） |
| `boot/boot.scr`、`uImage.lz4`、`uInitrd.lz4`、`kernel.dtb` | SD 卡启动文件 |
| `boot.zip` | 上面四个文件的压缩包 |
| `linux/` | Linux 内核构建目录（`vmlinux`、`arch/riscv/boot/Image`） |
| `u-boot/u-boot.bin` | U-Boot 镜像（嵌入 freeloader） |
| `opensbi/platform/generic/firmware/fw_jump.bin` | OpenSBI（嵌入 freeloader） |
| `opensbi/.../fw_payload.elf` | `opensbi_payload` 目标产物 |
| `nuclei_t0soc_evb_rv64imafdc.dtb` / `.dts.preprocessed` | 平台 DTB 与预处理后的 DTS |
| `buildroot_initramfs/` | Buildroot 输出（`host/` 为交叉工具链） |
| `buildroot_initramfs_sysroot/` | rootfs 目录树 |
| `initramfs.cpio.gz`（及 `.lz4`） | initramfs 镜像 |
| `vmlinux_payload.bin` | 内核 + 内置 initramfs（`opensbi_payload` 用） |

### 2.9 增量构建注意

- 内核目标带 `FORCE`，每次 `make` 都会进入 kbuild；kbuild 自身会判断是否需要重编；
- Buildroot 的 `.config` 只有在与 `conf/t0soc/buildroot_initramfs_rv64imafdc_config` 不同时才刷新，避免覆盖 `menuconfig` 结果；
- `buildroot_busybox-menuconfig` 的配置保存在 `work/t0soc/busybox.config.saved`，若 buildroot 把 busybox 配置还原成自带默认值，构建时会自动恢复；
- `CLUSTER_ID` 变化时 Makefile 会用 `sed` 改写 `conf/t0soc/freeloader.mk` 里的 `FLASH_BASE`，并触发 freeloader 重新链接。

---

## 3. 启动流程

以从 flash xip2 启动 Linux 为例（boot mode 拨码选择 flash2）：

```text
N300 BootROM
  └─ 根据启动模式（flash xip2）从 NOR flash 加载 N300 镜像
     └─ N300 镜像：配置时钟、初始化 DDR、配置 cluster1/cluster2 启动地址并释放
        ├─ cluster1 启动地址 0xfb8180000   （CLUSTER_ID=1）
        └─ cluster2 启动地址 0xfb8080000   （CLUSTER_ID=2）
           └─ 各 cluster 从自己的启动地址执行 freeloader（NOR flash）
                 ├─ 使能 I/D cache
                 ├─ 从 NOR flash 拷到 DDR（DDR_BASE = 0x0）：
                 │    OpenSBI -> 0x0000_0000
                 │    U-Boot  -> 0x0020_0000
                 │    DTB     -> 0x0800_0000
                 └─ 跳转 OpenSBI
                    └─ OpenSBI v1.3（fw_jump）跳转 U-Boot @ 0x0020_0000，a1 = DTB
                       └─ U-Boot 2024.01 执行 SD 卡中的 boot.scr：
                            fatload ./uImage.lz4    -> 0x03000000
                            fatload ./uInitrd.lz4   -> 0x08300000
                            fatload ./kernel.dtb    -> 0x08000000（存在才加载）
                            bootm 0x03000000 0x08300000 0x08000000
                          └─ Linux 6.6 Image 加载/入口 0x00400000
                             cmdline：earlycon=sbi console=ttyNUC0 clk_ignore_unused
                             rootfs ：initramfs（busybox + buildroot sysroot）
```

### 3.1 DDR 布局

| 地址 | 内容 | 说明 |
| --- | --- | --- |
| `0x0000_0000` | OpenSBI | freeloader 从 NOR flash 拷入 |
| `0x0020_0000` | U-Boot | freeloader 拷入；U-Boot 的 `CONFIG_TEXT_BASE` 也是 `0x200000` |
| `0x0101_0000` | boot flag / SMP flag / reboot 计数 | freeloader.S 定义 |
| `0x0300_0000` | `uImage.lz4` | U-Boot `fatload` 目标 |
| `0x0040_0000` | 解压后的内核 Image | `mkimage -a/-e 0x00400000` |
| `0x0800_0000` | DTB | freeloader 拷入 + U-Boot `fatload ./kernel.dtb` |
| `0x0810_0000` | 临时缓存区 | freeloader.S 定义 |
| `0x0830_0000` | `uInitrd.lz4` | U-Boot `fatload` 目标 |
| `0x7E00_0000` | 保留区（rpmsg / syscache NC 区，2MB） | `reserved-memory` 与 OpenSBI 配置 |

### 3.2 NOR flash 布局（约）

OpenOCD 的 flash bank 基址为 `0xb8000000`（N300 视角，对应 cluster 视角的
`0xfb8000000`），`FLASH_SIZE` 默认 8M（`conf/t0soc/freeloader.mk`）：

| 偏移 | 内容 | 说明 |
| --- | --- | --- |
| `0x000000` | N300 镜像（`docs/t0_core0_boot.elf` 参考） | BootROM 按启动模式加载 |
| `0x080000` | cluster2 freeloader | `CLUSTER_ID=2` 时的 `FLASH_BASE = 0xfb8080000` |
| `0x180000` | cluster1 freeloader | `CLUSTER_ID=1` 时的 `FLASH_BASE = 0xfb8180000` |

### 3.3 启动参数

内核 cmdline 来自设备树的 `/chosen/bootargs`
（`conf/t0soc/nuclei_t0soc_evb.dts`）：

```
bootargs = "earlycon=sbi console=ttyNUC0 clk_ignore_unused";
stdout-path = "serial0";
```

---

## 4. SPL

当前 T0 Linux SDK **没有使用 SPL**：仓库中没有 SPL 的配置和产物，U-Boot 只有
单一运行阶段（`CONFIG_RISCV_SMODE=y`，`CONFIG_TEXT_BASE=0x200000`）。

如果需要 SPL，可以参考 GitHub 上 Nuclei Linux SDK 的 `dev_nuclei_6.6_v3_spl_fit` 分支
（<https://github.com/Nuclei-Software/nuclei-linux-sdk/tree/dev_nuclei_6.6_v3_spl_fit>）：
该分支使用 **U-Boot SPL**（配合 FIT 镜像）启动，由 SPL 完成基础初始化并加载后续的
OpenSBI / U-Boot。当前的 T0 Linux SDK 没有采用这种方式，需要 SPL 时可以参考该分支的实现。

当前 SDK 中一级引导的角色由下列两部分承担，详见第 3 章和快速上手 4.1 节：

1. **N300 镜像**（`docs/t0_core0_boot.elf`，由裸机 SDK 编译）：上电后由 N300 BootROM
   按启动模式加载，负责配置时钟、初始化 DDR、配置 cluster1/cluster2 启动地址并释放；
2. **freeloader**（本 SDK 的 `freeloader/`）：运行在 NOR flash 中，负责使能 cache、
   把 OpenSBI / U-Boot / DTB 搬到 DDR 并跳转 OpenSBI。

---

## 5. U-Boot

- 版本：U-Boot 2024.01；运行在 S 模式（`CONFIG_RISCV_SMODE=y`）；
- 板级代码：`u-boot/board/nuclei/generic/generic.c`，`CONFIG_TARGET_NUCLEI_GENERIC_SOC=y`；
- defconfig：`conf/t0soc/uboot_rv64imafdc_sd_config`（SD 卡启动）/
  `uboot_rv64imafdc_flash_config`（flash 启动，目前暂不支持）。

关键配置项（SD 卡版）：

| 配置 | 值 | 说明 |
| --- | --- | --- |
| `CONFIG_TEXT_BASE` | `0x200000` | U-Boot 运行地址（freeloader 搬到此处） |
| `CONFIG_SYS_LOAD_ADDR` | `0x200000` | |
| `CONFIG_BOOTCOMMAND` | `run distro_bootcmd` | 由 `boot.scr` 决定实际加载流程 |
| `CONFIG_BOOTDELAY` | `5` | |
| `CONFIG_FIT` / `CONFIG_DISTRO_DEFAULTS` | `y` | |
| `CONFIG_MMC_NUCLEI` | `y` | SD 卡控制器 |
| `CONFIG_DM_MTD` + `CONFIG_SPI_FLASH_*` | `y` | NOR flash（SPI-NOR） |
| `CONFIG_CMD_SF` / `CONFIG_CMD_MTD` / `CONFIG_CMD_MTDPARTS` | `y` | flash 操作命令 |
| `CONFIG_FAT_WRITE` | `y` | 可写 FAT（SD 卡） |
| `# CONFIG_NET is not set` | — | U-Boot 不带网络协议栈 |
| `# CONFIG_EFI_LOADER is not set` | — | |

### 5.1 构建

```make
uboot_bin: $(uboot_wrkdir)/.config $(platform_dtb)
    $(MAKE) -C u-boot O=work/t0soc/u-boot CROSS_COMPILE=... EXT_DTB=$(platform_dtb) all
```

- `.config` 来自 `conf/t0soc/uboot_rv64imafdc_<BOOT_MODE>_config`；
- 用 `EXT_DTB` 把平台 DTB 作为 U-Boot 自己的控制设备树；
- 产物 `work/t0soc/u-boot/u-boot.bin` 被嵌入 freeloader（`.ubootpayload`），
  由 freeloader 搬到 DDR `0x200000` 运行；
- 修改 U-Boot 配置后需 `make freeloader` 并重新烧写 NOR flash。

### 5.2 boot.scr 与加载流程

`conf/t0soc/uboot.cmd` 被 `mkimage -T script` 打包成 `boot.scr`：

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

- 加载地址：kernel `0x3000000`、initrd `0x8300000`、dtb `0x8000000`；
- `kernel.dtb` 可选：没有时 U-Boot 使用 freeloader 镜像中的 DTB；
- `conf/t0soc/uboot_ubuntu.cmd` 是不带 initrd 的版本（`bootm 0x3000000 - 0x8000000`），用于 Ubuntu rootfs 场景。

### 5.3 flash 启动配置（暂不支持）

`uboot_rv64imafdc_flash_config` 中 `CONFIG_BOOTCOMMAND="bootm 0x3000000 0x8300000 0x8000000"`，
内核和 initrd 也嵌入 freeloader（`make freeloader BOOT_MODE=flash` 需要更大的 flash）。
该模式目前暂不支持，仅作参考。

---

## 6. OpenSBI

- 版本：OpenSBI v1.3（`opensbi/`）；
- 构建参数：`PLATFORM=generic FW_TEXT_START=0x00000000`
  （`FW_TEXT_START` 定义在 `conf/t0soc/build.mk`），`PLATFORM_RISCV_ISA/ABI/XLEN`
  跟随 `CORE`；
- 产物：`work/t0soc/opensbi/platform/generic/firmware/fw_jump.bin`
  （`fw_jump`：跳到下一级 U-Boot，`Next Address = 0x200000`，`a1 = DTB`）；
- `make opensbi_payload` 生成的 `fw_payload.elf`（OpenSBI + 内核 + DTB 合一，内核带内置 initramfs）：
  这种方式由 OpenSBI 直接加载内核运行，不需要 U-Boot；可用 `make upload_sbipayload`
  通过 JTAG 直接加载到 DDR。

### 6.1 平台代码

构建时会把 `conf/t0soc/opensbi/` 下的文件拷进 `opensbi/platform/generic/nuclei/`
（`customsoc.c` 匹配 `nuclei,t0soc` / `nuclei,customsoc`）：

**early_init**

- `clint_offset_quirk = 0x1000`（CLINT 地址不是 0x10000 对齐）；
- 把 mtime 时钟切到 `aond_sys_clk` 1MHz：写 `0xf9c100000 + 0x104/0x108/0x110`（1 / 19 / 2）。

**final_init**（cold boot）

- **syscache**：读 `0xf9c490000 + 0xd8`（way enable），若 `< 65535` 表示有 syscache：
  - 把 `0x7E000000` 起 2MB 配为非缓存区（`+0x608 = 0xffe00000`、`+0x408 = 0x7E000005`）；
  - 使能 syscache（`+0x10` bit0）；
- 使能 cluster1/cluster2 的 req sysrst（`0xf9c100000 + 0xc80` bit12、bit13）；
- 配置 `mattri0` 让 `0xf80000000` 起的 SoC 地址空间作为 device（避免地址空洞）；
- 若 `mcfg_info.tee`（CSR `0xfc2`）置位，则配置 spmp 让 U 模式可访问全部区域；
- 把 `0x7E000000` 起 2MB 配为不可缓存（`mattri1`）。

---

## 7. Linux Kernel

- 版本：Linux 6.6.143（`linux/`）；
- defconfig：`conf/t0soc/linux_rv64imafdc_defconfig`；
- 构建：`make linux`（`O=work/t0soc/linux ARCH=riscv CROSS_COMPILE=... vmlinux Image`）；
- 产物：`work/t0soc/linux/arch/riscv/boot/Image`、`work/t0soc/linux/vmlinux`。

### 7.1 设备树与启动参数

- DTS：`conf/t0soc/nuclei_t0soc_evb.dts` + `conf/t0soc/nuclei_t0soc.dtsi`（+ pinmux 头文件 `nuclei-t0-pinfunc.h`）；
- 编译结果：`work/t0soc/nuclei_t0soc_evb_rv64imafdc.dtb` 与 `work/t0soc/boot/kernel.dtb`，
  在当前 SDK 中两者内容完全一样：
  - `kernel.dtb` 原本设计是给内核用的（放在 SD 卡里）；
  - `nuclei_t0soc_evb_rv64imafdc.dtb` 嵌在 freeloader 镜像中，供 OpenSBI 和 U-Boot 使用；
    SD 卡里没有 `kernel.dtb` 时，内核就直接用这个 DTB；
- DTB 不只给 U-Boot 用，OpenSBI 也会使用它（启动时由上一级通过 `a1` 传入）；
- 内核命令行：来自 `/chosen/bootargs` = `earlycon=sbi console=ttyNUC0 clk_ignore_unused`；
- 默认主机名：`CONFIG_DEFAULT_HOSTNAME="nucleisys"`。

> 注意：`nuclei_t0soc_evb_rv64imafdc.dtb` 在 freeloader 中烧写在 flash 上，而 `kernel.dtb`
> 放在 SD 卡上。如果两者用的是同一份 dts，建议 SD 卡中**不要**放 `kernel.dtb`：否则修改 dts 后
> `make freeloader` 重新编译并烧录 freeloader、但 SD 卡里的 `kernel.dtb` 没有同步更新时，
> 内核仍会使用 SD 卡上的旧 DTB，更新的 dts 在内核中不会生效。

### 7.2 主要配置项

| 功能 | 配置项 | DT compatible |
| --- | --- | --- |
| 时钟 / 复位 | `CONFIG_COMMON_CLK_NUCLEI` | `nuclei,ccu` |
| Pinmux | `CONFIG_PINCTRL_NUCLEI_T0` | `nuclei,iomuxc` |
| GPIO | `CONFIG_GPIO_NUCLEI` | `nuclei,gpio` |
| 串口 | `CONFIG_SERIAL_NUCLEI` / `CONFIG_SERIAL_NUCLEI_CONSOLE` | `nuclei,uart0` |
| SPI | `CONFIG_SPI_NUCLEI`（+ `SPI_SPIDEV`） | `nuclei,spi` |
| I2C | `CONFIG_I2C_NUCLEI`（+ `I2C_CHARDEV`） | `nuclei,i2c` |
| SD/MMC | `CONFIG_MMC_NUCLEI` | `nuclei,mmc` |
| DMA | `CONFIG_NUCLEI_DMA` | `nuclei,dmac` |
| 以太网 | `CONFIG_NUCLEI_XEC` | `nuclei,xec` |
| CAN-FD | `CONFIG_CAN_NUCLEI_CANFD` / `CONFIG_CAN_NUCLEI_CANFD_PLATFORM` | `nuclei,n_canfd` |
| PWM | `CONFIG_PWM_NUCLEI_ADVTIMER` | `nuclei,advtimer-pwm` |
| SAI（音频） | `CONFIG_SND_SOC_NUCLEI_SAI` | `nuclei,sai-v1` |
| 核间通信 | `CONFIG_NUCLEI_IDU` / `CONFIG_RPMSG_NUCLEI` | `nuclei,idu` / `nuclei,rpmsg` |
| 显示（DRM） | `CONFIG_DRM_NUCLEI`（默认未开启） | `nuclei,display` |

其它常用：`CONFIG_SMP=y`、`CONFIG_DEBUG_FS=y`、`CONFIG_PRINTK_TIME=y`、
`CONFIG_OF_OVERLAY=y`、`CONFIG_MTD_SPI_NOR=y`、`CONFIG_SERIAL_EARLYCON_RISCV_SBI=y`。

> 默认 defconfig 未开启 `CONFIG_KALLSYMS`、`CONFIG_FTRACE`、`CONFIG_MAGIC_SYSRQ` 等
> 调试项，需要时请先通过 `make linux-menuconfig` 打开。

### 7.3 修改内核

1. `make linux-menuconfig` 修改配置（退出后写回 defconfig）；
2. 修改源码（`linux/drivers/...` 等）；
3. `make bootimages` 重新生成 `uImage.lz4`（和 `uInitrd.lz4`，如 rootfs 有改动）；
4. 拷到 SD 卡后重新上电。

---

## 8. 根文件系统

当前 rootfs 是基于 Buildroot 生成的 **initramfs**（加载到内存，重启后改动丢失）。

### 8.1 Buildroot 配置要点

`conf/t0soc/buildroot_initramfs_rv64imafdc_config`：

| 配置 | 值 | 说明 |
| --- | --- | --- |
| `BR2_TOOLCHAIN_EXTERNAL_URL` | `.../nuclei_riscv_glibc_prebuilt_linux64_2026.11.tar.bz2` | Nuclei 预编译 glibc 工具链（GCC 14.2.1） |
| `BR2_TARGET_GENERIC_HOSTNAME` | `nucleisys` | 主机名 |
| `BR2_TARGET_GENERIC_ISSUE` | `Welcome to Nuclei System Technology` | 登录提示 |
| `BR2_TARGET_GENERIC_ROOT_PASSWD` | `nuclei` | root 密码 |
| `BR2_SYSTEM_BIN_SH_BASH` | `y` | 默认 shell 为 bash |
| `BR2_SYSTEM_DHCP` | `eth0` | DHCP 网口 |
| `BR2_ROOTFS_DEVICE_CREATION_DYNAMIC_MDEV` | `y` | 动态设备节点（mdev） |

内置软件包（部分）：`busybox`、`alsa-utils`（amixer/aplay/speaker-test）、`strace`、
`stress`、`stress-ng`、`duma`、`memstat`、`cache-calibrator`、`dosfstools`、`f2fs-tools`、
`mmc-utils`、`mtd`（mtd_debug/flash_erase 等）、`minicom`、`haveged`、`can-utils`、
`ethtool`、`iperf`、`iperf3`、`iproute2`。

### 8.2 生成流程

```text
buildroot_initramfs_rv64imafdc_config
  → buildroot 构建 → work/t0soc/buildroot_initramfs/images/rootfs.tar
  → 解包到 work/t0soc/buildroot_initramfs_sysroot
  → preramfs.sh 按 conf/t0soc/copyfiles.txt 拷贝文件
       （默认：S03net → etc/init.d/）
  → linux/usr/gen_initramfs.sh -o work/t0soc/initramfs.cpio.gz \
       conf/t0soc/initramfs.txt work/t0soc/buildroot_initramfs_sysroot
  → lz4 -9 -l + mkimage → work/t0soc/boot/uInitrd.lz4
```

`conf/t0soc/initramfs.txt` 决定 cpio 的基本结构：

```
dir /dev 755 0 0
nod /dev/console 644 0 0 c 5 1
nod /dev/null 644 0 0 c 1 3
slink /init /bin/busybox 755 0 0
```

### 8.3 启动与初始化

- `/etc/inittab`：挂载 proc/sys/tmp 等、执行 `/etc/init.d/rcS`、在 `console` 上起
  `getty -L console 0 vt100`；
- `/etc/init.d/rcS` 依次运行：`S01seedrng`、`S01syslogd`、`S02klogd`、`S02sysctl`、
  `S03net`、`S10mdev`、`S21haveged`、`S50crond`；
- `S03net`：拉起 `lo`，若存在 `eth0` / `eth1` 则分别执行 `udhcpc -i ethX -b -R &`；
- 登录：用户 `root`，密码 `nuclei`；控制台设备 `ttyNUC0`（115200 8N1）；
- 根文件系统没有 `/lib/modules`，所有驱动都是内建的；
- SD 卡不会自动挂载（`etc/fstab` 只挂 `/proc`、`/dev/pts`、`/sys`、`/tmp`、`/run`、`/dev/shm`），
  需要时手动 `mount /dev/mmcblk0p1 /mnt`。

### 8.4 往 rootfs 里加文件

- 简单文件：放到 `conf/t0soc/` 下，在 `conf/t0soc/copyfiles.txt` 加一行
  `文件名 目标目录`（如 `hello usr/bin`），`make bootimages`；
- 软件包：`make buildroot_initramfs-menuconfig` 里勾选（配置写回
  `conf/t0soc/buildroot_initramfs_rv64imafdc_config`），再 `make bootimages`。

---

## 9. 外设驱动

驱动源码与设备树节点主要在 `linux/drivers/*/nuclei*`、`linux/drivers/gpu/drm/nuclei`、
`linux/sound/soc/nuclei`；设备树节点见 `conf/t0soc/nuclei_t0soc.dtsi`，板级使能/引脚复用见
`conf/t0soc/nuclei_t0soc_evb.dts` 和 `nuclei-t0-pinfunc.h`。

| 外设 | 驱动源码 | DT compatible | Kconfig | 使用文档 |
| --- | --- | --- | --- | --- |
| 时钟/复位 | `drivers/clk/nuclei/` | `nuclei,ccu` | `COMMON_CLK_NUCLEI` | [clk_reset_driver_user_guide.md](clk_reset_driver_user_guide.md) |
| Pinmux | `drivers/pinctrl/nuclei/` | `nuclei,iomuxc` | `PINCTRL_NUCLEI_T0` | [pinctrl_driver_user_guide.md](pinctrl_driver_user_guide.md) |
| GPIO | `drivers/gpio/gpio-nuclei.c` | `nuclei,gpio` | `GPIO_NUCLEI` | — |
| UART | `drivers/tty/serial/nuclei_uart.c` | `nuclei,uart0` | `SERIAL_NUCLEI` | — |
| SPI | `drivers/spi/spi-nuclei.c` | `nuclei,spi` | `SPI_NUCLEI` | — |
| I2C | `drivers/i2c/busses/i2c-nuclei.c` | `nuclei,i2c` | `I2C_NUCLEI` | — |
| SD/MMC | `drivers/mmc/host/nuclei-mmc.c` | `nuclei,mmc` | `MMC_NUCLEI` | — |
| DMA | `drivers/dma/nuclei-dma.c` | `nuclei,dmac` | `NUCLEI_DMA` | [dma_driver_user_guide.md](dma_driver_user_guide.md) |
| 以太网 | `drivers/net/ethernet/nuclei/xec.c` | `nuclei,xec` | `NUCLEI_XEC` | [xec_driver_user_guide.md](xec_driver_user_guide.md) |
| CAN-FD | `drivers/net/can/nuclei_canfd/` | `nuclei,n_canfd` | `CAN_NUCLEI_CANFD` / `CAN_NUCLEI_CANFD_PLATFORM` | [canfd_driver_user_guide.md](canfd_driver_user_guide.md) |
| PWM | `drivers/pwm/pwm-nuclei-advtimer.c` | `nuclei,advtimer-pwm` | `PWM_NUCLEI_ADVTIMER` | [pwm_advtimer_driver_user_guide.md](pwm_advtimer_driver_user_guide.md) |
| SAI（音频） | `sound/soc/nuclei/` | `nuclei,sai-v1` | `SND_SOC_NUCLEI_SAI` | [sai_driver_user_guide.md](sai_driver_user_guide.md) |
| 邮箱 / RPMsg | `drivers/mailbox/nuclei-idu.c`、`drivers/rpmsg/nuclei_rpmsg.c` | `nuclei,idu` / `nuclei,rpmsg` | `NUCLEI_IDU` / `RPMSG_NUCLEI` | — |
| 显示（DRM） | `drivers/gpu/drm/nuclei/` | `nuclei,display` | `DRM_NUCLEI`（默认未开启） | — |

`docs/` 下还提供了部分测试脚本：`dma_mem2mem_test.sh`（DMA mem2mem / dmatest）、
`spi_nor_rw_test.sh` / `norflash_rw_test.sh`（SPI NOR 读写）等。

---

## 10. 开发调试

### 10.1 JTAG / OpenOCD / gdb

| 配置 | 目标 |
| --- | --- |
| `conf/t0soc/openocd_t0_core0.cfg` | N300（core0），烧写 N300 镜像 |
| `conf/t0soc/openocd_t0_cluster1.cfg` | cluster1（含 flash bank `0xfb8000000`） |
| `conf/t0soc/openocd_t0_cluster2.cfg` | cluster2 |

Makefile 的烧写/调试目标使用 `conf/t0soc/openocd.cfg`，先按目标拷一份（例如
`cp conf/t0soc/openocd_t0_core0.cfg conf/t0soc/openocd.cfg`），然后：

```bash
make run_openocd            # 启动 OpenOCD（gdb server）
make upload_freeloader      # gdb + OpenOCD 烧写 freeloader
make debug_freeloader       # 连接 gdb 并加载 Linux/OpenSBI/U-Boot 符号
make opensbi_payload        # 生成 fw_payload.elf（OpenSBI+kernel+DTB）
make upload_sbipayload      # JTAG 直接加载 fw_payload.elf 到 DDR 调试
make debug_sbipayload       # 调试 fw_payload.elf
```

`GDBREMOTE` 可覆盖 gdb 远端连接（例如 `GDBREMOTE=192.168.43.199:3333`）。

烧写失败或校验不通过时，可先在 gdb 里擦除扇区再烧：

```
(gdb) monitor flash                      # 查看所有子命令帮助
(gdb) monitor flash info 0               # 查看 bank / 扇区信息（每扇区 64KB）
(gdb) monitor flash erase_sector 0 24 25 # 擦除扇区 24、25（示例）
```

### 10.2 串口

- `ttyNUC0`，115200 8N1，无流控；
- 底板的 Type-C 口同时提供 5V 供电、JTAG 和串口（JTAG 调试器自带串口）。

### 10.3 内核日志与调试手段

- `dmesg` / `cat /proc/sys/kernel/printk`；默认 `CONFIG_PRINTK_TIME=y`；
- `/sys/kernel/debug/`（`CONFIG_DEBUG_FS=y`），例如 dmaengine 的
  `/sys/kernel/debug/dmaengine`；
- 驱动自带调试项：`CONFIG_I2C_DEBUG_CORE/ALGO/BUS`、`CONFIG_MMC_DEBUG`、
  `CONFIG_DMADEVICES_DEBUG` / `CONFIG_DMADEVICES_VDEBUG`；
- 默认未开启 `CONFIG_KALLSYMS`、`CONFIG_FTRACE`、`CONFIG_MAGIC_SYSRQ`，
  需要栈回溯/动态调试/sysrq 时先在 `make linux-menuconfig` 中打开；
- rootfs 里带有 `strace`、`duma`、`memstat`、`stress-ng`、`iperf3`、`ethtool`、
  `can-utils`、`mmc-utils`、`mtd-utils`、`minicom` 等工具。

### 10.4 设备树与启动问题排查

- 预处理后的 DTS：`work/t0soc/nuclei_t0soc_evb_rv64imafdc.dts.preprocessed`；
- U-Boot 阶段可串口打断自动启动（`Hit any key to stop autoboot`），用 `printenv`、
  `fatload`、`md`、`bootm` 等命令手动加载验证；
- 启动失败时先确认：boot mode 拨码（flash2）、`freeloader` 是否已烧写、N300 镜像是否在 flash、
  SD 卡上四个文件是否齐全。
