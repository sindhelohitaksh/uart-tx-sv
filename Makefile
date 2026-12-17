SHELL := sh

IVERILOG ?= iverilog
VVP      ?= vvp
GTKWAVE  ?= gtkwave
VERILATOR ?= verilator

BUILD_DIR := build
RTL_SRCS  := rtl/uart_tx.sv
TB_SRCS   := tb/tb_uart_tx.sv
SIM_BIN   := $(BUILD_DIR)/sim.vvp
VCD_FILE  := $(BUILD_DIR)/uart_tx.vcd
SIM_LOG   := $(BUILD_DIR)/sim.log

IVERILOG_FLAGS := -g2012 -Wall
MUTATIONS := BUG_1 BUG_2 BUG_3 BUG_4 BUG_5

.PHONY: help sim wave lint test mutate clean

help:
	@echo "Available targets:"
	@echo "  make help    - Show this help message"
	@echo "  make sim     - Compile and run simulation, dumping VCD to $(VCD_FILE)"
	@echo "  make wave    - Open $(VCD_FILE) in GTKWave"
	@echo "  make lint    - Run Verilator lint (skipped if verilator is not installed)"
	@echo "  make test    - Run self-checking testbench and verify TEST PASSED"
	@echo "  make mutate  - Run testbench against each BUG_x mutant and verify failure"
	@echo "  make clean   - Remove $(BUILD_DIR) and simulation artifacts"

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

sim: $(BUILD_DIR)
	$(IVERILOG) $(IVERILOG_FLAGS) $(EXTRA_FLAGS) -o $(SIM_BIN) $(RTL_SRCS) $(TB_SRCS)
	$(VVP) $(SIM_BIN) | tee $(SIM_LOG)

test:
	@set -e; \
	$(MAKE) --no-print-directory sim EXTRA_FLAGS="$(EXTRA_FLAGS)"; \
	if grep -q "^TEST FAILED$$" $(SIM_LOG); then \
		echo "Verdict check failed: TEST FAILED reported."; \
		exit 1; \
	fi; \
	if ! grep -q "^TEST PASSED$$" $(SIM_LOG); then \
		echo "Verdict check failed: missing TEST PASSED verdict (possible timeout or crash)."; \
		exit 1; \
	fi

wave: $(VCD_FILE)
	$(GTKWAVE) $(VCD_FILE) &

lint:
	@if command -v $(VERILATOR) >/dev/null 2>&1; then \
		echo "Running Verilator lint..."; \
		$(VERILATOR) --lint-only -Wall -Wno-DECLFILENAME -Wno-MULTITOP -Wno-fatal $(RTL_SRCS); \
	else \
		echo "verilator not found; skipping lint."; \
	fi

mutate:
	@set -e; \
	for bug in $(MUTATIONS); do \
		echo "=== Testing mutant: $$bug ==="; \
		rm -f $(SIM_LOG); \
		if $(MAKE) --no-print-directory test EXTRA_FLAGS="-D$$bug"; then \
			echo "ERROR: Mutant $$bug was NOT caught by the testbench!"; \
			exit 1; \
		else \
			if grep -q "^TEST FAILED$$" $(SIM_LOG); then \
				echo "OK: Mutant $$bug caught (TEST FAILED)."; \
			else \
				echo "ERROR: Mutant $$bug failed without printing TEST FAILED."; \
				exit 1; \
			fi; \
		fi; \
	done; \
	echo "All $(words $(MUTATIONS)) mutants caught successfully!"

clean:
	rm -rf $(BUILD_DIR)
