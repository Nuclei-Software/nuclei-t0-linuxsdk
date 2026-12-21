# Nuclei T0 Linux Clock and Reset Driver

## 1. Overview

This document describes the Linux clock and reset drivers for the Nuclei T0 SoC.
The drivers are located in:

```text
linux/drivers/clk/nuclei/
```

The public device-tree bindings are:

```text
linux/include/dt-bindings/clock/nuclei-clock.h
linux/include/dt-bindings/reset/nuclei-reset.h
```

The hardware architecture of the Reset and Clock Unit (RCU), including
oscillators, PLL constraints, mux tables, divider rules, clock
synchronization and low-power gating, is described in the hardware
documentation:

- English: <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/clock_reset.html>
- 中文: <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/clock_reset.html>

This document focuses on the Linux-side mapping, usage, debugging and
limitations. Refer to the hardware documentation above for register-level
details and hardware design constraints.

For general Linux Common Clock Framework (CCF) concepts and the clock
provider/consumer APIs, refer to the kernel documentation:

- `Documentation/driver-api/clk.rst` in the kernel source tree
- <https://docs.kernel.org/driver-api/clk.html>
- Kernel headers: `include/linux/clk.h`, `include/linux/clk-provider.h`

> **Important**
>
> PLL parameters and system clock tree settings are initialized by BootROM/N300
> firmware before Linux boots. The Linux driver does **not** expose runtime PLL
> configuration to users. Do not modify PLL or system clock parameters from
> Linux; contact the SoC vendor if a different clock plan is required.

### 1.1 Clock Tree Overview

The Linux clock tree has the following layers:

```text
hsi / hse / clk_in1..4 / fixed system clocks
        │
        ▼
   PLLs (core1_pll, xuc_pll)                 [read-only from Linux]
        │
        ▼
   Muxes (mux_*)                            [parent selection]
        │
        ▼
   Gated dividers (*_clk_i, *_intf_clk_i)   [gate + divider]
```

### 1.2 Driver Files

| File | Description |
| --- | --- |
| `clk-nuclei-core.c` | CCU platform driver, clock descriptors, probe and registration |
| `clk-nuclei-pll.c` | PLL clock implementation (read-only rate calculation) |
| `clk-nuclei-mux.c` | Clock mux implementation |
| `clk-nuclei-gated-div.c` | Gated divider implementation |
| `clk-nuclei.h` | Internal clock IDs, register offsets, descriptor definitions |
| `reset-nuclei.c` | Reset controller implementation |
| `include/dt-bindings/clock/nuclei-clock.h` | Public clock IDs for device tree |
| `include/dt-bindings/reset/nuclei-reset.h` | Public reset IDs for device tree |

## 2. Kernel Configuration

The clock and reset driver is controlled by the following Kconfig
options (`linux/drivers/clk/Kconfig`):

```text
CONFIG_COMMON_CLK=y
CONFIG_COMMON_CLK_NUCLEI=y
CONFIG_RESET_CONTROLLER=y
```

| Option | Description |
| --- | --- |
| `CONFIG_COMMON_CLK` | Linux Common Clock Framework; required dependency |
| `CONFIG_COMMON_CLK_NUCLEI` | Nuclei CCU clock driver (`tristate`, depends on `COMMON_CLK` and `OF`); builds `clk-nuclei-core.o`, `clk-nuclei-pll.o`, `clk-nuclei-mux.o`, `clk-nuclei-gated-div.o` and `reset-nuclei.o` |
| `CONFIG_RESET_CONTROLLER` | Automatically selected by `CONFIG_COMMON_CLK_NUCLEI`; enables the reset controller part |

Optional debugging configuration:

```text
CONFIG_DEBUG_FS=y
```

`CONFIG_DEBUG_FS=y` is required for `/sys/kernel/debug/clk/clk_summary`.

