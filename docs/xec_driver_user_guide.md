# Nuclei XEC Ethernet Driver User Guide

## 1. Overview

### 1.1 Hardware (XEC)

XEC is a 10/100/1000M Ethernet MAC with an integrated DMA engine. It supports
GMII / RGMII / MII / RMII MAC-PHY interfaces, hardware RX/TX checksum
processing, VLAN tag stripping/insertion, MAC address and multicast hash
filtering, flow control, MIB statistics counters and a Clause 22/45 MDIO
master. Packets are transferred through three descriptor rings in host memory
(RFD, RRD and TPD).

The SoC integrates two instances:

| DT label | SoC block | Base address | PLIC IRQ |
| --- | --- | --- | --- |
| `eth100m` | `XEC GEN20` | `0xf_9c21_0000` | 67 |
| `eth1000m` | `XEC GEN21` | `0xf_9cdc_0000` | 68 |

`eth100m` / `eth1000m` here are device tree labels; the Linux interface name is
assigned in probe order, see 1.3.

The T0 EVB board only provides one Ethernet port: the 1000M port of XEC
GEN21 (on-board RTL8211F PHY + RJ45). The 100M port (XEC GEN20) is not
supported by the T0 EVB by default — using it requires an external PHY and
RJ45 connector.

For the full feature list, descriptor formats and register definitions, refer
to the
[Nuclei T0 ETH user guide](https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/hs_intf/eth.html).

### 1.2 Linux driver

- Source: `linux/drivers/net/ethernet/nuclei/xec.c`
- Kernel option: `CONFIG_NUCLEI_XEC`; compatible string `nuclei,xec`;
  platform driver `nuclei-xec`.
- One `net_device` per controller, usable through the standard Linux network
  tools (`ip`, `ifconfig`, `ethtool`, `/proc/net/dev`, ...).
- Features exposed to the user:
  - 10/100/1000M link with phylib autonegotiation; GMII/RGMII/MII/RMII
    MAC-PHY interface selected by `phy-mode`.
  - TCP/UDP checksum offload on TX and checksum verification on RX, done by
    the MAC.
  - Unicast/broadcast/promiscuous/multicast-hash RX filtering; MAC address
    from the device tree or `ip link set ... address`.
  - Packet and error statistics through `ip -s link` or `/proc/net/dev`.
  - MTU fixed at 1500, no scatter-gather, single queue.

On successful probe the driver prints (XEC GEN21 on the EVB):

```
nuclei-xec f9cdc0000.xec eth0: using GMII interface
Generic PHY f9cdc0000.xec-ffffffff:00: attached PHY driver (mii_bus:phy_addr=f9cdc0000.xec-ffffffff:00, irq=POLL)
nuclei-xec f9cdc0000.xec eth0: XEC mac at 0xf9cdc0000 irq 19
```

The MDIO bus name (`f9cdc0000.xec-ffffffff`) and the Linux IRQ number (`19`)
are assigned by Linux; the `interrupts` value in the device tree is the PLIC
source number (67 for GEN20, 68 for GEN21).

### 1.3 Device tree / Linux interface mapping

| DT label / node | SoC block | Link speed (EVB) | Notes |
| --- | --- | --- | --- |
| `eth100m: xec@f9c210000` | `XEC GEN20` | 100M (10/100M, MII) | Not supported by the T0 EVB by default; an external PHY and RJ45 are required to use this 100M port. |
| `eth1000m: xec@f9cdc0000` | `XEC GEN21` | 1000M (10/100/1000M, GMII) | `phy-mode = "gmii"`, PHY RTL8211F (`@0`), pads fixed in SoC (no pinctrl needed). `status = "okay"` in the EVB device tree. |

Be careful with the difference between the **DT label** and the **Linux
interface name**: Linux numbers Ethernet interfaces in probe order among the
enabled controllers. The EVB device tree enables only the XEC GEN21 node (DT
label `eth1000m`), so it shows up as Linux `eth0`:

```
nuclei-xec f9cdc0000.xec eth0: using GMII interface
```

If both controllers are enabled, XEC GEN20 becomes `eth0` (100M) and XEC
GEN21 becomes `eth1` (1000M). Always confirm the actual name with `ip link` /
`ls /sys/class/net`.

Both controllers can be used at the same time. They are independent devices
(own registers, clocks, IRQ, PHY/MDIO bus and `desc_mem` region) and Linux
exposes them as two separate network interfaces. To use both:

- set `status = "okay"` on `&eth100m` (XEC GEN20) and connect an external
  PHY + RJ45 (see 2.1);
- give each interface a distinct MAC address (`local-mac-address`, see 2.6);
- configure addressing/routing with the standard Linux tools (`ip addr`,
  `ip route`); no special management daemon is required. Avoid configuring
  two default gateways — use different subnets or policy routing instead.

The examples in this guide use `eth0` for the 1000M XEC GEN21 port (default
EVB device tree).

## 2. Device Tree Configuration

### 2.1 Pin multiplexing

The `XEC GEN21` (1000M, DT label `eth1000m`) I/O pads are fixed at SoC level and
are not routed through the IOMUX, so no pinctrl configuration is needed for
it (`&eth1000m` has no `pinctrl-*` properties in the EVB device tree).

The `XEC GEN20` (100M, DT label `eth100m`) pads are multiplexed and are
described in `conf/t0soc/nuclei-t0-pinfunc.h`. The 100M Ethernet is not
supported by the T0 EVB by default: an external PHY and RJ45 must be attached
to these pads to use the 100M port. Example from
`conf/t0soc/nuclei_t0soc_evb.dts`:

```dts
pinctrl_xec0: xecgrp {
    nuclei,pins = <
        PAD16_G0_HS0_XEC_GEN20_MDIO
        PAD17_G0_HS0_XEC_GEN20_MDC
        PAD18_G0_HS0_XEC_GEN20_GMII_TXEN
        PAD21_G0_HS0_XEC_GEN20_GMII_TXD3
        PAD22_G1_HS0_XEC_GEN20_GMII_TXD2
        PAD23_G1_HS0_XEC_GEN20_GMII_TXD1
        PAD24_G1_HS0_XEC_GEN20_GMII_TXD0
        PAD25_G1_HS0_XEC_GEN20_XMII_TXC
        PAD26_G1_HS0_XEC_GEN20_GMII_RXC
        PAD27_G1_HS0_XEC_GEN20_GMII_RXD3
        PAD28_G1_HS0_XEC_GEN20_GMII_RXD2
        PAD29_G1_HS0_XEC_GEN20_GMII_RXD1
        PAD30_G1_HS0_XEC_GEN20_GMII_RXD0
        PAD31_G1_HS0_XEC_GEN20_GMII_RXDV
        PAD32_G1_HS0_XEC_GEN20_GMII_RXER
        PAD33_G1_HS0_XEC_GEN20_GMII_COL
        PAD34_G1_HS0_XEC_GEN20_GMII_CRS
        PAD35_G1_HS0_XEC_GEN20_GMII_TXER
    >;
};
```

In the EVB device tree the group is assigned to `&eth100m` (`pinctrl-0`). No
pinctrl group is needed for `&eth1000m` (XEC GEN21), whose pads are fixed.

### 2.2 Controller nodes

From `conf/t0soc/nuclei_t0soc.dtsi`:

```dts
eth100m: xec@f9c210000 {
    compatible = "nuclei,xec";
    reg = <0xf 0x9c210000 0x0 0x1000>;
    interrupt-parent = <&plic0>;
    interrupts = <67>;
    clocks = <&ccu CLK_XEC_GEN20_SYS>, <&ccu CLK_XEC_GEN20_PTP_REF>, <&ccu CLK_XEC_GEN20_RMII_REF>;
    clock-names = "sys", "ptp_ref", "rmii_ref";
    assigned-clocks = <&ccu CLK_XEC_GEN20_SYS>, <&ccu CLK_XEC_GEN20_PTP_REF>, <&ccu CLK_XEC_GEN20_RMII_REF>;
    assigned-clock-rates = <25000000>, <125000000>, <50000000>;
    resets = <&ccu RST_XEC_GEN20>;
    status = "disabled";
};

eth1000m: xec@f9cdc0000 {
    compatible = "nuclei,xec";
    reg = <0xf 0x9cdc0000 0x0 0x1000>;
    interrupt-parent = <&plic0>;
    interrupts = <68>;
    clocks = <&ccu CLK_XEC_GEN21_SYS>, <&ccu CLK_XEC_GEN21_PTP_REF>, <&ccu CLK_XEC_GEN21_RMII_REF>;
    clock-names = "sys", "ptp_ref", "rmii_ref";
    assigned-clocks = <&ccu CLK_XEC_GEN21_SYS>, <&ccu CLK_XEC_GEN21_PTP_REF>, <&ccu CLK_XEC_GEN21_RMII_REF>;
    assigned-clock-rates = <125000000>, <125000000>, <50000000>;
    resets = <&ccu RST_XEC_GEN21>;
    status = "disabled";
};
```

### 2.3 Board level nodes

From `conf/t0soc/nuclei_t0soc_evb.dts`:

```dts
&eth100m {
    pinctrl-names = "default";
    pinctrl-0 = <&pinctrl_xec0>;
    /*local-mac-address = [00 2b 20 21 03 24];*/
    phy-handle = <&rtl8201f>;
    phy-mode = "mii";
    desc_mem = <&xec0_desc_memory>;
    status = "disabled";

    mdio {
        compatible = "snps,dwmac-mdio";
        #address-cells = <1>;
        #size-cells = <0>;

        rtl8201f: ethernet-phy@1 {
            compatible = "ethernet-phy-ieee802.3-c22";
            reg = <1>;
        };
    };
};

&eth1000m {
    /*local-mac-address = [00 2b 20 21 03 23];*/
    phy-handle = <&rtl8211f>;
    phy-mode = "gmii";
    desc_mem = <&xec1_desc_memory>;
    status = "okay";

    mdio {
        compatible = "snps,dwmac-mdio";
        #address-cells = <1>;
        #size-cells = <0>;

        rtl8211f: ethernet-phy@0 {
            compatible = "ethernet-phy-ieee802.3-c22";
            reg = <0>;
        };
    };
};
```

To use the first controller, set `status = "okay"` on `&eth100m` (with the
pinctrl group and the `mii` PHY as shown). Only enable the controller that
is wired on your board. In the EVB device tree `local-mac-address` is
commented out; see 2.6 for using a fixed MAC address.

### 2.4 Descriptor memory (`desc_mem`)

The driver allocates the TX/RX descriptor rings either from a reserved memory
region referenced by `desc_mem`, or from coherent DMA memory when the property
is absent. The EVB reserves four regions (`conf/t0soc/nuclei_t0soc_evb.dts`):

```dts
reserved-memory {
    #address-cells = <2>;
    #size-cells = <2>;
    ranges;

    xec0_buf_memory: region@7E000000 {
        no-map;
        reg = <0x0 0x7E000000 0x0 0x38000>;
    };

    xec1_buf_memory: region@7E038000 {
        no-map;
        reg = <0x0 0x7E038000 0x0 0x38000>;
    };

    xec0_desc_memory: region@7E070000 {
        no-map;
        reg = <0x0 0x7E070000 0x0 0x8000>;
    };

    xec1_desc_memory: region@7E078000 {
        no-map;
        reg = <0x0 0x7E078000 0x0 0x8000>;
    };
    ...
};
```

Notes:

- Only `desc_mem` is referenced by the driver. The `xec*_buf_memory` regions
  are reserved for other users (RX/TX buffers are allocated with
  `netdev_alloc_skb()` + `dma_map_single()` in normal system memory).
