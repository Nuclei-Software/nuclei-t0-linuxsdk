# Nuclei SAI Driver User Guide

## 1. Module Introduction

The Nuclei SAI driver is an ASoC (ALSA System on Chip) CPU DAI driver located in
`linux/sound/soc/nuclei/`. It is selected by `CONFIG_SND_SOC_NUCLEI_SAI` and
consists of two modules:

- `nuclei_sai.c` — the parent controller driver. It owns the shared clocks and
  reset line and enumerates the child sub-blocks. Compatible string:
  `nuclei,sai-v1`.
- `nuclei_sai_sub.c` — the A/B sub-block CPU DAI driver. Each sub-block registers
  an ASoC component and a dmaengine PCM instance. Compatible strings:
  `nuclei,sai-sub-a` and `nuclei,sai-sub-b`.

Main features:

- I2S master/slave operation on each sub-block; exactly one of playback or
  capture is selected per sub-block.
- 4-byte sample containers only: `S24_LE` and `S32_LE`. The FIFO is 32 bits
  wide, so `S16_LE` is not supported.
- Sample rates from 8 kHz to 192 kHz, 1–16 channels, TDM 1–16 slots with a
  16- or 32-bit slot width; the frame length must not exceed 256 bits.
- MCLK is generated as 256 × fs from the SAI source clock; the divider is either
  calculated automatically or given by `nuclei,mck-div` (1–63).
- Synchronization groups: a sub-block can reference a sync parent through
  `nuclei,sync-parent` to share MCLK/SCK/FS. The client always runs as a slave
  and uses an internal sync input (`nuclei,syncin`, 0–3). Chained sync parents
  are not supported.
- DMA via `snd_dmaengine_pcm`: samples move through the 32-bit `FIFO_RDAT`
  register with 4-byte transfers and a fixed maximum burst of 1; the number of
  periods is constrained to exactly 2.
- Optional interrupt handling for overrun/underrun (`OVRUDR`); a transmit
  underrun flushes the FIFO before the stream continues.
- Register dumps on start/stop via `dev_info`, useful for bring-up.

## 2. DTS Configuration

### 2.1 Pin multiplexing

```dts
pinctrl_sai0_s0_a: sai0-s0-a-grp {
    nuclei,pins = <
        PAD_LS(16, 0, SAI0_S0_A_FS)
        PAD_LS(17, 0, SAI0_S0_A_SCK)
        PAD_LS(12, 0, SAI0_S0_A_SD0)
        PAD_LS(18, 0, SAI0_S0_A_MCLK)
    >;
};

/* Sub-block A owns MCLK/SCK/FS of the sync group; B only has SD0 */
pinctrl_sai0_s0_b: sai0-s0-b-grp {
    nuclei,pins = <
        PAD_LS(34, 1, SAI0_S0_B_SD0)
    >;
};
```

### 2.2 Parent controller node

```dts
sai0: sai@f9c230000 {
    compatible = "nuclei,sai-v1";
    reg = <0xf 0x9c230000 0x0 0x100>;
    clocks = <&ccu CLK_SAI0>, <&ccu CLK_SAI0_S0_INTF>;
    clock-names = "sai", "intf";
    assigned-clocks = <&ccu CLK_MUX_SAI_S0>, <&ccu CLK_SAI0_S0_INTF>;
    assigned-clock-parents = <&sys_pll_div2>;
    assigned-clock-rates = <0>, <50000000>;
    resets = <&ccu RST_SAI0>;
    reset-names = "sai";
    #address-cells = <2>;
    #size-cells = <2>;
    ranges;
    status = "okay";
```

Property description:

| Property | Description |
| --- | --- |
| `compatible` | Must be `nuclei,sai-v1`. |
| `reg` | Parent register block (`0x100` in the example). Child sub-blocks have their own register windows. |
| `clocks` / `clock-names` | `sai` is the SAI kernel clock; `intf` is the interface clock used as the source for MCLK and also read by the child drivers. |
| `resets` / `reset-names` | Optional; named `sai`. Deasserted during probe and asserted on remove. |
| `#address-cells` / `#size-cells` / `ranges` | Required so that the child sub-block address windows are translated correctly. |

### 2.3 Sub-block nodes