> Note
>
> `CONFIG_COMMON_CLK_NUCLEI` is a `tristate` symbol, but it is enabled as
> built-in (`=y`) in the board configuration
> `conf/t0soc/linux_rv64imafdc_defconfig`. Keep it built-in when other
> early-boot drivers depend on clocks or resets; building it as a module can
> cause deferred probes.

The board defconfig contains:

```text
CONFIG_COMMON_CLK_NUCLEI=y
CONFIG_DEBUG_FS=y
```

## 3. Clock and Reset Controller

### 3.1 CCU Device Tree Node

```dts
ccu: clock-controller@f9c880000 {
    compatible = "nuclei,ccu";
    reg = <0xf 0x9c880000 0x0 0x1000>, /* sys_misc */
          <0xf 0x9cdb0000 0x0 0x1000>, /* xec_misc */
          <0xf 0x9c890000 0x0 0x1000>; /* usb_misc */
    #clock-cells = <1>;
    #reset-cells = <1>;
    clock-names = "hsi", "hse", "clk_in1", "clk_in2",
                  "clk_in3", "clk_in4";
    clocks = <&hsi>, <&hse>, <&clk_in1>, <&clk_in2>,
             <&clk_in3>, <&clk_in4>;
};
```

### 3.2 CCU Device Tree Properties

| Property | Description |
| --- | --- |
| `compatible` | Must be `"nuclei,ccu"` |
| `reg` | Three register regions, in order: `MISC_SYS`, `MISC_XEC`, `MISC_USB` |
| `#clock-cells` | Must be `<1>`; first cell is the `CLK_*` ID |
| `#reset-cells` | Must be `<1>`; first cell is the `RST_*` ID |
| `clocks` / `clock-names` | Reference clocks used as mux/PLL inputs: `hsi`, `hse`, `clk_in1` ~ `clk_in4` |

### 3.3 Reference Clocks (fixed-clock)

The driver does not generate the root oscillators or the system clocks that
are configured before Linux boots. These are provided as `fixed-clock` nodes
in the board DTS:

```dts
clocks {
    hsi: hsi {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <16000000>; /* 16 MHz internal RC oscillator */
    };

    hse: hse {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <20000000>; /* 20 MHz recommended */
    };

    clk_in1: clk_in1 {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <0>; /* board specific */
    };

    /* configured by N300 firmware before Linux */
    sys_pll: sys_pll {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <400000000>;
    };

    sys_pll_div2: sys_pll_div2 {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <200000000>;
    };

    sys_clk: sys_clk {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <200000000>;
    };

    sys_intf_clk: sys_intf_clk {
        compatible = "fixed-clock";
        #clock-cells = <0>;
        clock-frequency = <200000000>;
    };
};
```

> Note
>
> - `hsi` is the on-chip internal RC oscillator (16 MHz). Its frequency is not
>   very accurate and can vary significantly with temperature. The clock driver
>   already handles this: `hsi` is not selected as a parent clock.
> - `sys_pll`, `sys_pll_div2`, `sys_clk` and `sys_intf_clk` are not registered
>   by `clk-nuclei-core.c`. They are set up by N300 firmware and referenced as
>   `fixed-clock` nodes in the board DTS. Keep their frequencies consistent with
>   the firmware configuration.

### 3.4 PLL Clocks

The driver registers two PLLs:

| Clock name | DT ID | Parent |
| --- | --- | --- |
| `core1_pll` | `CLK_CORE1_PLL` | `mux_core1_pll_in` |
| `xuc_pll` | `CLK_XUC_PLL` | `mux_xuc_pll_in` |

- The Linux driver implements only `recalc_rate` for PLLs. The rate is read
  from the hardware registers (`N`, `M`, `OD`, bypass bit).
- The hardware output formula is documented in the hardware user guide:
  `CLK_OUT = XIN * M / N / 2^OD`. See the PLL section of the hardware document
  for VCO range and input constraints.
- PLL rate cannot be changed from Linux. PLL configuration is fixed at boot
  time by firmware / the system clock plan.

### 3.5 Mux Clocks