- The descriptor region must be marked `no-map` and large enough for
  `128 * sizeof(TPD) + 256 * sizeof(RFD) + 256 * sizeof(RRD)`
  = `128 * 16 + 256 * 8 + 256 * 8` = 6144 bytes (alignment padding included);
  0x8000 is used on the EVB.
- The driver maps the region with `ioremap()`, so it must not be cacheable
  and must not overlap memory used by Linux.

### 2.5 Property description

| Property | Description |
| --- | --- |
| `compatible` | Must be `nuclei,xec`. |
| `reg` | Controller register block (`0x1000` bytes). |
| `interrupts` / `interrupt-parent` | Single shared interrupt (`67` for eth100m, `68` for eth1000m). |
| `clocks` / `clock-names` | `sys` (required), `rmii_ref` (required, used even for non-RMII modes), `ptp_ref` (optional, kept enabled when present). Probe fails if `sys` or `rmii_ref` is missing. |
| `assigned-clocks` / `assigned-clock-rates` | Set the XEC clock rates: `sys` must be 125 MHz for 1000M and 25 MHz for 10/100M, `rmii_ref` 50 MHz for RMII. |
| `resets` | Optional reset line, asserted for 2 us in probe. |
| `phy-mode` | One of `"gmii"`, `"rgmii"`, `"mii"`, `"rmii"` (plain strings only, no `-id`/`-txid` variants; anything else falls back to `"gmii"`). Programmed into `MAC_CTRL_REG.MII_MODE` (0/1/2/3 = GMII/RGMII/MII/RMII) and passed to `phy_connect()`. |
| `phy-handle` | Optional phandle to the PHY node. Without it the driver attaches to the first PHY found on the MDIO bus. |
| `desc_mem` | Optional phandle to a reserved memory node used for the descriptor rings (see 2.4). |
| `local-mac-address` / `mac-address` | Optional fixed MAC address (see 2.6). The driver reads the station address through `of_get_ethdev_address()`; `mac-address` takes precedence over `local-mac-address`. If neither is valid, a random address is generated on every boot. |
| `pinctrl-names` / `pinctrl-0` | `default` pin group; only needed for XEC GEN20 (see 2.1). Not needed for XEC GEN21, whose pads are fixed in the SoC. |
| `mdio` child node | Optional. When present, its children describe the PHY devices (`ethernet-phy-ieee802.3-c22`, `reg = <phy_addr>`); when absent the MDIO bus is registered without OF population (all addresses probed). |

Clock requirements:

| Clock | Required | Frequency |
| --- | --- | --- |
| `sys` | yes | 125 MHz for 1000M, 25 MHz for 10/100M |
| `rmii_ref` | yes | 50 MHz (RMII reference clock) |
| `ptp_ref` | optional | 125 MHz (PTP reference clock) |

For details see the
[Nuclei T0 ETH user guide](https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/hs_intf/eth.html).

### 2.6 MAC address

By default the EVB device tree leaves `local-mac-address` commented out in
`&eth100m` / `&eth1000m` (`/*local-mac-address = [00 2b 20 21 03 23];*/`). In that
case the driver calls `of_get_ethdev_address()`, and if no valid address is
found a random one is generated on every boot, so the MAC address changes
after each reboot.

To use a fixed MAC address, uncomment or add `local-mac-address` in the
controller node:

```dts
&eth1000m {
    local-mac-address = [00 2b 20 21 03 23];
    ...
};
```

- The value is 6 hex bytes in network byte order, space separated.
- `mac-address` is also accepted and takes precedence over
  `local-mac-address` when both are present (the driver reads the MAC address
  from the device tree only, not from any bootloader environment).
- The address must be a valid unicast address (not all-zero and not
  multicast); otherwise the driver falls back to a random address.
- After changing the DTS, rebuild the DTB and update the DTB used at boot
  (`make bootimages`, then copy the new `boot.zip` / `kernel.dtb` to the SD
  card for SD boot), then reboot. Verify with `ip link show eth0` or
  `cat /sys/class/net/eth0/address` (Linux interface name: `eth0` on the EVB,
  see 1.3).
