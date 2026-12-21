# CANFD Driver User Guide

## 1. Module Introduction

The NUCLEI CANFD (XKAN) driver is a SocketCAN driver located in
`linux/drivers/net/can/nuclei_canfd/`. It consists of two modules:

- `nuclei_canfd.c` — the controller core (register access, Message RAM layout,
  bit timing, TX/RX, interrupt and error handling). It is selected by
  `CONFIG_CAN_NUCLEI_CANFD`.
- `nuclei_canfd_platform.c` — the platform-device glue that maps the register
  block and the Message RAM, gets clocks/reset/IRQ and registers the network
  device. It is selected by `CONFIG_CAN_NUCLEI_CANFD_PLATFORM`.

Main features:

- Compatible string: `nuclei,n_canfd`.
- Classical CAN (2.0A/2.0B) and CAN FD with bit rate switch (BRS).
- Control modes: loopback, listen-only, one-shot, bus error reporting, CAN FD.
- RX is handled with NAPI from RX FIFO 0; if no interrupt is described in the
  device tree, the driver falls back to 1 ms hrtimer polling.
- Internal timestamp generation, local echo (`IFF_ECHO`), optional PHY
  transceiver (`of_can_transceiver`), runtime PM and suspend/resume support.
- Error handling: error warning / error passive / bus-off state changes,
  protocol (LEC) errors, RX FIFO overflow and arbitration lost.

Each controller instance is exposed as a standard SocketCAN network device
(`can0`, `can1`, `can2`), so `ip`, `candump`, `cansend` and other `can-utils`
tools can be used directly.

## 2. DTS Configuration

### 2.1 Pin multiplexing

```dts
pinctrl_canfd0: canfd0grp {
    nuclei,pins = <
        PAD_LS(12, 0, XKAN0_TX)
        PAD_LS(13, 0, XKAN0_RX)
    >;
};
```

### 2.2 Controller node

```dts
canfd0: canfd@f9c270000 {
    compatible = "nuclei,n_canfd";
    /* CANFD register block and Message RAM (configuration RAM) */
    reg = <0xf 0x9c270000 0x0 0x1000>, <0xf 0x9e080000 0x0 0x2000>;
    reg-names = "n_canfd", "message_ram";
    pinctrl-names = "default";
    pinctrl-0 = <&pinctrl_canfd0>;
    interrupt-parent = <&plic0>;
    interrupts = <31>;
    interrupt-names = "n_canfd_int";
    clocks = <&ccu CLK_XKAN0>, <&ccu CLK_XKAN0_INTF>;
    clock-names = "icb_clk", "canfd_ker_clk";
    assigned-clocks = <&ccu CLK_XKAN0>, <&ccu CLK_XKAN0_INTF>;
    assigned-clock-rates = <100000000>, <100000000>;
    resets = <&ccu RST_XKAN0>;
    nuclei,mram-cfg = <0x0 1 0 32 0 0 2 2>;      /* Message RAM configuration */
    nuclei,filter-cfg = <0x0 0 0 0 0 0x7FF 0>;   /* Filter configuration */
    status = "okay";
};
```

Property description:

| Property | Description |
| --- | --- |
| `compatible` | Must be `nuclei,n_canfd`. |
| `reg` / `reg-names` | `n_canfd` is the register block; `message_ram` is the shared Message RAM used for filters, RX FIFOs/buffers and TX buffers. |
| `interrupt-names` | The driver requests the IRQ by name `n_canfd_int`. If it is missing, hrtimer polling is used instead. |
| `clocks` / `clock-names` | `icb_clk` is the bus clock; `canfd_ker_clk` is the CAN kernel clock used to calculate the bit timing. |
| `assigned-clock-rates` | Sets the clock rates; the kernel clock frequency is what `can.clock.freq` reports to the bit timing calculator. |
| `resets` | Optional. If present, the controller is reset during probe. |
| `nuclei,mram-cfg` | Message RAM layout, 8 cells (see below). Required; probe fails without it. |
| `nuclei,filter-cfg` | Standard/extended filter entry, 7 cells (see below). Optional; if absent, the driver accepts all standard IDs (`0x000`–`0x7FF`) into RX FIFO 0. |

