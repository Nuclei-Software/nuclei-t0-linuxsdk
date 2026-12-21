# Nuclei T0 Linux Pinctrl (IOMUX) Driver

## 1. Overview

This document describes the Linux pinctrl (IOMUX) driver for the Nuclei T0
SoC. The drivers are located in:

```text
linux/drivers/pinctrl/nuclei/
```

The board device-tree pin definitions are provided by:

```text
conf/t0soc/nuclei-t0-pinfunc.h
```

The hardware architecture of the IOMUX and the low-speed GPIO controller
(LGPIO), including the two-level pin multiplexing scheme, the high-speed /
low-speed pin tables, the analog IOMUX tables and the LGPIO registers, is
described in the hardware documentation:

- English:
  - <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/iomux.html>
  - <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/iomux/iomux.html>
  - <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/iomux/lgpio.html>
- 中文:
  - <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/iomux.html>
  - <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/iomux/iomux.html>
  - <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/iomux/lgpio.html>

This document focuses on the Linux-side mapping, DT usage, debugging and
limitations. Refer to the hardware documentation for the complete per-pin
function tables and electrical details.

For general Linux pin control concepts and the consumer/provider APIs, refer
to the kernel documentation:

- `Documentation/driver-api/pin-control.rst` in the kernel source tree
- <https://docs.kernel.org/driver-api/pin-control.html>
- Generic DT pinctrl bindings:
  `Documentation/devicetree/bindings/pinctrl/pinctrl-bindings.txt`
- Kernel headers: `include/linux/pinctrl/pinctrl.h`,
  `include/linux/pinctrl/pinmux.h`,
  `include/linux/pinctrl/pinconf-generic.h`

> **Important**
>
> Pin assignments depend on the board schematic. Verify each pad and
> alternate function against the hardware IOMUX tables and the board
> schematic before changing the device tree. The Linux driver only programs
> the pads described by DT; it does not validate board-level electrical
> compatibility.

### 1.1 IOMUX Architecture Overview

Nuclei T0 uses a two-level multiplexing scheme:

```text
PAD (PAD0 ~ PAD168)
        │
        ▼
   HS select (hs)
        ├── hs = 1/2/3 : HS0 / HS1 / HS2
        │                fixed high-speed function per pad
        │
        └── hs = 0     : low-speed path
                         │
                         ▼
                 LS IOF selection (ls_iof / LS_IOF_NUM)
                         │
                         ▼
                 low-speed matrix within GRP0 ~ GRP7
                         │
                         ▼
                 can be mapped to any PAD in the same group
```

- The first-level high-speed path is close to the PAD and selects one of the
  high-speed function channels (HS0, HS1, HS2). Each PAD has a fixed
  high-speed function list per channel.
- When the high-speed selector is set to low-speed (`hs = 0`), the
  second-level low-speed matrix selects a low-speed function by its
  `LS_IOF_NUM` (`ls_iof`). A low-speed function belongs to one group and can
  be mapped to any PAD inside that group.
- Which high-speed or low-speed function is available on each PAD is defined
  by the hardware IOMUX tables. The T0 pin functions are encoded in
  `conf/t0soc/nuclei-t0-pinfunc.h`.

The T0 has 169 pads (`PAD0` ~ `PAD168`), split into 8 groups:

| Group | PAD range | Number of pads |
| --- | --- | --- |
| `GRP0` | `PAD0` ~ `PAD21` | 22 |
| `GRP1` | `PAD22` ~ `PAD42` | 21 |
| `GRP2` | `PAD43` ~ `PAD63` | 21 |
| `GRP3` | `PAD64` ~ `PAD84` | 21 |
| `GRP4` | `PAD85` ~ `PAD105` | 21 |
| `GRP5` | `PAD106` ~ `PAD126` | 21 |
| `GRP6` | `PAD127` ~ `PAD147` | 21 |
| `GRP7` | `PAD148` ~ `PAD168` | 21 |