```dts
    sai0_a: sub-block@f9c230000 {
        compatible = "nuclei,sai-sub-a";
        reg = <0xf 0x9c230000 0x0 0x1000>;
        interrupt-parent = <&plic0>;
        interrupts = <52>;
        pinctrl-names = "default";
        pinctrl-0 = <&pinctrl_sai0_s0_a>;
        dmas = <&acc_udma0 1 37>;
        dma-names = "rx";
        nuclei,capture;
        nuclei,port = <0>;
        #sound-dai-cells = <0>;
        status = "okay";
    };

    sai0_b: sub-block@f9c231000 {
        compatible = "nuclei,sai-sub-b";
        reg = <0xf 0x9c231000 0x0 0x1000>;
        pinctrl-names = "default";
        pinctrl-0 = <&pinctrl_sai0_s0_b>;
        dmas = <&acc_udma0 1 34>;
        dma-names = "tx";
        nuclei,playback;
        nuclei,port = <0>;
        nuclei,syncin = <1>;
        nuclei,sync-parent = <&sai0_a>;
        #sound-dai-cells = <0>;
        status = "okay";
    };
};
```

Property description:

| Property | Description |
| --- | --- |
| `compatible` | `nuclei,sai-sub-a` or `nuclei,sai-sub-b`; selects the DAI name (`nuclei-sai-a-*`, `nuclei-sai-b-*`). |
| `reg` | Register window of the sub-block (`0x1000`). It must contain `FIFO_RDAT` at offset `0x14`, used as the DMA address. |
| `nuclei,playback` / `nuclei,capture` | Boolean; exactly one must be present. The DAI exposes only that direction. |
| `dmas` / `dma-names` | DMA channel with name `tx` (playback) or `rx` (capture). Transfers are 4 bytes wide. |
| `interrupts` | Optional. When present, overrun/underrun is reported and cleared by the handler. |
| `nuclei,port` | Optional, `0`–`3` (default `0`): maps to `PORTN` in `AUDIOCTRL`. |
| `nuclei,sync-parent` | Optional phandle to another sub-block that supplies MCLK/SCK/FS. The client then runs as a slave. Chains are rejected. |
| `nuclei,syncin` | Optional, `0`–`3`: internal sync input of the client. Requires `nuclei,sync-parent`. |
| `nuclei,mck-div` | Optional, `1`–`63`: fixed MCLK divider. If absent, the divider is calculated from the source clock. |
| `#sound-dai-cells` | Must be `<0>` for `simple-audio-card`. |

### 2.4 Sound card

```dts
sound {
    compatible = "simple-audio-card";
    simple-audio-card,name = "nuclei-ak4619";
    #address-cells = <1>;
    #size-cells = <0>;
    simple-audio-card,mclk-fs = <256>;

    simple-audio-card,dai-link@0 {
        reg = <0>;
        format = "i2s";
        bitclock-master = <&sai_b_dai>;
        frame-master = <&sai_b_dai>;

        sai_b_dai: cpu {
            sound-dai = <&sai0_b>;
            dai-tdm-slot-num = <2>;
            dai-tdm-slot-width = <32>;
        };
        codec {
            sound-dai = <&ak4619>;
            system-clock-frequency = <12288000>;
        };
    };

    simple-audio-card,dai-link@1 {
        reg = <1>;
        format = "i2s";
        bitclock-master = <&sai_a_dai>;
        frame-master = <&sai_a_dai>;

        sai_a_dai: cpu {
            sound-dai = <&sai0_a>;
            dai-tdm-slot-num = <2>;
            dai-tdm-slot-width = <32>;
        };
        codec_a_dai: codec {
            sound-dai = <&ak4619>;
            system-clock-frequency = <12288000>;
        };
    };
};
```

The AK4619 codec is slave-only, so the CPU DAIs are declared as clock masters.
The fact that sub-block B follows A is handled by `nuclei,sync-parent`, not by
the card node. `mclk-fs = <256>` makes the card request a 256 × fs MCLK from the
CPU DAI (e.g. 12.288 MHz at 48 kHz).

## 3. Kernel Configuration

Enable the following options in the kernel configuration
(`conf/t0soc/linux_rv64imafdc_defconfig`, or through `make menuconfig`):

```
CONFIG_SOUND=y
CONFIG_SND=y
CONFIG_SND_PCM=y
CONFIG_SND_SOC=y
CONFIG_SND_DMAENGINE_PCM=y
CONFIG_SND_SOC_GENERIC_DMAENGINE_PCM=y
CONFIG_SND_SIMPLE_CARD=y
CONFIG_SND_SOC_NUCLEI_SAI=y
CONFIG_SND_SOC_AK4619=y
```