### 2.3 `nuclei,mram-cfg`

```
nuclei,mram-cfg = <offset std_num ext_num rxf0_num rxf1_num rxb_num txe_num txb_num>;
```

| Cell | Meaning |
| --- | --- |
| 0 | Start offset of the standard filter list, in 32-bit words. |
| 1 | Number of standard filter elements (4 bytes each). |
| 2 | Number of extended filter elements (8 bytes each). |
| 3 | Number of RX FIFO 0 elements (72 bytes each). |
| 4 | Number of RX FIFO 1 elements (72 bytes each). |
| 5 | Number of dedicated RX buffer elements (72 bytes each). |
| 6 | Number of TX event FIFO elements. |
| 7 | Number of TX buffer elements (72 bytes each); also used as the TX/echo queue depth of the network device. |

The remaining section offsets are derived by the driver from these numbers, so
only the first cell is an absolute offset. The example
`<0x0 1 0 32 0 0 2 2>` means: 1 standard filter, no extended filter,
32 RX FIFO 0 elements, no RX FIFO 1 / RX buffer, 2 TX event FIFO elements and
2 TX buffers.

### 2.4 `nuclei,filter-cfg`

```
nuclei,filter-cfg = <filter_idx filter_type id_type filter_config id1 id2 rx_buffer_index>;
```

| Cell | Meaning | Values |
| --- | --- | --- |
| 0 | Filter index in the filter list | `0` for the first entry |
| 1 | Filter type | `0x00000000` range, `0x40000000` dual, `0x80000000` mask |
| 2 | ID type | `0x00000000` standard, `0x40000000` extended |
| 3 | Destination | `0x00000000` RX FIFO 0, `0x40000000` RX FIFO 1, `0x80000000` dedicated RX buffer |
| 4 | First ID / mask | e.g. `0x000` |
| 5 | Second ID / mask | e.g. `0x7FF` |
| 6 | RX buffer index | Only used when the destination is a dedicated RX buffer |

The example `<0x0 0 0 0 0 0x7FF 0>` configures filter 0 as a standard-ID range
filter (`0x000`–`0x7FF`) that delivers frames to RX FIFO 0.

## 3. Kernel Configuration

Enable the following options in the kernel configuration
(`conf/t0soc/linux_rv64imafdc_defconfig`, or through `make menuconfig`):

```
CONFIG_CAN=y
CONFIG_CAN_DEV=y
CONFIG_CAN_CALC_BITTIMING=y
CONFIG_CAN_NETLINK=y
CONFIG_CAN_RX_OFFLOAD=y
CONFIG_CAN_NUCLEI_CANFD=y
CONFIG_CAN_NUCLEI_CANFD_PLATFORM=y
```

Menu path: `Networking support -> CAN bus subsystem support -> CAN Device
Drivers -> NUCLEI CANFD support` and `NUCLEI CANFD support for io-mapped
devices`.

`can-utils` is required for the test commands; it is enabled in the rootfs
configuration with:

```
BR2_PACKAGE_CAN_UTILS=y
```

## 4. Test Method

Check that the interface has been registered (the driver prints
`nuclei_canfd_platform device registered (irq=..., version=...)` during probe):

```sh
# ifconfig -a
can0      Link encap:UNSPEC  HWaddr 00-00-00-00-00-00-00-00-00-00-00-00-00-00-00-00
          UP RUNNING NOARP  MTU:16  Metric:1
          RX packets:11 errors:0 dropped:0 overruns:0 frame:0
          TX packets:0 errors:0 dropped:0 overruns:0 carrier:0
          collisions:0 txqueuelen:10
          RX bytes:69 (69.0 B)  TX bytes:0 (0.0 B)
          Interrupt:18
```

