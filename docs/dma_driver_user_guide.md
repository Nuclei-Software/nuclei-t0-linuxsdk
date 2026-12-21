# Nuclei T0 DMA (DMAMUX) Driver Guide

## 1. Overview

### 1.1 Hardware (DMAMUX)

The SoC DMA subsystem (DMAMUX) contains several independent controllers (see
the [Nuclei T0 DMAMUX documentation](https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/dmamux.html)):

| Controller | mem2mem channels | peripheral channels | Notes |
| --- | --- | --- | --- |
| `sys_udma` | 8 | 0 | System-domain memory-to-memory DMA. |
| `acc_udma0` | 2 | 13 | Access-domain DMA with peripheral request mux; `dma-ctrl-id = 0`. |
| `acc_udma1` | 2 | 12 | Access-domain DMA with peripheral request mux; `dma-ctrl-id = 1`. |
| `hsm_udma` | 4 | 4 | HSM domain DMA; not used by Linux. |
| `flt_udma` | 0 | 3 | Accelerator DMA; not supported by Linux. |

Hardware details relevant to the driver:

- **sys_udma** moves data between memory and memory through separate read
  and write ICB master ports, so it can operate concurrently with other bus
  masters; its 8 mem2mem channels are exposed as `dma-memcpy = <8>` with no
  peripheral channels (`dma-channels = <0>`).
- **ACC_UDMA0/ACC_UDMA1** provide both mem2mem and peripheral-to-memory /
  memory-to-peripheral transfers. Each peripheral request line
  `pmem_tran_reqN` is selected through a mux controlled by a peripheral-select
  value, i.e. a peripheral connection is identified by the pair
  `(physical channel, peripheral select)`. The hardware DMAMUX connection
  tables list the `req` / `ack` / `len` signals of every peripheral (USART,
  I2C, QSPI, SAI, ADC, DAC, DFSDM, advanced timers, CORDIC, SWPMI, SPDIFRX).

### 1.2 Linux driver

- Source: `linux/drivers/dma/nuclei-dma.c`.
- Kernel option: `CONFIG_NUCLEI_DMA`; platform driver name `nuclei-dmac`;
  compatible string `nuclei,dmac`.
- Supported controllers: `sys_udma`, `acc_udma0`, `acc_udma1`. 
- Each controller node registers up to two `dma_device` instances:
  - `ddev_memcpy` — memory-to-memory copy engine (`DMA_MEMCPY` capability).
  - `ddev_slave` — peripheral (PA-to-MEM / MEM-to-PA) engine (`DMA_SLAVE` and
    `DMA_CYCLIC` capabilities).
- Main features:
  - mem2mem: bus widths 1/2/4/8 bytes advertised; internally uses 16-byte
    width, burst 16; requests larger than `DMAC_MEM_MAX_TRANS_SIZE`
    (`0x1FFFF00` bytes) are split into multiple descriptors.
  - peripheral: scatter-gather (`device_prep_slave_sg`) and cyclic
    (`device_prep_dma_cyclic`, double buffer only) transfers with a
    per-request peripheral select value.
  - Virtual channels are managed by `virt-dma`; each virtual channel is bound
    to a physical channel on first transfer (`nuclei_dmac_find_free_pchan`).
  - One shared interrupt per controller; a tasklet handles full-transfer,
    half-transfer and transfer-error interrupts (`FTI` / `HTI` / `ETI`).
  - `dma-noncoherent` is declared at the SoC root node; clients must map
    buffers with the DMA API.
- Driver prints during probe:
  ```
  nuclei-dmac f9c910000.acc_udma0: dma mem channels 2, pa channels 13, dma requests 103
  nuclei-dmac f9c910000.acc_udma0: NUCLEI DMAC driver (103 vchan) (15 pchan)
  ```

### 1.3 Controller / dmaengine device mapping

`dma_async_device_register()` assigns device names (`dma0`, `dma1`, ...) in
probe order. In the current SoC configuration (and probe order) the mapping is:

| Channel name | Controller | Type |
| --- | --- | --- |
| `dma0chan0` – `dma0chan7` | `sys_udma` | mem2mem (8) |
| `dma1chan0` – `dma1chan1` | `acc_udma0` | mem2mem (2) |
| `dma2chan0` – `dma2chan12` | `acc_udma0` | peripheral (13) |
| `dma3chan0` – `dma3chan1` | `acc_udma1` | mem2mem (2) |
| `dma4chan0` – `dma4chan11` | `acc_udma1` | peripheral (12) |

`dmatest` accepts these `dmaXchanY` names in its `channel` parameter.

## 2. Device Tree Configuration

### 2.1 Controller nodes

From `conf/t0soc/nuclei_t0soc.dtsi` (the SoC root also declares
`dma-noncoherent;`):

```dts
sys_udma: sys_udma@F9C900000 {
    compatible = "nuclei,dmac";
    #dma-cells = <2>;
    reg = <0xf 0x9C900000 0x0 0x1000>;
    interrupt-parent = <&plic0>;
    interrupts = <94>;
    clocks = <&ccu CLK_SYS_UDMA>;
    clock-names = "apb";
    resets = <&ccu RST_SYS_UDMA>;
    /* dma channel for mem2mem */
    dma-memcpy = <8>;
    /* dma channel for pa2mem */
    dma-channels = <0>;
    dma-requests = <8>;
    status = "okay";
};

acc_udma0: acc_udma0@f9c910000 {
    compatible = "nuclei,dmac";
    #dma-cells = <2>;
    reg = <0xf 0x9c910000 0x0 0x1000>;
    interrupt-parent = <&plic0>;
    interrupts = <110>;
    clocks = <&ccu CLK_ACC_UDMA0>;
    clock-names = "apb";
    resets = <&ccu RST_ACC_UDMA0>;
    dma-ctrl-id = <0>;
    /* dma channel for mem2mem */
    dma-memcpy = <2>;
    /* dma channel for pa2mem */
    dma-channels = <13>;
    dma-requests = <103>;
    status = "okay";
};

acc_udma1: acc_udma1@f9c920000 {
    compatible = "nuclei,dmac";
    #dma-cells = <2>;
    reg = <0xf 0x9c920000 0x0 0x1000>;
    interrupt-parent = <&plic0>;
    interrupts = <112>;
    clocks = <&ccu CLK_ACC_UDMA1>;
    clock-names = "apb";
    resets = <&ccu RST_ACC_UDMA1>;
    dma-ctrl-id = <1>;
    /* dma channel for mem2mem */
    dma-memcpy = <2>;
    /* dma channel for pa2mem */
    dma-channels = <12>;
    dma-requests = <94>;
    status = "okay";
};
```

Property description:

| Property | Description |
| --- | --- |
| `compatible` | Must be `nuclei,dmac`. |
| `#dma-cells` | Must be `<2>`. |
| `reg` | Controller register block (`0x1000` bytes). |
| `interrupts` | Single shared controller interrupt (mem2mem + peripheral channels). |
| `clocks` / `clock-names` | APB clock; enabled at probe, disabled at remove (no runtime/suspend PM). |
| `resets` | Reset line (if present). |
| `dma-ctrl-id` | Request mapping table selector: `0` = U0 table (default if absent), `1` = U1 table. `acc_udma1` must be `1`. |
| `dma-memcpy` | Number of mem2mem physical channels. Also the number of mem2mem virtual channels. |
| `dma-channels` | Number of peripheral (PA) physical channels. |
| `dma-requests` | Number of virtual channels created (total `dma_chan` instances; mem2mem occupy `0 .. dma-memcpy-1`). Required; probe fails without it. Must be large enough to cover every request ID referenced by clients. |

### 2.2 Client channel specifier

`#dma-cells = <2>`:

```
dmas = <&controller cell0 cell1>;
```

| Cell | Meaning |
| --- | --- |
| `cell0` | Channel type: `0` = memory (mem2mem), `1` = slave (peripheral). |
| `cell1` | For slave: request ID of the peripheral function (see the table below). For memory: virtual channel index (`0 .. dma-memcpy-1`). |