Menu path: `Device Drivers -> Sound card support -> Advanced Linux Sound
Architecture -> ALSA for SoC audio support -> Nuclei SoC audio support ->
Nuclei SAI interface support`. A DMA engine driver (`CONFIG_DMADEVICES`) must
also be enabled for the `dmas` channels used by the sub-blocks.

Userspace tools such as `aplay`, `arecord` and `speaker-test` come from
`alsa-utils`.

## 4. Test Method

Check that the sound card and its PCM devices have been registered:

```sh
# aplay -l
**** List of PLAYBACK Hardware Devices ****
card 0: nucleiak4619 [nuclei-ak4619], device 0: nuclei-ak4619 ...
  Subdevices: 1/1
  Subdevice #0: subdevice #0

# arecord -l
**** List of CAPTURE Hardware Devices ****
card 0: nucleiak4619 [nuclei-ak4619], device 1: nuclei-ak4619 ...
  Subdevices: 1/1
  Subdevice #0: subdevice #0
```

Play a stereo 48 kHz / 24-bit-in-32-bit tone (device 0 is the playback link):

```sh
# speaker-test -D hw:0,0 -c 2 -r 48000 -F S24_LE
```

Record five seconds from the capture link (device 1) and play the file back:

```sh
# arecord -D hw:0,1 -f S24_LE -r 48000 -c 2 -d 5 rec.wav
# aplay -D hw:0,0 -f S24_LE rec.wav
```

The driver prints its register dump when a stream starts and stops, which can
be checked with:

```sh
# dmesg | grep -i sai
nuclei-sai-b-playback ... SAI start audio=... ckcfg=... gen0=... gen1=... fifo=... int=...
nuclei-sai-a-capture ... SAI stop audio=... fifo=... int=...
```

Use `S32_LE` if the application cannot supply 24-bit containers. The card name
seen by ALSA may be normalized (for example `nucleiak4619`); `hw:0,0` and
`hw:0,1` refer to card 0 devices 0 and 1, but confirm the numbering with
`aplay -l` if more sound cards are present.

## 5. Notes

- **Sample format is limited to 4-byte containers.** Only `S24_LE` and `S32_LE`
  are accepted. `S16_LE` packs two samples per 32-bit FIFO word and is rejected.
- **The number of periods is fixed to two.** The driver adds a
  `SNDRV_PCM_HW_PARAM_PERIODS` min/max constraint of `2`; applications must use
  two periods.
- **Synchronization group rules.** A sub-block with `nuclei,sync-parent` is
  always a slave and ignores the card's clock-master declaration, because only
  the sync parent drives the shared pins. The parent must be a sub-block that is
  not itself a client. `nuclei,syncin` is only valid together with
  `nuclei,sync-parent`.
- **Shared parameters must match.** All streams in a sync group must use the
  same slots, slot width, slot mask, sample width and rate; a mismatch returns
  `-EBUSY`. Reconfiguration while a stream is running is also rejected.
- **Direction is fixed at probe time.** Each sub-block must declare exactly one
  of `nuclei,playback` or `nuclei,capture`; the DAI exposes only that stream.
- **Frame length ceiling.** `slots × slot_width` must be at most 256 bits
  because the `FRL` field is 8 bits wide. Slot count is 1–16 and slot width is
  16 or 32 bits.
- **MCLK generation.** MCLK is 256 × fs. With `nuclei,mck-div` the divider is
  fixed (1–63); otherwise it is rounded from the source clock. If the source
  clock is not an integer multiple of MCLK, a warning is printed and the actual
  MCLK differs from the requested one. A slave sub-block sets `NOMCK`.
- **Clock and reset are owned by the parent.** `sai` and `intf` clocks are
  prepared/enabled by the parent driver; the child reads the `intf` rate as the
  MCLK source. The optional reset named `sai` is deasserted at probe.
- **Interrupts are optional.** Without an interrupt the driver still moves data
  via DMA, but overrun/underrun events are not reported or automatically
  cleared. A TX underrun flushes the FIFO so the stream does not stay silent.
- **Pin multiplexing.** The sync parent owns MCLK/SCK/FS pads; clients only need
  their SD0 pad. Check that the pads in `pinctrl_sai0_s0_a` / `pinctrl_sai0_s0_b`
  are not shared with another function.
- **Codec configuration.** The example uses the AK4619 on I2C with
  `system-clock-frequency = <12288000>`. Make sure the codec driver is enabled
  and the I2C bus node is `okay`.