The total number of low-speed functions in the T0 hardware documentation is
`LS_IOF_NUM = 0 ~ 403`. Analog IOMUX functions (ADC, DAC, OPAMP, comparator)
are multiplexed on `pad_iomux_54` ~ `pad_iomux_95`; they are outside the
digital pinmux model handled by this driver.

### 1.2 Driver Files

| File | Description |
| --- | --- |
| `pinctrl-nuclei.c` | Common Nuclei pinctrl core: DT parsing, mux/group/pinconf operations |
| `pinctrl-nuclei-t0.c` | T0 SoC data: pad list, pad-to-group mapping, LGPIO IOF table, probe |
| `pinctrl-nuclei.h` | Pin encoding macros, register offsets, internal structures |
| `conf/t0soc/nuclei-t0-pinfunc.h` | T0 pin function macros included by the board DTS |
| `linux/drivers/gpio/gpio-nuclei.c` | Related LGPIO controller driver (GPIO, interrupts, GPIO bias) |

## 2. Kernel Configuration

The pinctrl driver is controlled by the following Kconfig options
(`linux/drivers/pinctrl/nuclei/Kconfig`):

```text
CONFIG_PINCTRL=y
CONFIG_PINCTRL_NUCLEI_T0=y
```

| Option | Description |
| --- | --- |
| `CONFIG_PINCTRL` | Pin controller menuconfig; required parent option |
| `CONFIG_PINCTRL_NUCLEI_T0` | T0 pinctrl driver (`bool`); selects the hidden `PINCTRL_NUCLEI` core |
| `CONFIG_PINCTRL_NUCLEI` | Nuclei pinctrl core (`tristate`, depends on `OF`); selects `GENERIC_PINCTRL_GROUPS`, `GENERIC_PINMUX_FUNCTIONS`, `PINCONF` and `GENERIC_PINCONF`; enabled automatically by `PINCTRL_NUCLEI_T0` |

Related GPIO (LGPIO) configuration:

```text
CONFIG_GPIOLIB=y
CONFIG_GPIO_SYSFS=y
CONFIG_GPIO_NUCLEI=y
```

| Option | Description |
| --- | --- |
| `CONFIG_GPIOLIB` | GPIO library; required by the LGPIO driver |
| `CONFIG_GPIO_SYSFS` | Optional GPIO sysfs interface |
| `CONFIG_GPIO_NUCLEI` | Nuclei LGPIO driver (`bool`, depends on `OF_GPIO` and `IRQ_DOMAIN_HIERARCHY`); selects `GPIO_GENERIC`, `GPIOLIB_IRQCHIP` and `REGMAP_MMIO` |

Optional debugging configuration:

```text
CONFIG_DEBUG_FS=y
```

`CONFIG_DEBUG_FS=y` is required for the pinctrl and GPIO debugfs interfaces
described in section 5.1.

The board defconfig contains:

```text
CONFIG_PINCTRL=y
CONFIG_PINCTRL_NUCLEI_T0=y
CONFIG_GPIOLIB=y
CONFIG_GPIO_SYSFS=y
CONFIG_GPIO_NUCLEI=y
CONFIG_DEBUG_FS=y
```

## 3. IOMUX Controller

### 3.1 Device Tree Node

The IOMUX controller node is defined as follows on the T0 board:

```dts
#include "nuclei-t0-pinfunc.h"

iomuxc: iomuxc@f9ca00000 {
    compatible = "nuclei,iomuxc";
    reg = <0xf 0x9ca00000 0x0 0x100000>;
    clocks = <&ccu CLK_IOMUX>;
    clock-names = "apb";

    pinctrl_uart0: uart0grp {
        nuclei,pins = <
            PAD_LS(19, 0, USART0_RX)
            PAD_LS(20, 0, USART0_TX)
        >;
    };

    pinctrl_i2c0: i2c0grp {
        nuclei,pins = <
            PAD_LS(36, 1, I2C0_SCL)
            PAD_LS(37, 1, I2C0_SDA)
        >;
        bias-pull-up;
    };
};
```

### 3.2 Device Tree Properties