Example (USART/I2C/SAI style):

```dts
dmas = <&acc_udma0 1 16>, <&acc_udma0 1 17>;
dma-names = "tx", "rx";
```

Request IDs are defined in `linux/drivers/dma/nuclei-dma.c`; look them up by
peripheral function (e.g. `USART0`). 

Request IDs by peripheral function:

| Peripheral | Controller | Request ID |
| --- | --- | --- |
| USART0–USART6 | `acc_udma0` | TX = 2 + 2×n, RX = 3 + 2×n (n = 0..6; USART0 TX=2/RX=3 … USART6 TX=14/RX=15) |
| USART7–USART12 | `acc_udma1` | TX = 2 + 2×(n−7), RX = 3 + 2×(n−7) (USART7 TX=2/RX=3 … USART12 TX=12/RX=13) |
| I2C0–I2C1 | `acc_udma0` | TX = 16 + 2×n, RX = 17 + 2×n |
| I2C2–I2C3 | `acc_udma1` | TX = 14 + 2×(n−2), RX = 15 + 2×(n−2) |
| QSPI XIP0–XIP2 | `acc_udma0` | TX = 20 + 2×n, RX = 21 + 2×n |
| QSPI3 | `acc_udma0` | TX = 26, RX = 27 |
| QSPI4–QSPI6 | `acc_udma1` | TX = 18 + 2×(n−4), RX = 19 + 2×(n−4) |
| DAC | `acc_udma0` | CH1 = 28, CH2 = 29 |
| DFSDM0 DMA0–DMA2 | `acc_udma0` | 30, 31, 32 |
| DFSDM0 DMA3–DMA5 | `acc_udma1` | 35, 36, 37 |
| SAI0/SAI1 | `acc_udma0` | SAI0: A_TX=33, B_TX=34, A_RX=37, B_RX=38; SAI1: A_TX=35, B_TX=36, A_RX=39, B_RX=40 |
| SAI2/SAI3 | `acc_udma1` | SAI2: A_TX=24, B_TX=25, A_RX=28, B_RX=29; SAI3: A_TX=26, B_TX=27, A_RX=30, B_RX=31 |
| ADC0–ADC2 | `acc_udma1` | 32, 33, 34 |
| CORDIC0 | `acc_udma0` | TX = 41, RX = 42 |
| SWPMI0 | `acc_udma0` | TX = 43, RX = 44 |
| SPDIFRX0 | `acc_udma0` | CTRL = 45, DAT = 46 |
| Advanced Timer 0–7 | `acc_udma0` | COM/TRG/UEV/CC1–CC4: base = 47 + 7×n (n = 0..7; TIM0 = 47..53 … TIM7 = 96..102) |
| Advanced Timer 8–15 | `acc_udma1` | base = 38 + 7×(n−8) (TIM8 = 38..44 … TIM15 = 87..93) |

The mapping in `nuclei-dma.c` matches the hardware DMAMUX connection tables.
Adding a new peripheral binding requires a new request ID and table entry in
the driver plus the corresponding `dmas` cells in the device tree.

## 3. Kernel Configuration

Enable the following options in the kernel configuration
(`conf/t0soc/linux_rv64imafdc_defconfig`, or through `make menuconfig`):

```
CONFIG_DMADEVICES=y
CONFIG_NUCLEI_DMA=y
CONFIG_DMATEST=y
```

`CONFIG_DMADEVICES_DEBUG=y` and `CONFIG_DMADEVICES_VDEBUG=y` can be enabled for
extra dmaengine debug prints.

After boot, verify the driver and channels:

```sh
# dmesg | grep nuclei-dmac
# ls /sys/class/dma/
dma0chan0  dma0chan1  ...  dma1chan0 ... dma4chan11
```

Each channel directory exposes `in_use`, `memcpy_count` and
`bytes_transferred`.

## 4. Driver Usage

### 4.1 Resource acquisition

