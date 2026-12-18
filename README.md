# uart-tx-sv

[![RTL Simulation & Mutation Tests](https://github.com/sindhelohitaksh/uart-tx-sv/actions/workflows/test.yml/badge.svg)](https://github.com/sindhelohitaksh/uart-tx-sv/actions/workflows/test.yml)

Parameterized 8N1 UART transmitter in SystemVerilog with valid/ready handshaking, zero-gap back-to-back framing, a cycle-accurate self-checking testbench, and 5/5 caught RTL mutations.

**Verified 2026-12-17 (`make test` & `make mutate`):**

```text
$ make test
Simulation completed: 14620 cycles, 65 fast frames, 2 default-DIV frames, 0 errors.
TEST PASSED
tb/tb_uart_tx.sv:502: $finish called at 146206000 (1ps)

$ make mutate
=== Testing mutant: BUG_1 ===
MISMATCH [fast tx] t=806000 cyc=79 actual=1 expected=0
Simulation completed: 14620 cycles, 65 fast frames, 2 default-DIV frames, 4785 errors.
TEST FAILED
OK: Mutant BUG_1 caught (TEST FAILED).
=== Testing mutant: BUG_2 ===
MISMATCH [fast tx] t=1856000 cyc=184 actual=1 expected=0
Simulation completed: 14620 cycles, 65 fast frames, 2 default-DIV frames, 258 errors.
TEST FAILED
OK: Mutant BUG_2 caught (TEST FAILED).
=== Testing mutant: BUG_3 ===
MISMATCH [fast tx] t=736000 cyc=72 actual=1 expected=0
Simulation completed: 14620 cycles, 62 fast frames, 2 default-DIV frames, 3403 errors.
TEST FAILED
OK: Mutant BUG_3 caught (TEST FAILED).
=== Testing mutant: BUG_4 ===
MISMATCH [fast tx] t=976000 cyc=96 actual=0 expected=1
Simulation completed: 14620 cycles, 65 fast frames, 2 default-DIV frames, 3630 errors.
TEST FAILED
OK: Mutant BUG_4 caught (TEST FAILED).
=== Testing mutant: BUG_5 ===
MISMATCH [fast tx_ready] t=821000 cyc=81 actual=1 expected=0
Simulation completed: 14620 cycles, 65 fast frames, 2 default-DIV frames, 1320 errors.
TEST FAILED
OK: Mutant BUG_5 caught (TEST FAILED).
All 5 mutants caught successfully!
```

**Limits:** Fixed 8N1 serial format (no configurable parity, stop bits, or data width), synchronous active-low reset only, and `DIV >= 2` required (`CLK_HZ >= 2 * BAUD`).

**Status:** Done — verified in Icarus Verilog 13.0 (`14620` simulated cycles across `DIV=8` and default `DIV=434` instances, `0` errors, `5/5` mutation bugs caught).

---

## Features

- Synthesizable 4-state 8N1 UART transmitter (`IDLE -> START -> DATA -> STOP`) in [rtl/uart_tx.sv](rtl/uart_tx.sv).
- Parameterized baud-rate divider (`DIV = CLK_HZ / BAUD`, default `50_000_000 / 115200 = 434`).
- Valid/ready input handshake (`tx_valid` / `tx_ready`) supporting zero-gap back-to-back frame streaming (`STOP -> START` directly on `baud_cnt == DIV - 1`).
- Lookahead registered `tx` output (`tx <= tx_next`) for glitch-free bit transitions on every baud boundary.
- Self-checking SystemVerilog testbench ([tb/tb_uart_tx.sv](tb/tb_uart_tx.sv)) pairing cycle-accurate golden reference models with an independent 8N1 serial decoder, timeout watchdog, and 5,000-cycle fixed-seed random stress.
- Mutation verification (`make mutate`) covering 5 injected RTL defects (`BUG_1`–`BUG_5`).

## Block Diagram

![uart_tx architecture and FSM block diagram](docs/block_diagram.svg)

## Parameters

| Parameter | Type / Default | Description |
|---|---|---|
| `CLK_HZ` | `50_000_000` | Input system clock frequency in Hz |
| `BAUD` | `115200` | Target UART serial baud rate in bps |
| `DIV` | `CLK_HZ / BAUD` (`434` default) | Clock cycles per UART bit period (`DIV >= 2` required) |

## Ports

| Port | Direction | Width | Description |
|---|---|---|---|
| `clk` | `input wire` | 1 | System clock (rising-edge triggered) |
| `rst_n` | `input wire` | 1 | Active-low synchronous reset |
| `tx_data` | `input wire` | `[7:0]` | Parallel byte payload sampled when `tx_valid && tx_ready` |
| `tx_valid` | `input wire` | 1 | Upstream valid strobe |
| `tx_ready` | `output wire` | 1 | High in `IDLE` or on the final cycle of `STOP` (`baud_cnt == DIV - 1`) |
| `tx` | `output reg` | 1 | Registered 8N1 UART serial output (idles high) |

## Behavior

- **Reset:** Synchronous active-low reset (`always @(posedge clk) if (!rst_n)`) sets `State <= IDLE` (`2'd0`), `tx <= 1'b1`, `baud_cnt <= '0`, `bit_cnt <= 3'd0`, and `tx_shift <= 8'd0`.
- **Frame Format & Latency:**
  - When `tx_valid && tx_ready` is sampled at a rising clock edge, `tx_data` latches into `tx_shift` and `tx` drives `0` (`START`) on that clock edge (`1` cycle handshake-to-start-bit latency).
  - Each frame lasts `10 * DIV` clock cycles: `DIV` cycles for `START` (`0`), `8 * DIV` cycles for `DATA` (LSB `tx_shift[0]` through MSB `tx_shift[7]`), and `DIV` cycles for `STOP` (`1`). At default `CLK_HZ = 50_000_000` and `BAUD = 115200` (`DIV = 434`), one frame takes `4,340` clock cycles.
- **Back-to-Back & Edge Cases:**
  - `tx_ready` stays low throughout `START`, `DATA`, and the first `DIV - 1` cycles of `STOP`, then asserts on the final cycle of `STOP` (`baud_cnt == DIV - 1`). If `tx_valid` is high at that clock edge, the FSM transitions directly `STOP -> START` with zero idle cycles.
  - Asserting `rst_n = 0` mid-frame aborts transmission on the next rising clock edge and restores `tx = 1` and `tx_ready = 1`.

## Quick Start

Run on a fresh clone in under 15 seconds (requires `iverilog`, `vvp`, `make`; `gtkwave` and `verilator` are optional):

```bash
git clone https://github.com/sindhelohitaksh/uart-tx-sv.git
cd uart-tx-sv
make test
make mutate
make lint
```

On Windows, run from Git Bash or MSYS2 UCRT64 (or PowerShell with `make`, `iverilog`, and `sh` in `PATH`). Run `make wave` after `make sim` or `make test` to open `build/uart_tx.vcd` in GTKWave.

## Test Results

- **`make test`** (`iverilog -g2012 -Wall`):
  - `Simulation completed: 14620 cycles, 65 fast frames, 2 default-DIV frames, 0 errors.`
  - `TEST PASSED`
- **`make mutate`**:
  - `BUG_1`–`BUG_5` all detected (`TEST FAILED`, exit code 1 per mutant; `All 5 mutants caught successfully!`).
- **`make lint`** (Verilator 5.054 with `-Wall -Wno-DECLFILENAME -Wno-MULTITOP -Wno-fatal`):
  - Exits 0; reports 7 width-expansion warnings (`WIDTHEXPAND` on `baud_cnt == (DIV-1)`).

See [docs/test_plan.md](docs/test_plan.md) for the full verification matrix and [docs/README.md](docs/README.md) for documentation files.

## Waveform

![Simulated waveform showing zero-gap back-to-back UART frames](docs/waveform.png)

## Known Limitations

- `DIV` must be `>= 2` (`DIV < 2` causes `$clog2(DIV) - 1` bit-range underflow or invalid baud comparison).
- Fixed 8N1 framing (1 start bit, 8 data bits LSB-first, no parity, 1 stop bit); `CLK_HZ` should be an exact or close integer multiple of `BAUD` to minimize baud-rate error (`50_000_000 / 115200 = 434`, ~0.01% bit-rate error).
- Synthesis area/timing numbers and code-coverage metrics are not measured here (`TODO`: add target FPGA/ASIC synthesis and coverage reports if needed).

## Hardest Bug

The hardest bug was an off-by-one shift in `DATA`: driving `tx` from `tx_shift[bit_cnt]` lagged by one cycle because `bit_cnt` updates on the clock edge. I fixed it by computing `tx_next` combinationally from `Next_State` and selecting `tx_shift[bit_cnt + 1'b1]` when `State == DATA && baud_cnt == (DIV-1)` so `tx` updates immediately on the transition edge.

## License

[MIT](LICENSE)
