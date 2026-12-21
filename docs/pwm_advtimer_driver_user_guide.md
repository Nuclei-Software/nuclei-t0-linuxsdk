# ADVANCED_TIMER PWM Driver User Guide

## 1. Module Introduction

The Nuclei ADVANCED_TIMER PWM driver is a Linux PWM framework driver located in
`linux/drivers/pwm/pwm-nuclei-advtimer.c`. It is selected by
`CONFIG_PWM_NUCLEI_ADVTIMER` and binds to the compatible string
`nuclei,advtimer-pwm`. Common register definitions are shared with other
ADVANCED_TIMER users through `linux/include/linux/mfd/nuclei-advtimer.h`.

Main features:

- Four PWM output channels (CH1–CH4, `hwpwm` 0–3) sharing one time base
  (prescaler `PSC` and auto-reload register `ARR`).
- Output modes: PWM1 for intermediate duty cycles, force-inactive for a 0%
  duty cycle and force-active for a 100% duty cycle.
- Configurable output polarity (`normal` / `inversed`).
- Optional complementary outputs (CH1N/CH2N/CH3N and the `CO1E`–`CO4E`
  indicators); detected at probe time from the `CCER` register and driven with
  the same polarity as the main output.
- PWM input capture on channel 0 (CH1) using the timer reset mode with the
  `TI1FP1` trigger: IC1 captures the period, IC2 captures the duty cycle.
- Optional reset control, clock gating through the clock framework, full
  register backup/restore around capture, and system suspend/resume support
  with a pinctrl sleep state.
- Standard PWM sysfs interface (`/sys/class/pwm/pwmchipN/`) when
  `CONFIG_PWM_SYSFS` is enabled.

Each channel is exposed as a standard PWM device, so the generic PWM sysfs
interface or in-kernel PWM consumers (`pwm_get()` / `pwm_apply_state()`) can use
it directly.

## 2. DTS Configuration

### 2.1 Pin multiplexing

```dts
pinctrl_advtimer2: advtimer2grp {
    nuclei,pins = <
        PAD_LS(51, 2, ADVANCED_TIMER2_CH1)
        PAD_LS(52, 2, ADVANCED_TIMER2_CH2)
        PAD_LS(53, 2, ADVANCED_TIMER2_CH3)
        PAD_LS(54, 2, ADVANCED_TIMER2_CH4)
        PAD_LS(55, 2, ADVANCED_TIMER2_CH1N)
        PAD_LS(56, 2, ADVANCED_TIMER2_CH2N)
        PAD_LS(57, 2, ADVANCED_TIMER2_CH3N)
    >;
};
```

### 2.2 Controller node

```dts
advtimer2: timer@f9c262000 {
    compatible = "nuclei,advtimer-pwm";
    reg = <0xf 0x9c262000 0x0 0x1000>;
    clocks = <&ccu CLK_ADV_TIMER2>;
    resets = <&ccu RST_ADV_TIMER2>;
    pinctrl-names = "default";
    pinctrl-0 = <&pinctrl_advtimer2>;
    #pwm-cells = <3>;
    status = "okay";
};
```

Property description:

| Property | Description |
| --- | --- |
| `compatible` | Must be `nuclei,advtimer-pwm`. |
| `reg` | A single MMIO register block (`0x1000` in the example). The driver uses `devm_platform_ioremap_resource(pdev, 0)`. |
| `clocks` | Required, single unnamed clock. Its rate from `clk_get_rate()` is the counter input used to calculate the period and duty cycle. Probe fails if the rate is not available. |
| `resets` | Optional. If present, it is asserted for 2 us and then deasserted during probe, and asserted again on driver unbind. |
| `pinctrl-names` / `pinctrl-0` | `default` selects the PWM output pads. An optional `sleep` state is selected on suspend and restored on resume. |
| `#pwm-cells` | Must be `<3>`: `<channel period_ns flags>`, where bit 0 of `flags` selects `PWM_POLARITY_INVERTED`. The driver uses `of_pwm_xlate_with_flags()` with `of_pwm_n_cells = 3`. |

## 3. Kernel Configuration

Enable the following options in the kernel configuration
(`conf/t0soc/linux_rv64imafdc_defconfig`, or through `make menuconfig`):