In typical usage, the client driver calls `dma_request_chan()` to get a
channel described by the `dmas`/`dma-names` properties of its device tree
node.

Device tree:

```dts
uart0: serial@f9c250000 {
    ...
    /* cell0 = 1 (slave/peripheral), cell1 = request ID (USART0 TX/RX) */
    dmas = <&acc_udma0 1 2>, <&acc_udma0 1 3>;
    dma-names = "tx", "rx";
};
```

Driver code:

```c
tx_chan = dma_request_chan(dev, "tx");   /* uses dma-names "tx" -> dmas entry 0 */
if (IS_ERR(tx_chan))
        return PTR_ERR(tx_chan);
```

How the lookup works:

- `dma_request_chan(dev, "tx")` finds `"tx"` in `dma-names` and takes the
  corresponding entry of `dmas` (same order).
- The phandle selects the controller; its `#dma-cells = <2>` supplies
  `of_dma_nuclei_xlate()` with `{ type, request_id }`. Exactly 2 cells are
  required, otherwise the lookup fails.
- For a peripheral channel (`type = 1`) the request ID must be valid for that
  controller and covered by `dma-requests`, otherwise the channel request
  returns an error.
- Only one user can hold a channel at a time.

### 4.2 Slave configuration

```c
struct dma_slave_config cfg = {
        .direction = DMA_MEM_TO_DEV,          /* or DMA_DEV_TO_MEM */
        .dst_addr = paddr_of_periph_txdr,
        .dst_addr_width = DMA_SLAVE_BUSWIDTH_4_BYTES,
        .dst_maxburst = 1,
};

dmaengine_slave_config(chan, &cfg);
```

Notes:

- `src_addr_width` / `dst_addr_width` must be one of 1/2/4/8 bytes
  (`NUCLEI_DMAC_BUSWIDTHS`); the memory side uses the same width.
- `max_burst` is 16. For byte counts that are not a multiple of the burst
  size (or arbitrary SG lengths), set `src_maxburst`/`dst_maxburst` to 1.
- The peripheral side address is fixed; the memory side address increments.

### 4.3 Scatter-gather transfer

```c
desc = dmaengine_prep_slave_sg(chan, sgl, nents, direction,
                               DMA_PREP_INTERRUPT);
if (!desc)
        return -ENOMEM;
desc->callback = my_done_cb;
desc->callback_param = my_ctx;

dmaengine_submit(desc);
dma_issue_pending(chan);
```

Constraints checked in `device_prep_slave_sg()`:

- each segment length must be a multiple of the configured bus width;
- each segment length must not exceed `0x1FFFFFF` bytes.

### 4.4 Cyclic transfer

```c
desc = dmaengine_prep_dma_cyclic(chan, buf_dma, buf_len, period_len,
                                 direction, DMA_PREP_INTERRUPT);
```

- Only double buffering is supported: `buf_len` must equal `2 * period_len`.
- `buf_len` must be a multiple of the bus width and not exceed `0x1FFFFFF`.
- The callback is invoked once per half buffer (period) completion.

### 4.5 mem2mem transfer

```c
desc = dmaengine_prep_dma_memcpy(chan, dst_dma, src_dma, len,
                                 DMA_PREP_INTERRUPT);
```

- Only mem2mem channels accept this (dmaengine device with `DMA_MEMCPY`).
- `len` is split internally into chunks of at most `0x1FFFF00` bytes;
  each chunk is transferred with 16-byte data width and burst 16, so keep
  source and destination aligned to 16 bytes for best results.

### 4.6 Termination and cleanup

```c
dmaengine_terminate_sync(chan);   /* stops channel, drops pending descs */
dma_release_channel(chan);
```

`device_synchronize` is implemented (`tasklet_kill` + `vchan_synchronize`),
so `dmaengine_terminate_sync()` returns after the channel and tasklet are
quiescent.

## 5. Testing

### 5.1 mem2mem test script

The kernel `dmatest` module exercises the `DMA_MEMCPY` path (memcpy channels
only), copying data between two buffers and verifying the result. The SDK
provides `dma_mem2mem_test.sh` (run as root on the target):

