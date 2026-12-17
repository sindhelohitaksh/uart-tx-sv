# Verification Test Plan

All checks run automatically via `make test` using [tb/tb_uart_tx.sv](../tb/tb_uart_tx.sv) against [rtl/uart_tx.sv](../rtl/uart_tx.sv) in Icarus Verilog (`iverilog -g2012 -Wall`).

## Functional & Edge-Case Coverage

| # | Target / Config | Behavior / Requirement Checked | Check Method | Test Case in `tb_uart_tx` |
|---|---|---|---|---|
| 1 | `dut_fast` (`DIV=8`), `dut_def` (`DIV=434`) | Synchronous active-low reset (`rst_n=0`) sets `tx=1`, `tx_ready=1`, and keeps `tx=1` while idle | Directed + Golden model | Section 1: Initial reset (4 cycles) & idle stability (4 cycles) |
| 2 | `dut_fast` (`DIV=8`) | Directed 8N1 framing (1 start `0`, 8 LSB-first data bits, 1 stop `1`) across boundary bytes `0x00`, `0xFF`, `0x55`, `0xAA`, `0x01`, `0x80` | Cycle-accurate Golden model + 8N1 serial decoder | Section 2: `send_fast_byte` |
| 3 | `dut_fast` (`DIV=8`) | Back-to-back zero-gap streaming (`STOP -> START` with no `IDLE` cycle) and ignoring changing `tx_data`/`tx_valid` until `baud_cnt == DIV-1` in `STOP` | Cycle-accurate Golden model + 8N1 serial decoder | Section 3: Back-to-back `0xA3 -> 0x5C -> 0x39` with `tx_valid=1` held throughout |
| 4 | `dut_fast` (`DIV=8`) | Mid-frame synchronous `rst_n=0` during `DATA` aborts active transmission, returns `tx=1` and `tx_ready=1`, and recovers cleanly on next byte `0x4B` | Directed + Golden model + 8N1 decoder | Section 4: Abort `0xE7` mid-frame -> reset -> `0x4B` |
| 5 | `dut_def` (`CLK_HZ=50_000_000`, `BAUD=115200`, `DIV=434`) | Default baud-divider parameterization (`DIV=434`) verified cycle-by-cycle over two back-to-back frames (`0xD2 -> 0x69`) | Cycle-accurate Golden model | Section 5: Default-parameter back-to-back verification |
| 6 | `dut_fast` (`DIV=8`) | Constrained-random `tx_valid`, `tx_data`, and ~0.4% synchronous `rst_n` pulses across `5,000` cycles (fixed seed `32'h2026_1217`) + drain | Constrained random + Golden model + 8N1 decoder | Section 6: Random stress loop + queue drain |
| 7 | Simulation harness | Hung simulation or missed verdict triggers timeout watchdog (`#5_000_000`) and fails `make test` | Timeout watchdog | `tb_uart_tx` watchdog block |

## Mutation Verification (`make mutate`)

Each `BUG_x` macro in [rtl/uart_tx.sv](../rtl/uart_tx.sv) injects one realistic RTL defect. `make mutate` builds and runs `make test` for each macro individually and verifies that `TEST FAILED` is emitted and `make test` exits non-zero.

| Macro | Injected Defect | Catching Check |
|---|---|---|
| `BUG_1` | Off-by-one baud divider in `START` (`baud_cnt == (DIV-2)` instead of `DIV-1`) | Cycle-accurate `tx` golden model on first directed frame (`cyc=79`) |
| `BUG_2` | Missing lookahead index (`tx_shift[bit_cnt]` instead of `tx_shift[bit_cnt + 1'b1]`) in `DATA` `always_comb` | Cycle-accurate `tx` check on first `0->1`/`1->0` data bit boundary (`cyc=184`, `0xFF -> 0x55`) |
| `BUG_3` | Truncates frame to 7 data bits (`bit_cnt == 3'd6` instead of `3'd7`) | Cycle-accurate `tx` golden model + 8N1 decoder (`cyc=72`) |
| `BUG_4` | Omits `tx_shift <= tx_data` latch on back-to-back `STOP -> START` transition | Back-to-back `0xA3 -> 0x5C` check + random back-to-back transfers (`cyc=96`) |
| `BUG_5` | Asserts `tx_ready = (State==IDLE) || (State==STOP)` without `(baud_cnt == (DIV-1))` gating | Cycle-accurate `tx_ready` check during `STOP` (`cyc=81`) |
