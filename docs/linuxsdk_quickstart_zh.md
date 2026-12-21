# Nuclei T0 Linux SDK 快速上手

本文是 Nuclei T0 Linux SDK 的快速上手文档：开发板介绍、环境搭建、镜像构建、
镜像烧写与启动、Linux App 的编译与运行。

更完整的架构、配置文件和启动日志请参考 [`README.md`](../README.md)；硬件细节
（启动模式引脚、DDR 映射、pinmux 等）请参考
[Nuclei T0 Ecosystem Chip 文档](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html)。

英文版本见 [`linuxsdk_quickstart_en.md`](linuxsdk_quickstart_en.md)。

## 目录

1. [开发板介绍](#1-开发板介绍)
2. [环境搭建](#2-环境搭建)
3. [镜像构建](#3-镜像构建)
4. [镜像烧写与启动](#4-镜像烧写与启动)
5. [Linux App 编译与运行](#5-linux-app-编译与运行)

---

## 1. 开发板介绍

T0 EVB 由**核心板**和**底板**两块板组成，核心板通过板对板连接器插在底板上。

![T0 EVB 开发板](images/T0_EVB.png)

### 1.1 核心板

| 器件 | 说明 |
| --- | --- |
| T0 SoC | 主芯片 |
| LPDDR4 | 内存 |
| SD 卡座 | micro SD 卡，用于放置启动镜像（见 4.2 节） |
| eMMC | 位于核心板背面 |
| Type-C 5V 供电口 | 5V 电源输入（插在底板上时无需连接） |
| JTAG 调试口 | 用于烧写 freeloader 与调试，JTAG 调试器自带串口（见 4.1 节，插在底板上，并且使用底板5V供电时无需连接） |
| USB 接口 | USB 接口 |
| boot mode pin | 启动模式选择引脚，上电前按需设置（见 4.3 节） |
| 电源管理芯片 | 板上电源管理（PMIC） |

> 核心板插在底板上使用时，不需要再接电源和 JTAG：5V 供电、JTAG 与串口都由底板的
> Type-C 口提供（见 1.2、2.4 节）；若底板 power pin 选择 12V 供电，则可以使用核心板的 JTAG 口。

### 1.2 底板

| 接口 / 器件 | 说明 |
| --- | --- |
| 以太网口 | RJ45 网口 |
| LCD RGB 接口 | 显示输出 |
| USB Type-A | USB 接口 |
| Type-C | 5V 供电，同时用作 JTAG 与串口（见 2.4 节） |
| DC 电源座 | 外部电源输入 |
| power pin | 供电选择：12V（DC 电源座）或 5V（Type-C）；使用 12V 供电时可用核心板的 JTAG 口 |
| 按键 / LED | 复位按键、状态指示灯 |
| 排针 / 排母 | 扩展与调试接口（GPIO、串口等） |

---

## 2. 环境搭建

### 2.1 主机环境

| 项目 | 要求 |
| --- | --- |
| 主机系统 | Ubuntu 20.04 x86_64（推荐） |
| Nuclei OpenOCD | 预编译版本，建议 >= 2025.10，需在 `PATH` 中 |
| 其它 | `lz4`、`zip`、`mtools` 等（由下面的依赖清单安装） |

安装编译依赖：

```bash
sudo xargs apt-get install -y < .github/apt.txt
sudo pip3 install -r .github/pipreq.txt
```

安装（解压）Nuclei OpenOCD 并加入 `PATH`：

```bash
export PATH=/path/to/openocd/bin:$PATH
openocd --version
```

### 2.2 RISC-V 交叉工具链

**不需要手动安装**。buildroot 配置
（`conf/t0soc/buildroot_initramfs_rv64imafdc_config`）里已经指定了 Nuclei 预编译的
glibc 工具链：

```
BR2_TOOLCHAIN_EXTERNAL_URL=".../nuclei_riscv_glibc_prebuilt_linux64_2026.11.tar.bz2"
```

首次构建时 buildroot 会自动下载并安装到工作目录：

```
work/t0soc/buildroot_initramfs/host/bin/riscv64-unknown-linux-gnu-gcc     （GCC 14.2.1）
work/t0soc/buildroot_initramfs/host/riscv64-buildroot-linux-gnu/sysroot   （sysroot）
```

freeloader、OpenSBI、U-Boot、Linux 以及用户态 App 都用这同一套工具链，保证一致。

### 2.3 获取源码

```bash
git clone -b main https://github.com/Nuclei-Software/nuclei-t0-linuxsdk
cd nuclei-t0-linuxsdk
git submodule update --recursive --init
# 网络不好时可用：
git submodule update --recursive --init --depth=1
```

### 2.4 串口终端

用 USB 线把底板的 Type-C 口接到主机（Type-C 同时提供 5V 供电、JTAG 和串口；
JTAG 调试器自带串口，不需要额外的 USB 转串口线），按 **115200 8N1、无流控**
打开终端，例如：

```bash
minicom -D /dev/ttyUSB0 -b 115200
```

> 如果主机上没有出现串口设备（如 `/dev/ttyUSB0`），把 Type-C 插头翻转 180° 重新插入再试。

---

## 3. 镜像构建

### 3.1 常用构建选项

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `SOC` | `t0soc` | SoC，保持默认即可 |
| `BOARD` | `nuclei_t0soc_evb` | 板级配置 |
| `CORE` | `ux900fd` | RISC-V 核（`rv64imafdc` / `lp64d`） |
| `CLUSTER_ID` | `1` | 运行域：`1` = cluster1，`2` = cluster2 |
| `BOOT_MODE` | `sd` | `sd`：flash 放 loader，SD 卡放 kernel/rootfs；`flash`：全部放 NOR flash（目前暂不支持 flash 模式） |

`make help` 会打印当前配置和所有支持的目标。

### 3.2 构建命令

```bash
make freeloader     # 生成一级 loader -> work/t0soc/freeloader/freeloader.elf
make bootimages     # 生成 SD 卡启动镜像 -> work/t0soc/boot/ 以及 boot.zip
```

首次构建会先下载/安装工具链，再编译 buildroot、OpenSBI、U-Boot 和 Linux，
耗时较长，属正常现象。

切换到 cluster2：

```bash
make freeloader CLUSTER_ID=2
```

`CLUSTER_ID=2` 会把 `conf/t0soc/freeloader.mk` 里的 `FLASH_BASE` 改成
`0xfb8080000`（cluster2 启动地址）；`CLUSTER_ID=1` 改回 `0xfb8180000`。
此改动只影响 freeloader，kernel 不需要重建。

### 3.3 构建产物

| 文件 | 用途 |
| --- | --- |
| `work/t0soc/freeloader/freeloader.elf` | 一级 loader，通过 JTAG 烧进板载 NOR flash |
| `work/t0soc/boot/boot.scr` | U-Boot 脚本，由 `conf/t0soc/uboot.cmd` 生成 |
| `work/t0soc/boot/uImage.lz4` | LZ4 压缩的 Linux 内核镜像 |
| `work/t0soc/boot/uInitrd.lz4` | LZ4 压缩的 initramfs（busybox rootfs） |
| `work/t0soc/boot/kernel.dtb` | Linux 设备树 |
| `work/t0soc/boot.zip` | 上面四个 SD 卡文件的压缩包 |

### 3.4 修改配置

```bash
make linux-menuconfig                 # 内核配置，退出后写回 conf/t0soc/
make buildroot_initramfs-menuconfig   # rootfs 软件包，退出后写回 conf/t0soc/
make buildroot_busybox-menuconfig     # busybox 配置
make uboot-menuconfig                 # U-Boot 配置
```

改完之后要重建什么：

| 修改内容 | 需要重新执行 | 之后 |
| --- | --- | --- |
| 内核 / rootfs 配置 | `make bootimages` | 用新生成的文件替换 SD 卡上的旧文件 |
| U-Boot 配置（`uboot-menuconfig`） | `make freeloader` | 重新烧写 freeloader |
| 设备树（`conf/t0soc/*.dts`、`*.dtsi`） | `make bootimages`（U-Boot 侧需要同步时再加 `make freeloader`） | 替换 SD 卡上的 `kernel.dtb`；freeloader 有变化时再重烧 |

---

## 4. 镜像烧写与启动

### 4.1 烧写 N300 镜像与 freeloader（JTAG）

上电后从 N300 BootROM 开始启动：BootROM 根据启动模式从对应存储介质加载 N300 镜像，
N300 镜像负责配置时钟、初始化 DDR、配置 cluster1/cluster2 的启动地址并释放这两个 cluster。
因此需要先用 JTAG 烧写 N300 镜像，然后再烧写 cluster 侧运行的 freeloader。

#### 4.1.1 N300 镜像

T0 SoC 的 N300 从 flash xip2 启动的镜像可参考 `docs/t0_core0_boot.elf`（参考镜像，由裸机 SDK 编译产生），
用 JTAG 烧录，OpenOCD 配置使用 `conf/t0soc/openocd_t0_core0.cfg`（目标为 N300 / core0）：

```bash
cp conf/t0soc/openocd_t0_core0.cfg conf/t0soc/openocd.cfg
```

然后用 gdb + OpenOCD 烧写 `docs/t0_core0_boot.elf`（流程与 `make upload_freeloader` 相同：
`monitor reset halt`、`load`、`monitor resume`）。

#### 4.1.2 freeloader（cluster1 / cluster2）

freeloader 需要烧到板载 NOR flash（第一次必须烧，之后每次 `freeloader.elf`
变化都要重烧）。OpenOCD 配置里已经声明了 flash bank：

```
flash bank $_FLASHNAME0 nuspi 0xfb8000000 ...
```

`openocd_t0_cluster1.cfg`、`openocd_t0_cluster2.cfg` 分别对应 cluster1 / cluster2 目标，
Makefile 的烧写目标使用 `conf/t0soc/openocd.cfg`，先按要烧的 cluster 拷一份：

```bash
cp conf/t0soc/openocd_t0_cluster1.cfg conf/t0soc/openocd.cfg   # cluster2 用 openocd_t0_cluster2.cfg
make upload_freeloader
```

`upload_freeloader` 内部用 gdb + OpenOCD 完成
（`monitor reset halt`、`load`、`monitor resume`）。其它相关目标：

```bash
make run_openocd        # 只启动 OpenOCD（gdb server）
```

#### 4.1.3 烧录失败时先擦除

如果烧写失败（或烧完校验不通过），可以先擦除对应扇区再重新烧写。gdb 中 `monitor flash`
（不带参数）可以打印所有 flash 子命令的帮助，常用的有：

- `monitor flash info <bank_id>`：查看 bank 和各扇区信息
- `monitor flash erase_sector <bank_id> <first_sector> [last_sector]`：按扇区擦除
- `monitor flash erase_address ['pad'] ['unlock'] <address> <length>`：按地址范围擦除
- `monitor flash erase_check <bank_id>`：检查擦除是否完成

示例：

```
(gdb) monitor flash info 0
#0 : nuspi at 0xb8000000, size 0x01000000, buswidth 0, chipwidth 0
        #  0: 0x00000000 (0x10000 64kB) not protected
        #  1: 0x00010000 (0x10000 64kB) not protected
        ...
(gdb) monitor flash erase_sector 0 24 25        # 擦除扇区 24、25
```

`monitor flash info <bank_id>` 会列出每个扇区的起始偏移和大小（每扇区 64KB），
根据要擦的地址找到扇区号，再用
`monitor flash erase_sector <bank_id> <first_sector> [last_sector]` 擦除。

例如 cluster1 启动地址 `0xfb8180000` 在 flash 中偏移为 `0x180000`，落在扇区 24、25
（`0x180000 / 0x10000 = 24`），擦除这 2 个扇区：

```
(gdb) monitor flash erase_sector 0 24 25
```

### 4.2 准备 SD 卡

- 单分区，`FAT32`；
- 把 `work/t0soc/boot/` 下的**文件内容**（或解压 `work/t0soc/boot.zip`）放到 SD 卡根目录：

```
boot.scr  uImage.lz4  uInitrd.lz4  kernel.dtb
```

`kernel.dtb` 可选：没有这个文件时，DTB 会使用 freeloader 镜像中的那份
（freeloader 镜像中的 DTB 会被 OpenSBI 和 U-Boot 使用）。

### 4.3 上电启动

1. 插入 SD 卡，接好串口；
2. 设置 boot mode 拨码：当前默认从 flash2 启动 Linux，此时 pin4、pin5 拨向靠近 SD 卡座的一侧，
   pin1、pin2、pin3 拨向远离 SD 卡座的一侧；
3. 上电（启动模式引脚选择 NOR flash 启动）。

上电启动流程（BootROM 行为、启动模式选择等）可参考
[BootROM 文档](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/bootrom/nb.html)。

### 4.4 启动流程

下面以从 flash xip2 启动 Linux 为例（即 4.3 节中 boot mode 拨码选择 flash2）：

```
N300 BootROM
  └─ 根据启动模式（flash xip2）从 NOR flash 加载 N300 镜像
     └─ N300 镜像：配置时钟、初始化 DDR、配置 cluster1/cluster2 启动地址并释放
        ├─ cluster1 启动地址 0xfb8180000   （CLUSTER_ID=1）
        └─ cluster2 启动地址 0xfb8080000   （CLUSTER_ID=2）
           └─ 各 cluster 从自己的启动地址开始执行 freeloader（位于 NOR flash）
                 ├─ 使能 I/D cache
                 ├─ 从 NOR flash 拷贝到 DDR（DDR_BASE = 0x0）：
                 │    OpenSBI -> 0x0000_0000
                 │    U-Boot  -> 0x0020_0000
                 │    DTB     -> 0x0800_0000
                 └─ 跳转到 OpenSBI
                    └─ OpenSBI v1.3（fw_jump）跳转 U-Boot @ 0x0020_0000，a1 = DTB
                       └─ U-Boot 2024.01 执行 SD 卡里的 boot.scr：
                            fatload ./uImage.lz4    -> 0x03000000
                            fatload ./uInitrd.lz4   -> 0x08300000
                            fatload ./kernel.dtb    -> 0x08000000（存在才加载）
                            bootm 0x03000000 0x08300000 0x08000000
                          └─ Linux 6.6 Image 加载/入口地址 0x00400000
                             cmdline：earlycon=sbi console=ttyNUC0 clk_ignore_unused
                             rootfs ：initramfs（busybox + buildroot sysroot）
```

串口上应该能看到的关键日志：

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

默认登录账号：

- 用户名：`root`
- 密码：`nuclei`

注意：根文件系统是 initramfs（在内存中），板子上新建/修改的文件重启后会丢失。
如何把自己的程序放上去见第 5 节。

---

## 5. Linux App 编译与运行

### 5.1 交叉编译

```bash
export PATH=$PWD/work/t0soc/buildroot_initramfs/host/bin:$PATH
riscv64-unknown-linux-gnu-gcc -O2 -o hello hello.c
```

补充说明：

- 工具链是 glibc 版本（`riscv64-unknown-linux-gnu-gcc`，GCC 14.2.1）；如果不想依赖
  rootfs 里的动态库，可以加 `-static`。
- 需要链接其它库时，sysroot 在
  `work/t0soc/buildroot_initramfs/host/riscv64-buildroot-linux-gnu/sysroot`。
- 板子上没有 `/lib/modules`，当前所有驱动都是内建进内核的；rootfs 里带有 `strace`。

### 5.2 把程序放到板子上

**方式 1 —— SD 卡（调试最方便）**

把 `hello` 和启动文件一起拷到 SD 卡根目录，板子上执行：

```bash
mount /dev/mmcblk0p1 /mnt
/mnt/hello
```

SD 卡不会自动挂载，`etc/fstab` 只挂载了 `/proc`、`/dev/pts`、`/sys`、`/tmp`、`/run`、`/dev/shm`。

**方式 2 —— 打进 initramfs**

1. 把二进制放到 `conf/t0soc/` 下，例如 `conf/t0soc/hello`；
2. 在 `conf/t0soc/copyfiles.txt` 里加一行（格式：`<源文件> <目标目录>`）：

   ```
   hello usr/bin
   ```

3. 重新构建，并把新的 initramfs 拷到 SD 卡：

   ```bash
   make bootimages
   cp work/t0soc/boot/uInitrd.lz4 /media/sdcard/
   ```

4. 重启后，`hello` 就在板子的 `/usr/bin` 下。

### 5.3 在板子上确认环境

```bash
uname -a                 # Linux nucleisys 6.6.143+ ... riscv64 GNU/Linux
cat /proc/cpuinfo        # 2 个 hart（rv64imafdc ... svpbmt）
ip addr show eth0        # 由 /etc/init.d/S03net 里的 udhcpc 自动获取 IP
```
