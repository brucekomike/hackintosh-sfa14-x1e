# WCD9385 3.5mm Jack & SoundWire RX/TX Notes (Acer SFA14-11)

Snapshot collected read-only from live Linux on `sfa14` (`X1E80100-ACER-SFA14-11`, `aplay -l`, `arecord -l`, `/sys/bus/soundwire/devices/`, `/proc/device-tree/`) and compared against `upstream/Snapdragon-Hackintosh/tools/stage1-kc/native-audio/X1EAudioEngine.h` and `X1EAudioReach.h`.

## 1. Live SFA14-11 Audio Topology

ALSA exposes card `0`: `X1E80100-ACER-SFA14-11` (`qcom,x1e80100-sndcard`):
- Playback: `MultiMedia1` (dev 0), `MultiMedia2` (dev 1)
- Capture: `MultiMedia3` (dev 2), `MultiMedia4` (dev 3)
- DT DAI links & AudioReach BE IDs (`cpu` cell):
  - `WSA Playback`: `0x69` (105) — 4× WSA884x (`WooferLeft`/`TweeterLeft` on WSA, `WooferRight`/`TweeterRight` on WSA2)
  - `VA Capture`: `0x6e` (110) — VA DMIC0/DMIC1 (`MIC BIAS3`)
  - `WCD Playback`: `0x71` (113) — WCD9385 `IN1_HPHL`/`IN2_HPHR` (`HPHL_OUT`/`HPHR_OUT`)
  - `WCD Capture`: `0x78` (120) — WCD9385 `AMIC2` (`MIC BIAS2`, `TX SWR_INPUT1` ← `ADC2_OUTPUT`)
  - `DisplayPort0 Playback`: `0x68` (104), `DisplayPort2 Playback`: `0x82` (130)

### SoundWire v2.0 Masters & LPASS Macros

| Bus | Label | SWR Master Base | Macro Base | IRQ(s) (GIC SPI) | Reset Controller | LPI TLMM Pins (`0x06E80000`) | Enumerated Slave(s) |
|---|---|---|---|---|---|---|---|
| `sdw-master-1-0` | `WSA` | `0x06B10000` | `0x06B00000` | `0xaa` (170) | `lpassaudiocc@6b6c000` idx `1` (CGCR `0xB0`) | `gpio10` clk, `gpio11` data (`wsa_swr_*`, slew 1, 2mA) | `0217:0204:00:0` WooferLeft, `:1` TweeterLeft (`sd-n` = LPI `gpio12`) |
| `sdw-master-4-0` | `WSA2` | `0x06AB0000` | `0x06AA0000` | `0xab` (171) | `lpassaudiocc@6b6c000` idx `2` (CGCR `0xD8`) | `gpio15` clk, `gpio16` data (`wsa2_swr_*`, slew 1, 2mA) | `0217:0204:00:0` WooferRight, `:1` TweeterRight (`sd-n` = LPI `gpio13`) |
| `sdw-master-2-0` | `RX` | `0x06AD0000` | `0x06AC0000` | `0x9b` (155) | `lpassaudiocc@6b6c000` idx `0` | `gpio3` clk, `gpio4`/`gpio5` data (`rx_swr_*`, slew 1, 2mA) | `0217:010d:00:4` WCD9385 RX (`qcom,rx-port-mapping = <1 2 3 4 5>`) |
| `sdw-master-3-0` | `TX` | `0x06D30000` | `0x06AE0000` | `0x1f0` (496) `core`, `0x208` (520) `wakeup` | `clock-controller@6ea0000` idx `0` | `gpio0` clk, `gpio1`/`gpio2` data (`tx_swr_*`, slew 1, 2mA) | `0217:010d:00:3` WCD9385 TX (`qcom,tx-port-mapping = <2 2 3 4>`) |

Additional macro: VA Macro at `0x06D44000` (DMIC `gpio6..9`, `vdd-micb` = `vreg_l1b_1p8` / `ldob1`).

### WCD9385 Codec DT (`/proc/device-tree/audio-codec`)

- `compatible = "qcom,wcd9385-codec"`
- **Reset GPIO**: TLMM `0x0F100000`, `gpio191` (`0xbf`, active-low, 16mA, `wcd-reset-n-active-state`)
- **Power rails** (RSC `0x17500000`):
  - `vdd-buck`, `vdd-io`, `vdd-rxtx` → `ldo15` (`vreg_l15b_1p8`, 1.8 V, `always-on`)
  - `vdd-mic-bias` → `bob1` (`vreg_bob1`, 3.008–3.96 V)
- **Macro clocks** (GPR `service@2` PRM clock controller):
  - RX Macro (`0x06AC0000`): `mclk` = `0x40` (64), `macro` = `0x66`, `dcodec` = `0x67`, `fsgen` = VA macro
  - TX Macro (`0x06AE0000`): `mclk` = `0x39` (57), `macro` = `0x66`, `dcodec` = `0x67`, `fsgen` = VA macro
- **SoundWire port counts**:
  - RX (`0x06AD0000`): `qcom,din-ports = 1`, `qcom,dout-ports = 11` (`0xb`), `codec@0,4`
  - TX (`0x06D30000`): `qcom,din-ports = 4`, `qcom,dout-ports = 1`, `codec@0,3`
- **MBHC / jack detect parameters** (no discrete jack GPIO; WCD9385 reports MBHC interrupts in-band over SoundWire TX `0x06D30000`):
  - `qcom,mbhc-headphone-vthreshold-microvolt = 50000` (`0xc350`)
  - `qcom,mbhc-headset-vthreshold-microvolt = 1700000` (`0x19f0a0`)
  - `qcom,mbhc-buttons-vthreshold-microvolt = [75000, 150000, 237000, 500000, 500000, 500000, 500000, 500000]`
  - `qcom,micbias{1,2,3,4}-microvolt = 1800000` (`0x1b7740`)

