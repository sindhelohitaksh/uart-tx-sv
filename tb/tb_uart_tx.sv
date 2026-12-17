`timescale 1ns/1ps

module tb_uart_tx;

    // -------------------------------------------------------------------------
    // Fast instance (DIV = 8) for exhaustive corner cases + random stress
    // -------------------------------------------------------------------------
    localparam int FAST_CLK_HZ = 921_600;
    localparam int FAST_BAUD   = 115_200;
    localparam int FAST_DIV    = FAST_CLK_HZ / FAST_BAUD; // 8

    // Default-parameter instance (CLK_HZ = 50_000_000, BAUD = 115200, DIV = 434)
    localparam int DEF_CLK_HZ  = 50_000_000;
    localparam int DEF_BAUD    = 115_200;
    localparam int DEF_DIV     = DEF_CLK_HZ / DEF_BAUD;   // 434

    localparam logic [1:0] ST_IDLE  = 2'd0;
    localparam logic [1:0] ST_START = 2'd1;
    localparam logic [1:0] ST_DATA  = 2'd2;
    localparam logic [1:0] ST_STOP  = 2'd3;

    reg        clk;
    reg        rst_n;

    // Fast DUT signals
    reg  [7:0] f_tx_data;
    reg        f_tx_valid;
    wire       f_tx_ready;
    wire       f_tx;

    // Default DUT signals
    reg  [7:0] d_tx_data;
    reg        d_tx_valid;
    wire       d_tx_ready;
    wire       d_tx;

    // Cycle-accurate golden model state for fast DUT
    reg  [1:0] g_fast_state;
    reg  [($clog2(FAST_DIV)-1):0] g_fast_baud;
    reg  [2:0] g_fast_bit;
    reg  [7:0] g_fast_shift;
    reg        g_fast_tx;
    wire       g_fast_ready;

    // Cycle-accurate golden model state for default DUT
    reg  [1:0] g_def_state;
    reg  [($clog2(DEF_DIV)-1):0] g_def_baud;
    reg  [2:0] g_def_bit;
    reg  [7:0] g_def_shift;
    reg        g_def_tx;
    wire       g_def_ready;

    // Independent serial frame decoder / scoreboard for fast DUT
    integer    f_rx_active;
    integer    f_rx_cyc;
    reg  [7:0] f_rx_byte;
    reg  [7:0] f_exp_queue [0:1023];
    integer    f_q_head;
    integer    f_q_tail;

    integer    cycles;
    integer    frames_fast;
    integer    frames_def;
    integer    errors;
    integer    rng_seed;
    integer    i;

    uart_tx #(
        .CLK_HZ(FAST_CLK_HZ),
        .BAUD  (FAST_BAUD)
    ) dut_fast (
        .clk     (clk),
        .rst_n   (rst_n),
        .tx_data (f_tx_data),
        .tx_valid(f_tx_valid),
        .tx_ready(f_tx_ready),
        .tx      (f_tx)
    );

    uart_tx #(
        .CLK_HZ(DEF_CLK_HZ),
        .BAUD  (DEF_BAUD)
    ) dut_def (
        .clk     (clk),
        .rst_n   (rst_n),
        .tx_data (d_tx_data),
        .tx_valid(d_tx_valid),
        .tx_ready(d_tx_ready),
        .tx      (d_tx)
    );

    assign g_fast_ready = (g_fast_state == ST_IDLE) ||
                          ((g_fast_state == ST_STOP) && (g_fast_baud == (FAST_DIV - 1)));
    assign g_def_ready  = (g_def_state == ST_IDLE) ||
                          ((g_def_state == ST_STOP) && (g_def_baud == (DEF_DIV - 1)));

    // 100 MHz simulation clock (10 ns period)
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Timeout watchdog (prevents hung simulation from passing)
    initial begin
        #5_000_000;
        $display("ERROR: Simulation timeout watchdog triggered at time %0t!", $time);
        $display("TEST FAILED");
        $finish;
    end

    // VCD dump
    initial begin
        $dumpfile("build/uart_tx.vcd");
        $dumpvars(0, tb_uart_tx);
    end

    // Golden model update task for fast DUT
    task automatic step_golden_fast;
        input logic       in_rst_n;
        input logic       in_valid;
        input logic [7:0] in_data;
        reg   [1:0]       nxt_state;
        reg               nxt_tx;
        begin
            if (!in_rst_n) begin
                g_fast_state <= ST_IDLE;
                g_fast_tx    <= 1'b1;
                g_fast_baud  <= '0;
                g_fast_bit   <= 3'd0;
                g_fast_shift <= 8'd0;
            end else begin
                nxt_state = g_fast_state;
                case (g_fast_state)
                    ST_IDLE : nxt_state = in_valid ? ST_START : ST_IDLE;
                    ST_START: nxt_state = (g_fast_baud == (FAST_DIV - 1)) ? ST_DATA : ST_START;
                    ST_DATA : nxt_state = ((g_fast_baud == (FAST_DIV - 1)) && (g_fast_bit == 3'd7)) ? ST_STOP : ST_DATA;
                    ST_STOP : nxt_state = (g_fast_baud == (FAST_DIV - 1)) ? (in_valid ? ST_START : ST_IDLE) : ST_STOP;
                    default : nxt_state = ST_IDLE;
                endcase

                case (nxt_state)
                    ST_IDLE : nxt_tx = 1'b1;
                    ST_START: nxt_tx = 1'b0;
                    ST_DATA : nxt_tx = ((g_fast_state == ST_DATA) && (g_fast_baud == (FAST_DIV - 1)))
                                       ? g_fast_shift[g_fast_bit + 3'd1]
                                       : g_fast_shift[g_fast_bit];
                    ST_STOP : nxt_tx = 1'b1;
                    default : nxt_tx = 1'b1;
                endcase

                g_fast_tx <= nxt_tx;
                g_fast_state <= nxt_state;

                if (g_fast_state == ST_DATA) begin
                    if (g_fast_baud == (FAST_DIV - 1)) begin
                        g_fast_bit  <= g_fast_bit + 3'd1;
                        g_fast_baud <= '0;
                    end else begin
                        g_fast_baud <= g_fast_baud + 1'b1;
                    end
                end else if ((g_fast_state == ST_START) || (g_fast_state == ST_STOP)) begin
                    g_fast_bit <= 3'd0;
                    if (g_fast_baud == (FAST_DIV - 1)) begin
                        g_fast_baud <= '0;
                        if ((g_fast_state == ST_STOP) && in_valid) begin
                            g_fast_shift <= in_data;
                        end
                    end else begin
                        g_fast_baud <= g_fast_baud + 1'b1;
                    end
                end else begin
                    g_fast_baud <= '0;
                    g_fast_bit  <= 3'd0;
                    if (in_valid) begin
                        g_fast_shift <= in_data;
                    end
                end
            end
        end
    endtask

    // Golden model update task for default DUT
    task automatic step_golden_def;
        input logic       in_rst_n;
        input logic       in_valid;
        input logic [7:0] in_data;
        reg   [1:0]       nxt_state;
        reg               nxt_tx;
        begin
            if (!in_rst_n) begin
                g_def_state <= ST_IDLE;
                g_def_tx    <= 1'b1;
                g_def_baud  <= '0;
                g_def_bit   <= 3'd0;
                g_def_shift <= 8'd0;
            end else begin
                nxt_state = g_def_state;
                case (g_def_state)
                    ST_IDLE : nxt_state = in_valid ? ST_START : ST_IDLE;
                    ST_START: nxt_state = (g_def_baud == (DEF_DIV - 1)) ? ST_DATA : ST_START;
                    ST_DATA : nxt_state = ((g_def_baud == (DEF_DIV - 1)) && (g_def_bit == 3'd7)) ? ST_STOP : ST_DATA;
                    ST_STOP : nxt_state = (g_def_baud == (DEF_DIV - 1)) ? (in_valid ? ST_START : ST_IDLE) : ST_STOP;
                    default : nxt_state = ST_IDLE;
                endcase

                case (nxt_state)
                    ST_IDLE : nxt_tx = 1'b1;
                    ST_START: nxt_tx = 1'b0;
                    ST_DATA : nxt_tx = ((g_def_state == ST_DATA) && (g_def_baud == (DEF_DIV - 1)))
                                       ? g_def_shift[g_def_bit + 3'd1]
                                       : g_def_shift[g_def_bit];
                    ST_STOP : nxt_tx = 1'b1;
                    default : nxt_tx = 1'b1;
                endcase

                g_def_tx <= nxt_tx;
                g_def_state <= nxt_state;

                if (g_def_state == ST_DATA) begin
                    if (g_def_baud == (DEF_DIV - 1)) begin
                        g_def_bit  <= g_def_bit + 3'd1;
                        g_def_baud <= '0;
                    end else begin
                        g_def_baud <= g_def_baud + 1'b1;
                    end
                end else if ((g_def_state == ST_START) || (g_def_state == ST_STOP)) begin
                    g_def_bit <= 3'd0;
                    if (g_def_baud == (DEF_DIV - 1)) begin
                        g_def_baud <= '0;
                        if ((g_def_state == ST_STOP) && in_valid) begin
                            g_def_shift <= in_data;
                        end
                    end else begin
                        g_def_baud <= g_def_baud + 1'b1;
                    end
                end else begin
                    g_def_baud <= '0;
                    g_def_bit  <= 3'd0;
                    if (in_valid) begin
                        g_def_shift <= in_data;
                    end
                end
            end
        end
    endtask

    // Step one clock cycle and compare both DUTs against golden models
    task automatic step_cycle;
        input logic       in_rst_n;
        input logic       in_f_valid;
        input logic [7:0] in_f_data;
        input logic       in_d_valid;
        input logic [7:0] in_d_data;
        begin
            @(negedge clk);
            rst_n      = in_rst_n;
            f_tx_valid = in_f_valid;
            f_tx_data  = in_f_data;
            d_tx_valid = in_d_valid;
            d_tx_data  = in_d_data;
            #1;

            // Check combinational tx_ready before clock edge (after initial reset)
            if (cycles > 0) begin
                if (f_tx_ready !== g_fast_ready) begin
                    if (errors == 0) begin
                        $display("MISMATCH [fast tx_ready] t=%0t cyc=%0d actual=%b expected=%b",
                                 $time, cycles, f_tx_ready, g_fast_ready);
                    end
                    errors = errors + 1;
                end
                if (d_tx_ready !== g_def_ready) begin
                    if (errors == 0) begin
                        $display("MISMATCH [def tx_ready] t=%0t cyc=%0d actual=%b expected=%b",
                                 $time, cycles, d_tx_ready, g_def_ready);
                    end
                    errors = errors + 1;
                end
            end

            // Track accepted frames on fast DUT before posedge
            if (in_rst_n && in_f_valid && g_fast_ready) begin
                f_exp_queue[f_q_tail & 1023] = in_f_data;
                f_q_tail = f_q_tail + 1;
            end
            if (in_rst_n && in_d_valid && g_def_ready) begin
                frames_def = frames_def + 1;
            end

            @(posedge clk);
            step_golden_fast(in_rst_n, in_f_valid, in_f_data);
            step_golden_def(in_rst_n, in_d_valid, in_d_data);
            #1;

            // Check registered tx output after posedge
            if (f_tx !== g_fast_tx) begin
                if (errors == 0) begin
                    $display("MISMATCH [fast tx] t=%0t cyc=%0d actual=%b expected=%b",
                             $time, cycles, f_tx, g_fast_tx);
                end
                errors = errors + 1;
            end
            if (d_tx !== g_def_tx) begin
                if (errors == 0) begin
                    $display("MISMATCH [def tx] t=%0t cyc=%0d actual=%b expected=%b",
                             $time, cycles, d_tx, g_def_tx);
                end
                errors = errors + 1;
            end

            // Independent 8N1 serial frame decoder on f_tx
            if (!in_rst_n) begin
                f_rx_active = 0;
                f_rx_cyc    = 0;
                f_q_head    = f_q_tail;
            end else begin
                if (f_rx_active == 0) begin
                    if (f_tx === 1'b0) begin
                        f_rx_active = 1;
                        f_rx_cyc    = 0;
                        f_rx_byte   = 8'd0;
                    end
                end else begin
                    f_rx_cyc = f_rx_cyc + 1;
                    // Sample mid-bit of start, 8 data bits, and stop bit
                    if (f_rx_cyc == (FAST_DIV / 2)) begin
                        if (f_tx !== 1'b0) begin
                            if (errors == 0) begin
                                $display("MISMATCH [rx start bit] t=%0t cyc=%0d actual=%b expected=0",
                                         $time, cycles, f_tx);
                            end
                            errors = errors + 1;
                        end
                    end else if ((f_rx_cyc >= FAST_DIV) && (f_rx_cyc < (9 * FAST_DIV)) &&
                                 ((f_rx_cyc % FAST_DIV) == (FAST_DIV / 2))) begin
                        f_rx_byte[(f_rx_cyc / FAST_DIV) - 1] = f_tx;
                    end else if (f_rx_cyc == ((9 * FAST_DIV) + (FAST_DIV / 2))) begin
                        if (f_tx !== 1'b1) begin
                            if (errors == 0) begin
                                $display("MISMATCH [rx stop bit] t=%0t cyc=%0d actual=%b expected=1",
                                         $time, cycles, f_tx);
                            end
                            errors = errors + 1;
                        end
                        if (f_q_head >= f_q_tail) begin
                            if (errors == 0) begin
                                $display("MISMATCH [rx unexpected frame] t=%0t cyc=%0d got=0x%02h",
                                         $time, cycles, f_rx_byte);
                            end
                            errors = errors + 1;
                        end else begin
                            if (f_rx_byte !== f_exp_queue[f_q_head & 1023]) begin
                                if (errors == 0) begin
                                    $display("MISMATCH [rx byte] t=%0t cyc=%0d actual=0x%02h expected=0x%02h",
                                             $time, cycles, f_rx_byte, f_exp_queue[f_q_head & 1023]);
                                end
                                errors = errors + 1;
                            end
                            f_q_head = f_q_head + 1;
                            frames_fast = frames_fast + 1;
                        end
                    end
                    if (f_rx_cyc == (10 * FAST_DIV - 1)) begin
                        f_rx_active = 0;
                    end
                end
            end

            cycles = cycles + 1;
        end
    endtask

    // Send a single byte on fast DUT and wait until full frame finishes
    task automatic send_fast_byte;
        input logic [7:0] data_byte;
        begin
            // Drive valid until accepted
            step_cycle(1'b1, 1'b1, data_byte, 1'b0, 8'h00);
            // Wait remaining cycles of frame (10 * FAST_DIV - 1)
            for (i = 0; i < (10 * FAST_DIV - 1); i = i + 1) begin
                step_cycle(1'b1, 1'b0, 8'h00, 1'b0, 8'h00);
            end
        end
    endtask

    initial begin
        rst_n       = 1'b0;
        f_tx_data   = 8'h00;
        f_tx_valid  = 1'b0;
        d_tx_data   = 8'h00;
        d_tx_valid  = 1'b0;
        g_fast_state = ST_IDLE;
        g_fast_baud  = '0;
        g_fast_bit   = 3'd0;
        g_fast_shift = 8'd0;
        g_fast_tx    = 1'b1;
        g_def_state  = ST_IDLE;
        g_def_baud   = '0;
        g_def_bit    = 3'd0;
        g_def_shift  = 8'd0;
        g_def_tx     = 1'b1;
        f_rx_active  = 0;
        f_rx_cyc     = 0;
        f_rx_byte    = 8'd0;
        f_q_head     = 0;
        f_q_tail     = 0;
        cycles       = 0;
        frames_fast  = 0;
        frames_def   = 0;
        errors       = 0;
        rng_seed     = 32'h2026_1217;

        // ---------------------------------------------------------------------
        // Section 1: Initial synchronous reset & idle stability
        // ---------------------------------------------------------------------
        repeat (4) step_cycle(1'b0, 1'b0, 8'h00, 1'b0, 8'h00);
        repeat (4) step_cycle(1'b1, 1'b0, 8'hAA, 1'b0, 8'hAA);

        // ---------------------------------------------------------------------
        // Section 2: Directed boundary bytes (0x00, 0xFF, 0x55, 0xAA, 0x01, 0x80)
        // ---------------------------------------------------------------------
        send_fast_byte(8'h00);
        send_fast_byte(8'hFF);
        send_fast_byte(8'h55);
        send_fast_byte(8'hAA);
        send_fast_byte(8'h01);
        send_fast_byte(8'h80);

        // ---------------------------------------------------------------------
        // Section 3: Back-to-back zero-gap streaming & ignored valid mid-frame
        // Hold tx_valid=1 with changing tx_data while busy; verifies:
        //   - tx_ready stays 0 during START, DATA, and STOP[0..DIV-2]
        //   - STOP[DIV-1] asserts tx_ready=1 and latches new tx_data into START
        // ---------------------------------------------------------------------
        for (i = 0; i < (10 * FAST_DIV); i = i + 1) begin
            step_cycle(1'b1, 1'b1, 8'hA3, 1'b0, 8'h00);
        end
        for (i = 0; i < (10 * FAST_DIV); i = i + 1) begin
            step_cycle(1'b1, 1'b1, 8'h5C, 1'b0, 8'h00);
        end
        for (i = 0; i < (10 * FAST_DIV); i = i + 1) begin
            step_cycle(1'b1, 1'b1, 8'h39, 1'b0, 8'h00);
        end
        // Return to IDLE after 3rd back-to-back frame finishes
        repeat (2) step_cycle(1'b1, 1'b0, 8'h00, 1'b0, 8'h00);

        // ---------------------------------------------------------------------
        // Section 4: Mid-frame synchronous reset abort + recovery
        // ---------------------------------------------------------------------
        // Launch 0xE7, advance into DATA state, assert rst_n=0, then send 0x4B
        step_cycle(1'b1, 1'b1, 8'hE7, 1'b0, 8'h00);
        repeat (3 * FAST_DIV) step_cycle(1'b1, 1'b0, 8'h00, 1'b0, 8'h00);
        repeat (3) step_cycle(1'b0, 1'b1, 8'hFF, 1'b0, 8'h00);
        repeat (2) step_cycle(1'b1, 1'b0, 8'h00, 1'b0, 8'h00);
        send_fast_byte(8'h4B);

        // ---------------------------------------------------------------------
        // Section 5: Default-parameter DUT (50 MHz / 115200 baud, DIV = 434)
        // Verify two back-to-back frames at full default DIV = 434
        // ---------------------------------------------------------------------
        for (i = 0; i < (10 * DEF_DIV); i = i + 1) begin
            step_cycle(1'b1, 1'b0, 8'h00, 1'b1, 8'hD2);
        end
        for (i = 0; i < (10 * DEF_DIV); i = i + 1) begin
            step_cycle(1'b1, 1'b0, 8'h00, 1'b1, 8'h69);
        end
        repeat (4) step_cycle(1'b1, 1'b0, 8'h00, 1'b0, 8'h00);

        // ---------------------------------------------------------------------
        // Section 6: Fixed-seed constrained-random stress (5000 cycles on fast DUT)
        // ---------------------------------------------------------------------
        for (i = 0; i < 5000; i = i + 1) begin
            logic       r_rst_n;
            logic       r_valid;
            logic [7:0] r_data;
            integer     rnd;
            rnd     = $random(rng_seed);
            // ~0.4% chance of synchronous reset pulse
            r_rst_n = ((rnd & 8'hFF) == 8'h00) ? 1'b0 : 1'b1;
            r_valid = ((rnd >> 8) & 1'b1);
            r_data  = (rnd >> 16) & 8'hFF;
            step_cycle(r_rst_n, r_valid, r_data, 1'b0, 8'h00);
        end

        // Drain any remaining frame cleanly
        repeat (12 * FAST_DIV) step_cycle(1'b1, 1'b0, 8'h00, 1'b0, 8'h00);

        if (f_q_head != f_q_tail) begin
            if (errors == 0) begin
                $display("MISMATCH [rx queue] remaining=%0d unreceived frames", f_q_tail - f_q_head);
            end
            errors = errors + 1;
        end

        $display("Simulation completed: %0d cycles, %0d fast frames, %0d default-DIV frames, %0d errors.",
                 cycles, frames_fast, frames_def, errors);

        if (errors == 0) begin
            $display("TEST PASSED");
        end else begin
            $display("TEST FAILED");
        end

        $finish;
    end

endmodule