| Property | Description |
| --- | --- |
| `compatible` | Must be `"nuclei,iomuxc"` |
| `reg` | IOMUX controller register region |
| `clocks` / `clock-names` | Reference the IOMUX APB clock: `<&ccu CLK_IOMUX>`, name `"apb"` |
| Child nodes | Pin group nodes (flat format), or function nodes containing group nodes (nested format) |
| `nuclei,pins` | Required in each group node; array of 32-bit pin descriptors |
| Generic pinconf properties | Parsed by `pinconf_generic_parse_dt_config()`; see section 3.5 |

> Note
>
> The current pinctrl driver does not retrieve or enable `CLK_IOMUX` itself
> (`devm_clk_get()` is not called in the pinctrl probe). Keep the IOMUX clock
> enabled through firmware/boot configuration or another consumer when using
> the controller. See `docs/linux-clk.md` for the clock driver.

### 3.3 Pin Encoding (`nuclei,pins`)

Each cell in `nuclei,pins` is a 32-bit descriptor:

| Bits | Field | Description |
| --- | --- | --- |
| `31:23` | `pad_id` | Pad number `0 ~ 168`; `0x1FF` is reserved as "any pad in group" wildcard in the header |
| `22:19` | `grp_id` | Group number `0 ~ 7`; must match the group that contains `pad_id` |
| `18:15` | `hs` | `0 = low-speed (LS)`, `1 = HS0`, `2 = HS1`, `3 = HS2` |
| `14:4` | `iof` | Function number: `LS_IOF_NUM` for low-speed functions, HS channel/function index for high-speed functions |
| `3:2` | `dir` | `1 = input`, `2 = output`, `3 = bidirectional (IO)`; `0` is invalid |
| `1:0` | reserved | Must be zero |

The packing macro is defined in `pinctrl-nuclei.h`:

```c
MUX_PACK(pad_id, grp_id, hs, iof, dir)
```

#### Pin function macros

`conf/t0soc/nuclei-t0-pinfunc.h` contains two kinds of macros:

- Low-speed functions: templates named `PADS_G<GRP>_LS_<FUNC>`. The template
  has a wildcard pad id (`0x1FF`); use `PAD_LS(pad_id, grp_id, func_name)`
  to fill in the actual pad:

  ```dts
  PAD_LS(19, 0, USART0_RX)   /* -> 0x09800054: PAD19, GRP0, LS, LS_IOF 5, input */
  PAD_LS(20, 0, USART0_TX)   /* -> 0x0A000068: PAD20, GRP0, LS, LS_IOF 6, output */
  ```

- High-speed functions: fixed per-pad macros named
  `PAD<pad>_G<grp>_HS<ch>_<FUNC>`, used directly:

  ```dts
  PAD0_G0_HS0_QSPI_XIP0_CS_0
  PAD9_G0_HS0_SDIO0_SDCLK
  PAD64_G3_HS0_DISP0_VS
  ```

Rules:

- Always use `PAD_LS()` for low-speed functions. Do not use the
  `PADS_G*_LS_*` templates directly in `nuclei,pins`: the current driver does
  not expand the `0x1FF` wildcard pad id, and passing it as a real pad id
  would produce an invalid register index.
- The `grp_id` passed to `PAD_LS()` must be the group that owns the target
  pad (see the group table in section 1.1). The driver uses the encoded
  `grp_id` to compute register offsets.
- A `dir` value of `0` is rejected by the driver with `dts pin config err`.

### 3.4 Pin Groups and Functions

The driver supports two device-tree layouts.

#### Flat format (used by the current board DTS)

Group nodes are direct children of the `iomuxc` node, and each contains
`nuclei,pins`:

```dts
iomuxc: iomuxc@f9ca00000 {
    compatible = "nuclei,iomuxc";
    ...
    pinctrl_uart0: uart0grp {
        nuclei,pins = <
            PAD_LS(19, 0, USART0_RX)
            PAD_LS(20, 0, USART0_TX)
        >;
    };

    pinctrl_spi0: spi0grp {
        nuclei,pins = <
            PAD0_G0_HS0_QSPI_XIP0_CS_0
            PAD4_G0_HS0_QSPI_XIP0_SCK
            PAD5_G0_HS0_QSPI_XIP0_DQ_0
            PAD1_G0_HS0_QSPI_XIP0_DQ_1
        >;
    };
};
```