## 2. Gap vs Current `X1EAudioEngine.h` / `X1EAudioReach.h`

The current native audio engine is speaker + DMIC only:

1. **Missing SWR masters & macros**: `X1EAudioEngine.h` defines `kWsa0MacroPhys`/`kWsa0SwrPhys`, `kWsa2MacroPhys`/`kWsa2SwrPhys`, `kTxMacroPhys`, and `kVaMacroPhys`, and instantiates only `SwrMaster swr0` (WSA) and `swr2` (WSA2). There is **no** `kRxMacroPhys` (`0x06AC0000`), `kRxSwrPhys` (`0x06AD0000`), `kTxSwrPhys` (`0x06D30000`), or `swrRx`/`swrTx` instance.
2. **No RX/TX LPI pinmux or resets**: `initLpiPins()` only configures `gpio6..9` (DMIC), `gpio10/11` (WSA), `gpio15/16` (WSA2), and `gpio12/13` (`sd-n`). It does not configure `gpio0..2` (TX SWR), `gpio3..5` (RX SWR), the `0x07250000 + 0xa000` slew-rate bits for them, main-TLMM `gpio191` (`wcd-reset-n`), `lpassaudiocc` reset idx `0` (RX SWR), or `0x06EA0000` reset idx `0` (TX SWR).
3. **Missing PRM clock & regulator vote**: `bringUpPrm()` enables `TX_CORE_MCLK` (`0x30C`) plus WSA/WSA2/VA clocks, but never requests the RX macro MCLK (DT id `0x40`; verify exact `q6prm` ID) or `bob1` (`vdd-mic-bias`) in `voteWsaRails()`. (`ldob15` is already voted.)
4. **No WCD9385 codec driver**: `initWsa884xChip()` only initializes WSA884x smart amps (`0217:0204`). WCD9385 (`0217:010d`) requires a separate register init sequence (buck/flyback/charge-pump, HPHL/HPHR DAC/PA power-up, RX/TX SWR DP mapping, CLSH/DRE/compander, micbias, and MBHC FSM/interrupt handling).
5. **AudioReach graph is WSA/VA only**: `X1EAudioReach.h` hardcodes `SG_PLAY=0x4002 -> SG_SPEAKER=0x4005` (`WSA_CODEC_DMA_RX_0`, 4-ch upmix `[L,L,R,R]`) and `SG_MIC=0x4018 -> SG_CAPTURE=0x4004` (`VA_CODEC_DMA_TX_0`). There are no `RX_CODEC_DMA_RX_0` (`0x71`) or `TX_CODEC_DMA_TX_3` (`0x78`) subgraph/module IDs or routing switcher.
6. **HAL ABI is single-device / fixed**: CoreAudio HAL plugin exposes a single stereo output/input pair with no jack-plug state or output-route switching (`Speakers` ↔ `Headphones`).
7. **No SoundWire interrupt handling**: `SwrMaster` polls FIFOs (`0x5050`/`0x5040`) and never registers/handles GIC IRQs or slave interrupt status registers, which MBHC jack/button detection relies on.

## 3. Minimal Porting Plan vs Near-Term Alternative

### Option A — Minimal WCD9385 3.5mm Output (no mic, no dynamic jack detect)
If attempted later, keep scope narrow and bring up in stages:
1. Extract `RX_CODEC_DMA_RX_0` playback subgraph/module IDs from SFA14-11's AudioReach topology (`X1E80100-ACER-SFA14-11-tplg.bin`).
2. Add `gpio191` reset pulse + `bob1` vote (if TX/MBHC needed; RX HPH itself uses `ldo15` which is already on).
3. Configure LPI `gpio3..5` (`rx_swr_*` + slew rate), pulse `lpassaudiocc@6b6c000` reset idx `0`, enable RX macro (`0x06AC0000`) clocks & interpolators, and bring up `swrRx` (`0x06AD0000`) to enumerate `0217:010d:00:4`.
4. Port a minimal WCD9385 HPHL/HPHR playback init from Linux `wcd938x.c` (power rails/buck/NCp/HPH PA enable, conservative gain, SWR DP enable + bank switch).
5. Gate routing behind a manual `sysctl` toggle first (speaker vs headphone), reusing the existing stereo HAL ring (no 4-ch upmix for HPH).

### Option B — Full MBHC Jack Detect + Headset Mic
Requires everything in Option A **plus**:
- `TX_CODEC_DMA_TX_3` capture subgraph from topology.
- TX macro (`0x06AE0000`), `gpio0..2` (`tx_swr_*`), `0x06EA0000` reset idx `0`, `swrTx` (`0x06D30000`) enumerating `0217:010d:00:3`.
- SoundWire TX slave-interrupt polling (simpler than GIC IRQ wiring) + WCD9385 MBHC FSM port from `wcd-mbhc-v2.c` using the DT thresholds above.
- CoreAudio HAL jack-state/route switch.

### Recommendation
**Near-term: prefer Bluetooth audio (`x1e-bluetool`) or USB-C audio.**
Adding WCD9385 RX playback alone requires a new AudioReach subgraph, a second SoundWire bus + RX macro init, and porting a nontrivial slice of `wcd938x.c` (plus `wcd-mbhc-v2.c` for jack detect), with high pop/damage risk if HPH/buck/charge-pump sequencing is off. By contrast, USB-C audio works out of the box with macOS's native class driver (and Bluetooth is already validated via `x1e-bluetool`), delivering reliable headphone output with zero kernel risk while internal speakers remain handled by `X1EAudioEngine.h`.