Configure the bit rate and start the interface. The interface must be down
when the bit timing is changed:

```sh
# ip link set can0 down
# ip link set can0 type can bitrate 1000000 loopback on   /* 1 Mbit/s, CAN 2.0A, internal loopback */
# ip link set can0 up
```

Show the node details and the negotiated bit timing:

```sh
# ip -details link show can0
```

Dump received frames in the background and send test frames:

```sh
# candump can0 &

# cansend can0 123#5a5a5a5a
  can0  123   [4]  5A 5A 5A 5A
# cansend can0 123#7e7e7e7e7e
  can0  123   [5]  7E 7E 7E 7E 7E
# cansend can0 535#1234567887654321
  can0  535   [8]  12 34 56 78 87 65 43 21
```

Stop the interface when the test is finished:

```sh
# ip link set can0 down
```

## 5. Notes

- **Bit timing can only be changed while the interface is down.** Always run
  `ip link set can0 down` before `ip link set can0 type can ...`, otherwise
  the command fails with `Device or resource busy`.
- **Loopback mode is self-contained.** With `loopback on` the controller
  receives its own frames, so no external transceiver, termination or second
  node is needed. Without loopback, an external CAN node (or at least proper
  termination) is required, otherwise transmission fails with an ACK error.
- **Only RX FIFO 0 is read by the driver.** RX FIFO 1 and dedicated RX buffers
  are configured in the Message RAM, but the RX path only polls RX FIFO 0.
  Keep `rxf1_num` and `rxb_num` at `0` unless the hardware layout requires
  them, and route filters to RX FIFO 0.
- **Only one filter entry is supported** (`FILTER_CFG_NUM = 1`), and it is
  written only when the standard filter list is allocated
  (`std_num > 0`). A filter with both `id1` and `id2` equal to `0` is skipped.
  If `nuclei,filter-cfg` is absent, the default filter accepts all standard
  IDs into RX FIFO 0.
- **Non-matching frames are accepted.** The global filter is programmed to
  accept non-matching standard and extended frames and to accept remote
  frames, so frames that do not match the configured filter still reach
  RX FIFO 0.
- **Message RAM layout must fit the RAM window.** Offsets are expressed in
  32-bit words, RX/TX elements are 72 bytes, standard filters 4 bytes and
  extended filters 8 bytes. The total size must not exceed the size of the
  `message_ram` resource (`0x2000` in the example); the driver does not
  validate this at probe time. All Message RAM accesses are 32-bit aligned.
- **Payload size is fixed to 64 bytes.** RX and TX elements are programmed with
  the 64-byte data size, which covers both classical CAN and CAN FD frames.
  The interface MTU is 16 for classical CAN and 72 after `fd on`.
- **Bit timing limits.** Nominal: TSEG1 2–256, TSEG2 2–128, SJW up to 128,
  BRP 1–512. Data phase: TSEG1 1–32, TSEG2 1–16, SJW up to 16, BRP 1–32.
  Transceiver delay compensation is only programmed when the data bit rate is
  above 2.5 Mbit/s.
- **Clock rate matters.** `canfd_ker_clk` is the clock used for bit timing
  calculation; make sure `assigned-clock-rates` matches the real frequency,
  otherwise the resulting bit rate is wrong.
- **Interrupt is optional.** If `n_canfd_int` is not found, the driver polls
  the controller every 1 ms with an hrtimer; this works but increases latency.
- **Pin multiplexing.** Check that the pads used by `pinctrl_canfd0` are not
  shared with another function, and that the external transceiver (if any) is
  enabled; the driver supports an optional PHY described in the device tree.
- **Bus-off recovery.** In one-shot mode automatic retransmission is disabled;
  otherwise the controller retransmits automatically. After a bus-off
  condition the interface must be restarted (`ip link set can0 down` then
  `up`).