- The group name is the DT node name (`uart0grp`, `spi0grp`, ...).
- In flat format all groups belong to one pinctrl function named after the
  `iomuxc` controller node (`iomuxc`).
- Group nodes can carry generic pinconf properties; they apply to every pin
  in that group.

#### Nested format

The parser also supports the classic function/group hierarchy: each child of
`iomuxc` is a function node, and its children are group nodes containing
`nuclei,pins`:

```dts
iomuxc: iomuxc@f9ca00000 {
    compatible = "nuclei,iomuxc";
    ...
    uart0 {
        uart0grp {
            nuclei,pins = <
                PAD_LS(19, 0, USART0_RX)
                PAD_LS(20, 0, USART0_TX)
            >;
        };
    };
};
```

In this format the function name is the function node name (`uart0`), and
the group name is the child node name (`uart0grp`).

### 3.5 Pin Configuration (pinconf)

Group nodes can contain generic pinctrl pin configuration properties. The
driver parses them with `pinconf_generic_parse_dt_config()` and applies the
resulting configuration to each pin in the group.

Current driver support:

| DT property | Parsed | Hardware action |
| --- | --- | --- |
| `bias-pull-up` | Yes | Sets the pull-up bit `PU` (`BIT(18)`) in the IOMUX `PHY_CNTRL` register for each pin |
| `bias-pull-down` | Yes | Not written to hardware; debug log only |
| `bias-disable` | Yes | Not written to hardware; debug log only |
| `drive-strength` | No | Ignored |
| `slew-rate` | No | Ignored |
| `input-enable` | No | Ignored |

Limitations of the current pinconf implementation:

- `pin_config_get` is a no-op, so readback/debugfs `pinconf-pins` does not
  report the real hardware configuration.
- Configuration is group-level only: all pins in a group receive the same
  configuration; there is no per-pin config syntax inside `nuclei,pins`.
- The parser stores the raw `enum pin_config_param` value instead of using
  `pinconf_to_config_packed(param, arg)`. Use only a single
  `bias-pull-up` property per group. Combining multiple pinconf properties
  or using properties with arguments may decode to an unexpected parameter
  and should be avoided until the driver is updated.

### 3.6 GPIO Integration (LGPIO)

The LGPIO controller is a separate Linux GPIO driver
(`linux/drivers/gpio/gpio-nuclei.c`) connected to the pinctrl driver through
`gpio-ranges`.

The SoC common node is defined in `conf/t0soc/nuclei_t0soc.dtsi`:

```dts
lgpio: lgpio@f9c480000 {
    compatible = "nuclei,gpio";
    reg = <0xf 0x9c480000 0x0 0x1000>;
    interrupt-parent = <&plic0>;
    interrupts = <58>;
    gpio-controller;
    #gpio-cells = <2>;
    interrupt-controller;
    #interrupt-cells = <2>;
    clocks = <&ccu CLK_LGPIO0>;
    clock-names = "apb";
    assigned-clocks = <&ccu CLK_LGPIO0>;
    assigned-clock-rates = <50000000>;
    status = "okay";
};
```

The board-specific GPIO-to-pad mapping is described in
`conf/t0soc/nuclei_t0soc_evb.dts`:

```dts
&lgpio {
    /*
     * Hardware IOMUX group for each GPIO (a GPIO can only select pads
     * within its own group):
     *   gpio  0~3  -> group 0, pads   0~21
     *   gpio  4~7  -> group 1, pads  22~42
     *   gpio  8~11 -> group 2, pads  43~63
     *   gpio 12~15 -> group 3, pads  64~84
     *   gpio 16~19 -> group 4, pads  85~105
     *   gpio 20~23 -> group 5, pads 106~126
     *   gpio 24~27 -> group 6, pads 127~147
     *   gpio 28~31 -> group 7, pads 148~168
     *
     * Board GPIO-to-pad mapping, format: <&iomuxc gpio_base pad_base count>
     *   gpio  0~1  -> pad  12~13
     *   gpio  8~11 -> pad  49~52
     *   gpio 16~19 -> pad  98~101
     *   gpio 24~25 -> pad 127~128
     *   gpio 28~31 -> pad 160~163
     */
    gpio-ranges = <&iomuxc 0 12 2>,
                  <&iomuxc 8 49 4>,
                  <&iomuxc 16 98 4>,
                  <&iomuxc 24 127 2>,
                  <&iomuxc 28 160 4>;

    /* GPIOs not mapped in gpio-ranges: gpio 2~7, 12~15, 20~23, 26~27 */
    gpio-reserved-ranges = <2 6>, <12 4>, <20 4>, <26 2>;
};
```

`gpio-ranges` groups have the format:

```text
<&iomuxc gpio_base pad_base count>
```

The board maps only a subset of the 32 LGPIO lines to physical pads; unused
lines are marked with `gpio-reserved-ranges`.

When a GPIO line is requested through gpiolib, the pinctrl driver's
`gpio_request_enable()` callback selects the LGPIO alternate function for the
associated pad. The driver internally maps GPIO line numbers to low-speed IOF
numbers:

| GPIO lines | LGPIO IOF numbers | Group |
| --- | --- | --- |
| `0 ~ 3` | `39 ~ 42` | `GRP0` |
| `4 ~ 7` | `92 ~ 95` | `GRP1` |
| `8 ~ 11` | `152 ~ 155` | `GRP2` |
| `12 ~ 15` | `209 ~ 212` | `GRP3` |
| `16 ~ 19` | `264 ~ 267` | `GRP4` |
| `20 ~ 23` | `313 ~ 316` | `GRP5` |
| `24 ~ 27` | `350 ~ 353` | `GRP6` |
| `28 ~ 31` | `394 ~ 397` | `GRP7` |

GPIO bias flags such as `GPIO_PULL_UP` or `GPIO_PULL_DOWN` in a GPIO
specifier are handled by the LGPIO GPIO driver through the LGPIO
`GPIO_GRPx_PULL_MODE0/1` registers, not by the IOMUX pinconf path:

```dts
cd-gpios = <&lgpio 0 (GPIO_ACTIVE_LOW | GPIO_PULL_UP)>;
```

Refer to the LGPIO section of the hardware documentation for the LGPIO
register descriptions, interrupt behavior and digital noise filter details.

## 4. Using the Pinctrl Driver

### 4.1 Define Pin Groups

Low-speed group example (from the board DTS):

```dts
pinctrl_uart0: uart0grp {
    nuclei,pins = <
        PAD_LS(19, 0, USART0_RX)
        PAD_LS(20, 0, USART0_TX)
    >;
};
```

Low-speed group with pull-up:

```dts
pinctrl_i2c0: i2c0grp {
    nuclei,pins = <
        PAD_LS(36, 1, I2C0_SCL)
        PAD_LS(37, 1, I2C0_SDA)
    >;
    bias-pull-up;
};
```

High-speed group example (QSPI):

```dts
pinctrl_spi0: spi0grp {
    nuclei,pins = <
        PAD0_G0_HS0_QSPI_XIP0_CS_0
        PAD4_G0_HS0_QSPI_XIP0_SCK
        PAD5_G0_HS0_QSPI_XIP0_DQ_0
        PAD1_G0_HS0_QSPI_XIP0_DQ_1
    >;
};
```

### 4.2 Reference Groups from Peripheral Nodes

Peripheral drivers automatically apply the `default` pinctrl state during
probe through the standard Linux pinctrl consumer helpers. Reference groups
with `pinctrl-names` and `pinctrl-0`:

```dts
uart0: serial@f9c250000 {
    compatible = "nuclei,uart0";
    reg = <0xf 0x9c250000 0x0 0x1000>;
    pinctrl-names = "default";
    pinctrl-0 = <&pinctrl_uart0>;
    ...
};

i2c0: i2c@f9c280000 {
    compatible = "nuclei,i2c";
    reg = <0xf 0x9c280000 0x0 0x1000>;
    pinctrl-names = "default";
    pinctrl-0 = <&pinctrl_i2c0>;
    ...
};
```