Each mux is registered with its parent clock list. The parent index order is
defined by the `parents[]` array in `clk-nuclei-core.c`; consult the hardware
document for the actual mux input mapping and restrictions.

| Mux name | Parents | Max rate |
| --- | --- | --- |
| `mux_core1_pll_in` | `hsi`, `hse`, `clk_in1`, `clk_in2` | - |
| `mux_xuc_pll_in` | `hsi`, `hse`, `clk_in1`, `clk_in2` | - |
| `mux_cluster1` | `hsi`, `hse`, `sys_pll`, `core1_pll`, `xuc_pll` | 400 MHz |
| `mux_cluster2` | `hsi`, `hse`, `sys_pll`, `core1_pll`, `xuc_pll` | 400 MHz |
| `mux_nacc0` | `hsi`, `hse`, `sys_pll`, `core1_pll`, `xuc_pll` | 500 MHz |
| `mux_disp_pixel` | `hsi`, `sys_pll`, `sys_pll_div2`, `core1_pll`, `xuc_pll`, `clk_in1`, `clk_in2` | 200 MHz |
| `mux_dcmi_pixel` | `hsi`, `sys_pll`, `sys_pll_div2`, `core1_pll`, `xuc_pll`, `clk_in1`, `clk_in2` | 200 MHz |
| `mux_xec_sys` | `hsi`, `sys_pll`, `sys_pll_div2`, `core1_pll`, `xuc_pll`, `clk_in1`, `clk_in2` | 500 MHz |
| `mux_xec_rmii` | `hsi`, `sys_pll`, `sys_pll_div2`, `core1_pll`, `xuc_pll`, `clk_in1`, `clk_in2` | 500 MHz |
| `mux_xuc` | `hsi`, `hse`, `sys_pll`, `core1_pll`, `xuc_pll` | 500 MHz |
| `mux_sai_s0` ~ `mux_sai_s3` | `hsi`, `sys_pll`, `sys_pll_div2`, `core1_pll`, `xuc_pll`, `clk_in1`, `clk_in2` | 200 MHz |
| `mux_spdifrx0` | `hsi`, `sys_pll`, `sys_pll_div2`, `core1_pll`, `xuc_pll`, `clk_in1`, `clk_in2` | 200 MHz |

Notes:

- Do not switch the parent of a mux that is actively driving a running
  peripheral or a system clock. The Linux driver does not implement the
  hardware clock synchronization sequence described in the hardware document.
- `mux_core1_pll_in` and `mux_xuc_pll_in` only select PLL input references;
  they should not be changed by users.
- The `Max rate` values in the table come from the driver descriptors. Where
  the hardware documentation lists a maximum frequency for a clock, the
  hardware documentation is authoritative.

### 3.6 Gated Divider Clocks

Each peripheral clock is a gated divider with:

- a divider register (`CLK_CTRL*`)
- a gate bit in one of `SUBM_CLK_CTRL0` ~ `SUBM_CLK_CTRL3`
- a maximum frequency (`max_rate`)
- a parent clock

Divider behavior:

- The register stores `div - 1`. Hardware range is `[0, 255]`, so the
  effective divider is `1 ~ 256`.
- `clk_set_rate()` rounds up the divider (`DIV_ROUND_UP(parent_rate, rate)`)
  to avoid exceeding the requested frequency.
- The requested rate is clamped to `max_rate` if it exceeds the limit.
- The actual output rate can therefore be lower than the requested rate.

> **Note**
>
> Where the hardware documentation lists a maximum frequency in the Clock
> Divider table, that value is authoritative. The table below is a summary of
> the driver's current `max_rate` fields and may lag behind the hardware
> documentation.

Maximum frequency groups (from the driver tables):

| Domain / peripherals | Typical `max_rate` |
| --- | --- |
| USART, I2C, QSPI, XKAN, SAI, timers, ADC/DAC/analog, crypto, most others | 100 MHz |
| SDIO0 / HS_SDIO0 | 200 MHz |
| DISP0 / DCMI0 interface clock (`*_intf_clk_i`) | 200 MHz |