```
CONFIG_PWM=y
CONFIG_PWM_SYSFS=y
CONFIG_PWM_NUCLEI_ADVTIMER=y
```

Menu path: `Device Drivers -> Pulse-Width Modulation (PWM) Support ->
Nuclei ADVANCED_TIMER PWM support`. `CONFIG_PWM_SYSFS` is enabled by default
when `SYSFS` is enabled, and provides the sysfs test interface below.
`CONFIG_PWM_DEBUG=y` is optional and adds extra state validation.

The driver depends on `RISCV && OF && COMMON_CLK && HAS_IOMEM` and selects
`RESET_CONTROLLER`. It can also be built as a module (`pwm-nuclei-advtimer`).

## 4. Test Method

Check that the PWM chip has been registered. The chip number depends on the
registration order (`pwmchip0` if it is the first one):

```sh
# ls /sys/class/pwm/
pwmchip0
# cat /sys/class/pwm/pwmchip0/npwm
4
```

Export channel 0, set a 1 kHz / 50% waveform and enable it. `period` and
`duty_cycle` are in nanoseconds:

```sh
# cd /sys/class/pwm/pwmchip0
# echo 0 > export
# cd pwm0
# echo 1000000 > period          /* 1 ms = 1 kHz */
# echo 500000 > duty_cycle       /* 50 % */
# echo normal > polarity
# echo 1 > enable
# cat period duty_cycle polarity enable
1000000
500000
normal
1
```

Change the duty cycle and polarity while the channel is enabled:

```sh
# echo 250000 > duty_cycle       /* 25 % */
# echo inversed > polarity
# cat duty_cycle polarity
250000
inversed
```

Use the force modes for a constant level: `duty_cycle = 0` gives a continuously
inactive output, and `duty_cycle = period` gives a continuously active output
(polarity is still applied).

Disable and unexport the channel when the test is finished:

```sh
# echo 0 > enable
# cd ..
# echo 0 > unexport
```

The capture operation (`struct pwm_ops.capture`) is only available to in-kernel
consumers through `pwm_capture()`; there is no standard sysfs attribute for it.

## 5. Notes

- **The time base is shared by all channels.** `PSC` and `ARR` are common to
  CH1–CH4. Changing the period (i.e. the prescaler or `ARR`) while any other
  channel is enabled returns `-EBUSY`. Keep all active channels on the same
  period, or disable the others before changing it.
- **Clock rate matters.** The period and duty cycle are converted to timer
  ticks using `clk_get_rate()`. Make sure the clock node provides the real
  counter frequency; a wrong frequency produces a wrong output frequency, and
  a zero rate makes the driver return `-EINVAL`.
- **Period limits.** After prescaling, the resulting period must be between 2
  and 2^32 counter ticks; out-of-range requests return `-ERANGE`. Very short
  periods cannot be represented because at least two ticks are required.
- **0% and 100% duty cycles are force modes.** They hold the output at a
  constant level instead of generating a PWM waveform. Intermediate values use
  PWM1 mode with the compare value in `CCRx`.
- **Complementary outputs are sampled at probe time.** There is no dedicated
  device tree property: the driver reads `CCER[COxE]` (bits 14–17), which probe
  does not clear. If those bits are not set before the driver loads,
  complementary outputs stay disabled. CH1–CH3 have `CCxNE` enable bits; CH4
  only provides the `CO4E` indicator and no complementary enable bit.
- **Capture works only on channel 0.** Any other channel returns `-EINVAL`.
  All PWM outputs must be disabled first (`CCER.CCXE` clear), otherwise
  capture returns `-EBUSY`. The driver configures PWM input mode (IC1 rising =
  period, IC2 falling = duty, counter reset on TI1FP1), waits up to the
  requested timeout, rejects overrun/overflow captures with `-EOVERFLOW`, and
  restores every modified register afterwards.
- **Suspend requires all channels to be idle.** `suspend()` returns `-EBUSY`
  if any channel is still enabled; it then selects the pinctrl `sleep` state.
  `resume()` selects the `default` state.
- **Pin multiplexing.** Check that the pads used by the pinctrl group are not
  shared with another function, and that the complementary pads (CH1N/CH2N/
  CH3N) are routed when complementary outputs are used.
- **Reset is optional.** Without a `resets` property the driver simply skips
  the reset sequence; the timer still needs a valid clock to operate.