- The address can also be changed at runtime with
  `ip link set eth0 address 00:2b:20:21:03:23` while the interface is down,
  but that is not persistent.

## 3. Kernel Configuration

Enable the following options in the kernel configuration
(`conf/t0soc/linux_rv64imafdc_defconfig` already contains
`CONFIG_NUCLEI_XEC=y`):

```
CONFIG_NET=y
CONFIG_NETDEVICES=y
CONFIG_NUCLEI_XEC=y
CONFIG_PHYLIB=y
CONFIG_MDIO_BUS=y
CONFIG_MDIO_DEVICE=y
CONFIG_OF_MDIO=y
```

Menu path: `Device Drivers -> Network device support -> Ethernet driver
support -> Nuclei Ethernet MAC`. `CONFIG_NUCLEI_XEC` selects `PHYLIB` and
`CRC32` automatically.

Optional PHY driver: the EVB uses Realtek RTL8211F / RTL8201F. The
defconfig does not enable `CONFIG_REALTEK_PHY`, so these PHYs are driven by
the generic PHY driver (`Generic PHY`, basic 10/100/1000 autonegotiation).
Enable `CONFIG_REALTEK_PHY=y` if you need Realtek-specific features (RGMII
delay configuration, etc.).

After boot, verify the driver:

```sh
# dmesg | grep -i xec
# ls /sys/class/net/
eth0  lo
# cat /sys/class/net/eth0/address
# ip link show
```

The rootfs init script `conf/t0soc/S03net` (installed as
`etc/init.d/S03net`) brings up `lo` and runs `udhcpc -b -R` on every
`eth0`/`eth1` that exists.

## 4. Test Method

On boot the rootfs init script `S03net` brings the interface up and runs
`udhcpc`, so the board automatically gets an IP address from the DHCP server
(router).

### 4.1 Ping test

```sh
# ping <gateway or peer IP>
```

On the peer, run a ping/traffic test in the other direction as well
(both TX and RX paths).

### 4.2 Throughput test

Run `iperf3 -s` on the host and use the board as the client (`<host IP>` is
the server IP):

```sh
# On the host (server side)
iperf3 -s

# On the board (client side), 1000M port
iperf3 -c <host IP>  -t 30                # TCP
iperf3 -c <host IP> -u -b 1000M -t 30    # UDP

# On the board (client side), 100M port
iperf3 -c <host IP>  -t 30                # TCP
iperf3 -c <host IP> -u -b 100M -t 30     # UDP
```

### 4.3 Statistics

Check the counters with `ip -s link show eth0`:

```sh
# ip -s link show eth0
2: eth0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 ...
    RX:  bytes packets errors dropped  missed   mcast
    123456789  85000  0      0       0       0
    TX:  bytes packets errors dropped carrier collsns
    98765432  84000  0      0       0       0
```

Alternatively, `cat /proc/net/dev` lists all interfaces in one raw text file:

```sh
# cat /proc/net/dev
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
  eth0: 123456789  85000    0    0    0     0          0         0  98765432  84000    0    0    0     0       0          0
```

The fields after `eth0:` are: Receive — bytes, packets, errs, drop, fifo,
frame, compressed, multicast; Transmit — bytes, packets, errs, drop, fifo,
colls, carrier, compressed. See the counter table below for how the driver
fills them.

`ethtool -S eth0` is not available (the driver does not implement
`get_strings`/`get_ethtool_stats`); `ethtool eth0` only shows link settings.
Hardware error events are also logged in `dmesg`:

```sh
# dmesg | grep INT_STATUS
```

Counter sources:

| Counter | Source |
| --- | --- |
| `rx_packets` / `rx_bytes` | software counters, one per good packet from the RRD (`PKT_SIZE`) |
| `tx_packets` / `tx_bytes` | MAC MIB counters `MAC_TX_OK` / `MAC_TX_BYTE_CNT` (read-to-clear on TX reclaim) |
| `rx_errors` | RRD `MAC_LAYER_ERR_FLAG != 0` (RX_ER / nibble / CRC error) |
| `rx_dropped` | `netdev_alloc_skb()` failure in the RX path |
| `rx_fifo_errors` | interrupt `RXFIFO_OF` (RX FIFO overflow) |
| `rx_over_errors` | interrupt `RFD_UR` (RFD underrun) |
| `rx_missed_errors` | interrupt `DMAR_TO` (DMA read timeout) |
| `tx_errors` | interrupt `DMAW_TO` / `DMAW_BUS_ERR` / `DMAR_BUS_ERR` |
| `tx_fifo_errors` | MIB `MAC_TX_UNDERRUN` + interrupt `TXF_UR` |
| `tx_aborted_errors` | MIB `MAC_TX_LATE_COL` + `MAC_TX_MULT_COL` |
| `collisions` | MIB `MAC_TX_ABORT_COL` |

Note: the TX MIB counters are read-to-clear and only drained when TX
descriptors are reclaimed, so the TX numbers may not increase while the link
is idle.

## 5. Limitations and Notes

### 5.1 Performance

iPerf3 measurements on T0 SoC boards with the driver in its default
configuration (no tuning), one stream, default iperf3 parameters, and the
SoC system cache (`syscache`) enabled. The 100M and 1000M results were
measured on other T0 SoC boards (not on the T0 EVB, which only has the 1000M
port wired). `syscache` is normally enabled by OpenSBI in
`conf/t0soc/opensbi/customsoc.c` (`nuclei_customsoc_final_init()`, which
enables the system cache when it is present); without `syscache` the
throughput is somewhat lower.

| Link | Controller / PHY mode | Protocol | Throughput | Share of line rate |
| --- | --- | --- | --- | --- |
| 1000M | XEC GEN21, GMII, RTL8211F | TCP | ~270 Mbps | ~27 % |
| 1000M | XEC GEN21, GMII, RTL8211F | UDP | ~220 Mbps | ~22 % |
| 100M | XEC GEN20, MII, RTL8201F | TCP | ~94 Mbps | ~94 % (line rate) |
| 100M | XEC GEN20, MII, RTL8201F | UDP | ~94 Mbps | ~94 % (line rate) |

Observations:

- The 100M results (~94 Mbps, XEC GEN20 with an external PHY + RJ45) are at
  the physical limit of Fast Ethernet (100BASE-TX after Ethernet/IP/TCP
  framing overhead, ~94-95 Mbps), so the MII 100M path is not software
  limited.
- The 1000M results (270 Mbps TCP, 220 Mbps UDP) are far below line rate and
  are limited by the per-packet software processing in the driver (UDP is
  lower than TCP, which shows the cost is per packet), not by the MAC or the
  link.

### 5.2 Other limitations and notes

- **IEEE 1588 PTP is not supported.** Although the XEC hardware provides
  PTP/RTC and timestamp registers, the Linux driver does not implement
  hardware timestamping (no PTP clock / `SO_TIMESTAMPING` support). The
  `ptp_ref` clock is only kept enabled when present because it may share a
  gate bit with the other XEC clocks.
- **No ethtool statistics, register dump, self-test or WOL.** `ethtool`
  covers link settings and driver info; use `ip -s link` or `/proc/net/dev`
  for counters (see 4.3).

## 6. References

- Hardware: [Nuclei T0 ETH (XEC) user guide](https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/hs_intf/eth.html)
- Driver source: `linux/drivers/net/ethernet/nuclei/xec.c`
- Driver Kconfig: `linux/drivers/net/ethernet/nuclei/Kconfig`
- Device tree: `conf/t0soc/nuclei_t0soc.dtsi`, `conf/t0soc/nuclei_t0soc_evb.dts`
- Pinctrl definitions: `conf/t0soc/nuclei-t0-pinfunc.h`
- Network bring-up script: `conf/t0soc/S03net`
- Kernel documentation: `linux/Documentation/networking/`, `linux/Documentation/networking/phy.rst`