Some clocks use `CLK_SET_RATE_PARENT`, for example `nacc0_clk_i`,
`sai0_s0/s1/s2_intf_clk_i`, `disp0_intf_clk_i`, `dcmi0_intf_clk_i` and
`spdifrx0_intf_clk_i`. Changing their rate may propagate the request to the
parent mux.

`*_clk_i` is the register configuration clock, `*_intf_clk_i` is the
data/interface clock, matching the hardware clock tree documentation.

### 3.7 Reset Controller

The same CCU driver also registers a reset controller (`reset-nuclei.c`).

- Reset IDs are defined in `include/dt-bindings/reset/nuclei-reset.h`.
- ID range: `0 ~ 127`.
- Mapping:
  - Register offset = `0x20 + (id / 32) * 4`
  - Bit = `id % 32`
- Reset register value:
  - `0` = reset asserted
  - `1` = reset released
- Register base selection:
  - `RST_XEC_GEN21` uses the `MISC_XEC` base (`reg[1]`)
  - `RST_USB_TOP0` uses the `MISC_USB` base (`reg[2]`)
  - All other resets use the `MISC_SYS` base (`reg[0]`)

The hardware reset sources described in the hardware document (nrst pin, CPU
`sysrstreq`, watchdog resets, POR, etc.) are hardware-level reset sources and
are not controlled through the Linux reset controller.

## 4. Using the Clock and Reset Driver

Peripheral clock and reset usage is described in the device tree. The CCU node
acts as both the clock provider (`#clock-cells = <1>`) and the reset provider
(`#reset-cells = <1>`). A peripheral node refers to the clocks and resets it
needs with phandles and IDs, for example:

```dts
&uart0 {
    clocks = <&ccu CLK_USART0>, <&ccu CLK_USART0_INTF>;
    clock-names = "apb", "kern";
    resets = <&ccu RST_USART0>;
    reset-names = "uart";
    status = "okay";
};
```

`clocks` lists the clock inputs used by the peripheral, and `clock-names`
assigns the names the driver requests with `clk_get()` / `devm_clk_get()`.
`resets` lists the reset lines used by the peripheral, with optional
`reset-names`. Clock rates, parents and initial enable state can be configured
on the consumer node through `assigned-clocks` / `assigned-clock-rates` /
`assigned-clock-parents`; peripheral drivers may also manage clocks at runtime
with the standard CCF APIs.

### 4.1 Clock Configuration

Linux provides two standard ways to configure clock rates and parents.

#### Static configuration in device tree

For board-level fixed clock settings that do not change at runtime (for
example display pixel clock, audio MCLK, RMII reference clock, or a fixed
peripheral clock), use the standard `assigned-clocks*` properties on the
consumer node. They are parsed by `of_clk_set_defaults()` and applied before
the platform driver's probe function runs.

Set only the rate:

```dts
lgpio0: lgpio@f9c... {
    clocks = <&ccu CLK_LGPIO0>;
    clock-names = "apb";
    assigned-clocks = <&ccu CLK_LGPIO0>;
    assigned-clock-rates = <50000000>;
};
```

Select a parent and set a rate (example from the SAI0 configuration):

```dts
sai0: sai@f9c230000 {
    clocks = <&ccu CLK_SAI0>, <&ccu CLK_SAI0_S0_INTF>;
    clock-names = "sai", "intf";
    assigned-clocks = <&ccu CLK_MUX_SAI_S0>, <&ccu CLK_SAI0_S0_INTF>;
    assigned-clock-parents = <&sys_pll_div2>;
    assigned-clock-rates = <0>, <50000000>;
    resets = <&ccu RST_SAI0>;
    reset-names = "sai";
};
```

`assigned-clock-rates = <0>` means "do not change the rate"; it is used when
only `assigned-clock-parents` should be applied.

#### Runtime configuration in peripheral drivers

If a peripheral driver computes its clock frequency at runtime from user
configuration or bus speed (for example UART baud rate, I2C/SPI bus clock, or
SD card clock), the driver should get the clock and call `clk_set_rate()` /
`clk_set_parent()` itself:

```c
clk = devm_clk_get(dev, "apb");
if (IS_ERR(clk))
    return PTR_ERR(clk);

ret = clk_set_rate(clk, 50000000);
```

The clock provider applies rounding and `max_rate` limits. Note that:

- `assigned-clock-rates` is a static boot-time default. If the peripheral
  driver calls `clk_set_rate()` later, the driver's value takes effect.
- Do not use `assigned-clock-rates` to manage a clock whose rate is owned by
  the peripheral driver or its subsystem.
- For complete details, refer to the kernel clock framework documentation:
  `Documentation/driver-api/clk.rst` and `include/linux/clk.h`.

Rules and restrictions:

- Do not change PLL settings. PLL outputs are fixed by the boot clock plan.
- Do not change parents of system clocks such as `sys_clk` or `sys_intf_clk`.
- Do not switch the parent of a mux while the clock is in use.
- Keep requested rates within the peripheral `max_rate`.
- The actual rate can be lower than requested due to divider rounding.
- Some clocks share gate bits (for example `usart*_clk_i` and
  `usart*_intf_clk_i`, `disp0_*`, `dcmi0_*`). Disabling one consumer may gate
  the shared clock; keep related clocks enabled together when in use.

### 4.2 Reset Driver Usage

In a device tree:

```dts
sys_udma: sys_udma@f9c900000 {
    ...
    clocks = <&ccu CLK_SYS_UDMA>;
    clock-names = "apb";
    resets = <&ccu RST_SYS_UDMA>;
};
```

Standard Linux reset consumer API usage in a peripheral driver:

```c
struct reset_control *rst;

rst = devm_reset_control_get_exclusive(dev, NULL);
if (IS_ERR(rst))
    return dev_err_probe(dev, PTR_ERR(rst), "failed to get reset\n");

/* Enable the clock first, then release the peripheral reset */
ret = clk_prepare_enable(clk);
if (ret)
    return ret;

reset_control_assert(rst);
udelay(10);

ret = reset_control_deassert(rst);
if (ret)
    goto err_clk;
```

For the complete reset consumer API (assert/deassert/reset/status, shared or
exclusive resets, bulk/array helpers and so on), refer to the kernel
documentation:

- `Documentation/driver-api/reset.rst` in the kernel source tree
- <https://docs.kernel.org/driver-api/reset.html>
- Kernel header: `include/linux/reset.h`

Typical sequence:

```text
enable clock -> assert reset (optional) -> deassert reset -> access peripheral
```

### 4.3 `clk_ignore_unused`

The current boot command line contains `clk_ignore_unused`. This tells the
kernel not to disable clocks that have no consumer at late init. Keep this in
mind when investigating why a clock remains enabled in `clk_summary`.

## 5. Debugging

### 5.1 Inspect the Clock Tree

Debug information is provided through `debugfs`. Mount it first if it is not
already mounted:

```sh
mount -t debugfs none /sys/kernel/debug
```

Then read the clock summary:

```sh
cat /sys/kernel/debug/clk/clk_summary
```

Example output (real T0 EVB output):

```text
                                 enable  prepare  protect                                duty  hardware                            connection
   clock                          count    count    count        rate   accuracy phase  cycle    enable   consumer                         id
---------------------------------------------------------------------------------------------------------------------------------------------
 sys_clk                             10      10       0        200000000   0          0     50000      Y   deviceless                      no_connection_id
    opamp_clk_i                      0       0        0        200000000   0          0     50000      N      deviceless                      no_connection_id
    pvd_clk_i                        0       0        0        200000000   0          0     50000      Y      deviceless                      no_connection_id
    acc_udma1_clk_i                  1       1        0        200000000   0          0     50000      Y      f9c920000.acc_udma1             no_connection_id
    acc_udma0_clk_i                  1       1        0        200000000   0          0     50000      Y      f9c910000.acc_udma0             no_connection_id
    sys_udma_clk_i                   1       1        0        200000000   0          0     50000      Y      f9c900000.sys_udma              no_connection_id
    iomux_clk_i                      0       0        0        200000000   0          0     50000      Y      deviceless                      no_connection_id
    lgpio0_clk_i                     0       0        0         50000000   0          0     50000      Y      deviceless                      no_connection_id
```

