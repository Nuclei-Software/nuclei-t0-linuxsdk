# Nuclei T0 Linux SDK Documentation

This directory contains the Nuclei T0 Linux SDK manuals and peripheral driver
user guides. Start with the Quick Start if you are new to the SDK, and refer to
the Manual or a specific driver guide for details.

Hardware-level documentation (boot mode pins, DDR mapping, pinmux tables, register
details, etc.) is available in the
[Nuclei T0 Ecosystem Chip documentation](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/product_brief/index.html).

The Quick Start and Development Manual are also available online on
[doc.nucleisys.com](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/index.html)
([中文快速上手](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/quickstart/index.html),
[中文开发手册](https://doc.nucleisys.com/ecochip_t0/zh_CN/html/linuxsdk/manual/index.html),
[English Quick Start](https://doc.nucleisys.com/ecochip_t0/en/html/linuxsdk/quickstart/index.html),
[English Development Manual](https://doc.nucleisys.com/ecochip_t0/en/html/linuxsdk/manual/index.html)).

## SDK Manuals

| Document | Language | Description |
| --- | --- | --- |
| [linuxsdk_quickstart_en.md](linuxsdk_quickstart_en.md) | English | Quick start: board overview, host environment setup, image build, flashing/booting, and building/running the first Linux application. |
| [linuxsdk_quickstart_zh.md](linuxsdk_quickstart_zh.md) | 中文 | 快速上手：开发板介绍、环境搭建、镜像构建、镜像烧写与启动、Linux App 编译与运行。 |
| [linuxsdk_manual_en.md](linuxsdk_manual_en.md) | English | Development manual: code structure, build system, boot flow, SPL, U-Boot, OpenSBI, Linux kernel, root filesystem, peripheral drivers and debugging. |
| [linuxsdk_manual_zh.md](linuxsdk_manual_zh.md) | 中文 | 开发手册：代码目录结构、构建系统、启动流程、SPL、U-Boot、OpenSBI、内核、根文件系统、外设驱动与开发调试。 |

## Peripheral Driver User Guides

| Document | Description |
| --- | --- |
| [canfd_driver_user_guide.md](canfd_driver_user_guide.md) | NUCLEI CANFD (XKAN) SocketCAN driver: DTS/pinmux setup, bit timing, loopback/listen-only/CAN FD modes, `can-utils` usage and testing. |
| [clk_reset_driver_user_guide.md](clk_reset_driver_user_guide.md) | Clock and reset driver for the RCU (CCF provider): clock tree bindings, reset controls, debugfs usage and limitations. |
| [dma_driver_user_guide.md](dma_driver_user_guide.md) | DMA (DMAMUX) driver for `sys_udma`, `acc_udma0`/`acc_udma1`: memcpy and peripheral slave channels, DTS bindings, `dmatest` and test procedures. |
| [pinctrl_driver_user_guide.md](pinctrl_driver_user_guide.md) | Pinctrl (IOMUX) and low-speed GPIO (LGPIO) driver: pin definitions (`nuclei-t0-pinfunc.h`), DTS usage, debugging and limitations. |
| [pwm_advtimer_driver_user_guide.md](pwm_advtimer_driver_user_guide.md) | ADVANCED_TIMER PWM driver: four PWM channels, polarity, complementary outputs, input capture, sysfs interface. |
| [sai_driver_user_guide.md](sai_driver_user_guide.md) | SAI ASoC CPU DAI driver: I2S/TDM master/slave, sync groups, DMA via `snd_dmaengine_pcm`, DTS and ALSA usage. |
| [xec_driver_user_guide.md](xec_driver_user_guide.md) | XEC Ethernet driver (10/100/1000M MAC): RGMII interface, PHY setup, MDIO, network tools usage and testing. |

## Test Scripts

Helper scripts to be run on the target Linux system.

| Script | Description |
| --- | --- |
| [dma_mem2mem_test.sh](dma_mem2mem_test.sh) | DMA memory-to-memory test based on the kernel `dmatest` module; selects iterations, buffer size, threads and channel. |
| [spi_nor_rw_test.sh](spi_nor_rw_test.sh) | SPI NOR flash read/write/erase test based on `mtd_debug`; auto-detects the NOR MTD device (or takes a device path), offset and size. |

## Images

| File | Description |
| --- | --- |
| [images/T0_EVB.png](images/T0_EVB.png) | T0 EVB board (core board + base board). |
| [images/t0_soc_overview.png](images/t0_soc_overview.png) | T0 SoC overview, used in the top-level `README.md`. |