Rules:

- Include `nuclei-t0-pinfunc.h` in the board DTS before referencing the pin
  function macros.
- Keep group node names unique; the pinctrl map is looked up by node name.
- Ensure every `PAD_LS()` call uses the correct pad, group and function name
  from the hardware tables.
- Do not assign the same pad to two simultaneously active peripherals.
- Use `pinctrl-names` / `pinctrl-0`, `pinctrl-1`, etc. for additional states
  when a peripheral driver selects them at runtime.

### 4.3 Runtime Usage and Custom States

Most peripheral drivers do not need pinctrl code: the device core selects the
`default` state automatically. A driver that needs to switch pin states at
runtime can use the standard consumer API:

```c
struct pinctrl *p;
struct pinctrl_state *sleep_state;

p = devm_pinctrl_get(dev);
if (IS_ERR(p))
    return PTR_ERR(p);

sleep_state = pinctrl_lookup_state(p, "sleep");
if (!IS_ERR(sleep_state))
    pinctrl_select_state(p, sleep_state);
```

For full API details see:

- `Documentation/driver-api/pin-control.rst`
- <https://docs.kernel.org/driver-api/pin-control.html>
- Kernel header: `include/linux/pinctrl/consumer.h`

### 4.4 GPIO Usage

Define a GPIO consumer using the standard gpiolib DT properties or GPIO
specifiers:

```dts
cd-gpios = <&lgpio 0 (GPIO_ACTIVE_LOW | GPIO_PULL_UP)>;
```

The GPIO line must be mapped to a pad by `gpio-ranges` on the LGPIO node.
Only GPIOs listed in `gpio-ranges` and not blocked by
`gpio-reserved-ranges` are valid for the board.

## 5. Debugging

### 5.1 Inspect Pinctrl State

Debug information is provided through `debugfs`. Mount it first if it is not
already mounted:

```sh
mount -t debugfs none /sys/kernel/debug
```

List the pinctrl controllers and mappings:

```sh
ls /sys/kernel/debug/pinctrl/
cat /sys/kernel/debug/pinctrl/pinctrl-devices
cat /sys/kernel/debug/pinctrl/pinctrl-maps
cat /sys/kernel/debug/pinctrl/pinctrl-handles
```

The per-controller directory is named after the platform device, for example
`f9ca00000.iomuxc`:

```sh
ls /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/pins
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/pingroups
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/pinmux-functions
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/pinmux-pins
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/gpio-ranges
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/pinconf-pins
cat /sys/kernel/debug/pinctrl/f9ca00000.iomuxc/pinconf-groups
```

Example output from `pinmux-pins` (illustrative):

```text
Pinmux settings per pin
Format: pin (name): mux_owner gpio_owner hog
pin 19 (NUCLEI_PADIO19): serial@f9c250000
pin 20 (NUCLEI_PADIO20): serial@f9c250000
```

The exact file set provided by the pinctrl core is:

| File | Description |
| --- | --- |
| `pinctrl-devices` | Registered pinctrl devices |
| `pinctrl-maps` | Pin control maps parsed from DT |
| `pinctrl-handles` | Devices and pinctrl states currently in use |
| `pins` | Pads known to the driver (`NUCLEI_PADIO0` ~ `NUCLEI_PADIO168`) |
| `pingroups` | Groups defined under the `iomuxc` node |
| `pinmux-functions` | Functions and their groups |
| `pinmux-pins` | Current pin ownership/mux state |
| `pinconf-pins` | Pin configuration readback (limited: see section 3.5) |
| `pinconf-groups` | Group pin configuration |
| `gpio-ranges` | GPIO-to-pin ranges |

The LGPIO state can be inspected through the generic GPIO debugfs interface:

```sh
cat /sys/kernel/debug/gpio
```

### 5.2 Boot Log