Rows with a consumer such as `f9c910000.acc_udma0` are clocks held by a
driver (`enable_count = 1`). Rows with `deviceless` and count 0 are not
requested by any Linux driver.

Fields:

- `enable_count`: number of consumers that enabled the clock
- `prepare_count`: number of prepared consumers
- `protect_count`: number of consumers that prevent rate/parent changes
- `rate`: current frequency in Hz
- `accuracy`: clock accuracy in ppm
- `phase`: clock phase
- `duty cycle`: duty cycle configuration
- `hardware enable`: actual CCU gate state (`Y`/`N`); see section 5.1 note below
- `consumer`: device holding the clock, or `deviceless`
- `connection id`: consumer clock name (`clock-names` entry)
- Parent/child relationships are shown by indentation

> Note
>
> `hardware enable` is read from the CCU gate register when the clock driver
> implements `.is_enabled`. Clocks without `.enable` (fixed clocks, muxes,
> PLLs) show `Y`, and clocks with `.enable` but no `.is_enabled` show `?`.

When a new peripheral driver is added, check `clk_summary` after the device
probes to confirm that its clocks behave as expected:

- the expected clock appears in the `consumer` column with the device name
  and the correct `clock-names` entry in `connection id`;
- `enable_count` and `prepare_count` are non-zero while the device is active;
- `hardware enable` is `Y`;
- `rate` matches the requested or expected frequency (remember that divider
  rounding and `max_rate` clamping can make the actual rate lower).

If the clock still shows `deviceless` with count 0, the driver probably does
not call `clk_get()` / `clk_prepare_enable()`. If `hardware enable` is `Y`
with count 0, the gate may be left open by the bootloader or shared with
another clock.

### 5.2 Boot log

A successfully probed CCU prints:

```text
nuclei-ccu f9c880000.clock-controller: Nuclei CCU registered, 164 clock slots
```

Common probe errors:

| Message | Meaning |
| --- | --- |
| `Failed to register PLL clocks` | PLL registration failed |
| `Failed to register MUX clocks` | Mux registration failed |
| `Failed to register gated dividers` | Gated divider registration failed |
| `Failed to add clock provider` | `of_clk_hw_onecell_get` provider registration failed |
| `Failed to register reset controller` | Reset controller registration failed (CCU still works) |

## 6. Known Limitations

- PLL register write/`set_rate` is not implemented; PLL configuration is
  fixed at boot.
- Clock source switching does not implement a hardware clock synchronization
  sequence. Avoid switching active clock parents.
- Some gate bits are shared by multiple clocks; gating one may affect its
  paired clock.
- Not every `CLK_*` ID in `nuclei-clock.h` is currently populated in the
  driver tables (for example `basic_timer0`, cryptographic clocks, `TRNG0`,
  `BROM`, `SAI0_S3_INTF`, `MUX_EFUSE`, `MUX_CTC`). Verify the driver tables
  before using those IDs.
- The CTC clock descriptors reference parent `mux_ctc`; verify that the
  corresponding mux is registered before enabling CTC clocks.

## 7. References

- Hardware user guide: Reset and Clock Unit
  - English: <https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/clock_reset.html>
  - 中文: <https://doc.nucleisys.com/ecochip_t0/zh_CN/html/user_guide/clock_reset.html>
- Clock IDs: `linux/include/dt-bindings/clock/nuclei-clock.h`
- Reset IDs: `linux/include/dt-bindings/reset/nuclei-reset.h`
- Driver source: `linux/drivers/clk/nuclei/`
- Board DTS example: `conf/t0soc/nuclei_rv64imafdc.dts`