```sh
sh dma_mem2mem_test.sh [iterations] [buf_size] [threads_per_chan] [channel]

# defaults: 100 iterations, 4096 bytes, 1 thread per channel, all channels
sh dma_mem2mem_test.sh
sh dma_mem2mem_test.sh 100 4096 1 dma0chan0    # single channel
```

Environment variables:

| Variable | Description |
| --- | --- |
| `DMATEST_TIMEOUT` | Per-transfer timeout in ms written to the dmatest `timeout` parameter (default dmatest value is 3000 ms). |
| `WAIT_TIMEOUT` | Max seconds the script waits for all threads to finish (default 600). |

The script:

1. Loads the `dmatest` module if needed.
2. Sets `iterations`, `test_buf_size` (fallback `buf_size`),
   `threads_per_chan`, `channel`, `timeout`.
3. Saves and disables `verbose` (avoids overflowing the small kernel log ring
   buffer) and silences the console log level during the run.
4. Triggers `run = 1`, polls `dmesg -c` and parses `Started ... threads` /
   `summary N tests, M failures` lines.
5. Stops the test early (`echo 0 > run`) on the first failure or timeout, or
   when all threads have finished; restores `verbose`, printk and dmatest `run`.
6. Prints per-channel summaries and PASS/FAIL.

### 5.2 Manual dmatest commands

```sh
# load module
modprobe dmatest    # or: insmod /lib/modules/$(uname -r)/kernel/drivers/dma/dmatest.ko

P=/sys/module/dmatest/parameters

echo 100 > $P/iterations          # iterations per thread
echo 4096 > $P/test_buf_size      # buffer size (old kernels: buf_size)
echo 1 > $P/threads_per_chan
echo "" > $P/channel              # "" = all channels, or e.g. dma0chan0
echo 500 > $P/timeout             # transfer timeout (ms), default 3000
echo 0 > $P/verbose               # 1 prints every passed result (very verbose)
echo 1 > $P/run                   # start; echo 0 > $P/run stops it
```

Notes:

- `run` is a trigger: writing `1` starts the threads, writing `0` stops them
  (`dmatest_run_set` → `stop_threaded_test`). Reading it returns `Y`/`N`,
  not `1`/`0`.
- In this kernel the buffer size parameter is called `test_buf_size`.
- Each channel thread prints a `summary N tests, M failures ... iops ... KB/s`
  line when it finishes; per-transfer `test passed` lines are only printed
  when `verbose = 1`.

### 5.3 Verification and expected result

```sh
# single channel verification
sh dma_mem2mem_test.sh 100 4096 1 dma0chan0

# all mem2mem channels
sh dma_mem2mem_test.sh 100 4096 1
```

Healthy channel summary:

```
[10553.825833] dmatest: dma0chan0-copy0: summary 100 tests, 0 failures 851.65 iops 1686 KB/s (0)
```

If a transfer does not complete within `timeout`, dmatest prints
`result #N: 'test timed out'`; the thread keeps retrying until `iterations` is
reached or `run` is written with `0`.

## 6. Limitations

- **Single shared IRQ.** All physical channels of a controller share one IRQ.

- **Slave SG constraints.** Segment length must be a multiple of the configured
  bus width and ≤ `0x1FFFFFF` bytes. The driver has no residue-splitting logic
  for unaligned tail bytes.

- **No runtime/system PM.** The controller clock is enabled at probe and
  disabled only at remove; there are no suspend/resume callbacks.

## 7. References

- Hardware: [Nuclei T0 DMAMUX user guide](https://doc.nucleisys.com/ecochip_t0/en/html/user_guide/dmamux.html)
- Driver source: `linux/drivers/dma/nuclei-dma.c`
- Device tree: `conf/t0soc/nuclei_t0soc.dtsi`
- Test script: `dma_mem2mem_test.sh` (SDK root)
- Test module: `linux/drivers/dma/dmatest.c`
- Kernel documentation: `linux/Documentation/driver-api/dmaengine/`