A successfully probed pinctrl driver prints:

```text
f9ca00000.iomuxc: initialized NUCLEI pinctrl driver
```

The related LGPIO driver prints a message like:

```text
f9c480000.lgpio: probed, ngpio=32, mask=0x..., parent_irq=58
```

Common probe / DT errors:

| Message | Meaning |
| --- | --- |
| `no functions defined` | No child nodes under `iomuxc` |
| `no groups defined in %pOF` | A function node has no group child nodes |
| `no nuclei,pins property in node %pOF` | A group node is missing `nuclei,pins` |
| `Invalid nuclei,pins property in node %pOF` | `nuclei,pins` is empty or its size is not a multiple of 4 bytes |
| `dts pin config err` | A pin descriptor has `dir == 0` |
| `unable to find group for node %pOFn` | Peripheral `pinctrl-0` references a group node that could not be parsed or whose name does not match |
| `Failed to parse pin config for %pOFn` | Pin configuration properties on a group node could not be parsed |
| `could not register NUCLEI pinctrl driver` | `devm_pinctrl_register_and_init()` failed |
| `fail to probe dt properties` | DT function/group parsing failed during probe |
| `Invalid pin number` / `Invalid pad group` / `Invalid GPIO IOF` | GPIO request failed to map a GPIO line to a valid pad/IOF |

## 6. Known Limitations

- `pin_config_get` is a no-op; pin configuration cannot be read back and
  `pinconf-pins` debugfs output is not authoritative.
- Only `bias-pull-up` currently writes hardware (sets the `PU` bit in the
  IOMUX `PHY_CNTRL` register). `bias-pull-down` and `bias-disable` are
  parsed but not programmed; drive strength, slew rate, input-enable and
  open-drain pinconf properties are ignored.
- Pin configuration is group-level only; all pins in a group share the same
  configuration.
- Pinconf values are stored as raw enum values rather than packed
  param/argument values. Use one pinconf property per group and avoid
  properties with arguments until the driver is updated.
- The `PIN_PAD_ID_GROUP` (`0x1FF`) wildcard is defined in the header but is
  not expanded by the driver; always use `PAD_LS()` with an explicit pad id
  for low-speed functions.
- The encoded `grp_id` must match the pad's real group; no consistency check
  is performed by the driver.
- Analog IOMUX functions (ADC/DAC/OPAMP/comparator on `pad_iomux_54` ~
  `pad_iomux_95`) are not managed by this pinctrl driver.
- The pinctrl driver does not request or enable `CLK_IOMUX` itself; ensure
  the IOMUX clock is enabled.
- Pin conflict handling is limited to the Linux pinctrl core checks; verify
  conflicting board functions and electrical constraints manually against
  the hardware documentation.
- The related LGPIO GPIO driver currently implements input/output direction
  (high-Z input, push-pull output) and pull-up/pull-down/disable bias via
  the LGPIO registers. Other LGPIO hardware features such as open-drain
  mode, drive strength and the digital noise filter are not exposed through
  the current Linux GPIO driver.

## 7. References

- Hardware user guide: IOMUX
  - English:
    <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/iomux.html>
  - 中文:
    <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/iomux.html>
- Hardware user guide: Pin multiplexing relationships
  - English:
    <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/iomux/iomux.html>
  - 中文:
    <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/iomux/iomux.html>
- Hardware user guide: LGPIO
  - English:
    <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/iomux/lgpio.html>
  - 中文:
    <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/iomux/lgpio.html>
- Pin function header: `conf/t0soc/nuclei-t0-pinfunc.h`
- Board DTS example: `conf/t0soc/nuclei_rv64imafdc.dts`
- Driver source: `linux/drivers/pinctrl/nuclei/`
- Related GPIO driver: `linux/drivers/gpio/gpio-nuclei.c`
- Linux pin control documentation:
  - `Documentation/driver-api/pin-control.rst`
  - <https://docs.kernel.org/driver-api/pin-control.html>
  - `Documentation/devicetree/bindings/pinctrl/pinctrl-bindings.txt`
