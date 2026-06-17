`timescale 1ns/1ps

module tb_dwt_top;
    localparam int IN_W    = 8;
    localparam int WORK_W  = 12;
    localparam int MAX_W   = 17;
    localparam int MAX_H   = 15;
    localparam int MAX_PIX = MAX_W * MAX_H;

    logic clk;
    logic rst_n;
    logic cfg_start;
    logic [$clog2(MAX_W+1)-1:0] cfg_width;
    logic [$clog2(MAX_H+1)-1:0] cfg_height;
    logic status_busy;
    logic status_done;
    logic status_error;
    logic in_valid;
    logic in_ready;
    logic [IN_W-1:0] in_data;
    logic in_sof;
    logic in_eol;
    logic in_eof;
    logic out_valid;
    logic out_ready;
    logic signed [WORK_W-1:0] out_data;
    logic [1:0] out_band;

    int total_checked;
    int total_mismatches;

    dwt_top #(
        .IN_W(IN_W),
        .WORK_W(WORK_W),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .cfg_start(cfg_start),
        .cfg_width(cfg_width),
        .cfg_height(cfg_height),
        .status_busy(status_busy),
        .status_done(status_done),
        .status_error(status_error),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_sof(in_sof),
        .in_eol(in_eol),
        .in_eof(in_eof),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic apply_reset();
        begin
            rst_n = 1'b0;
            cfg_start = 1'b0;
            cfg_width = '0;
            cfg_height = '0;
            in_valid = 1'b0;
            in_data = '0;
            in_sof = 1'b0;
            in_eol = 1'b0;
            in_eof = 1'b0;
            out_ready = 1'b1;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic drive_config(input int width, input int height);
        begin
            @(negedge clk);
            cfg_width = width[$bits(cfg_width)-1:0];
            cfg_height = height[$bits(cfg_height)-1:0];
            cfg_start = 1'b1;
            @(negedge clk);
            cfg_start = 1'b0;
        end
    endtask

    task automatic send_pixel(
        input logic [IN_W-1:0] data,
        input logic sof,
        input logic eol,
        input logic eof
    );
        int timeout;
        begin
            timeout = 0;
            @(negedge clk);
            in_valid = 1'b1;
            in_data = data;
            in_sof = sof;
            in_eol = eol;
            in_eof = eof;

            while (!in_ready) begin
                @(posedge clk);
                timeout++;
                if (timeout > 2000) begin
                    $display("[FAIL] timeout waiting for in_ready");
                    total_mismatches++;
                    disable send_pixel;
                end
            end

            @(posedge clk);
        end
    endtask

    task automatic finish_input();
        begin
            @(negedge clk);
            in_valid = 1'b0;
            in_data = '0;
            in_sof = 1'b0;
            in_eol = 1'b0;
            in_eof = 1'b0;
        end
    endtask

    task automatic send_2x2_stream(input bit bad_sof, input bit bad_eol, input bit bad_eof);
        begin
            send_pixel(8'd1, !bad_sof, 1'b0, 1'b0);
            send_pixel(8'd2, 1'b0, !bad_eol, 1'b0);
            send_pixel(8'd3, 1'b0, 1'b0, 1'b0);
            send_pixel(8'd4, 1'b0, 1'b1, !bad_eof);
            finish_input();
        end
    endtask

    task automatic run_good_2x2();
        logic signed [WORK_W-1:0] expected_data [4];
        logic [1:0] expected_band [4];
        int out_idx;
        int timeout;
        begin
            $display("[CASE] top_good_2x2");
            apply_reset();
            expected_data[0] = 12'sd3; expected_band[0] = 2'd0;
            expected_data[1] = 12'sd2; expected_band[1] = 2'd1;
            expected_data[2] = 12'sd1; expected_band[2] = 2'd2;
            expected_data[3] = 12'sd0; expected_band[3] = 2'd3;

            drive_config(2, 2);
            send_2x2_stream(1'b0, 1'b0, 1'b0);

            out_idx = 0;
            timeout = 0;
            while (out_idx < 4) begin
                @(posedge clk);
                timeout++;
                if (timeout > 10000) begin
                    $display("[FAIL] top_good_2x2 timeout waiting for output");
                    total_mismatches++;
                    disable run_good_2x2;
                end

                if (out_valid) begin
                    total_checked++;
                    if ((out_data !== expected_data[out_idx]) || (out_band !== expected_band[out_idx])) begin
                        $display("[FAIL] top_good_2x2 sample %0d actual=(band=%0d,data=%0d) expected=(band=%0d,data=%0d)",
                                 out_idx, out_band, out_data, expected_band[out_idx], expected_data[out_idx]);
                        total_mismatches++;
                    end
                    out_idx++;
                end
            end

            while (!status_done) begin
                @(posedge clk);
                timeout++;
                if (timeout > 12000) begin
                    $display("[FAIL] top_good_2x2 timeout waiting for done");
                    total_mismatches++;
                    disable run_good_2x2;
                end
            end

            if (status_error) begin
                $display("[FAIL] top_good_2x2 unexpected status_error");
                total_mismatches++;
            end
        end
    endtask

    task automatic wait_done_without_output(input string name);
        int timeout;
        int seen_output;
        begin
            timeout = 0;
            seen_output = 0;
            while (!status_done) begin
                @(posedge clk);
                timeout++;
                if (out_valid) begin
                    seen_output++;
                end
                if (timeout > 12000) begin
                    $display("[FAIL] %s timeout waiting for done", name);
                    total_mismatches++;
                    disable wait_done_without_output;
                end
            end

            repeat (4) begin
                @(posedge clk);
                if (out_valid) begin
                    seen_output++;
                end
            end

            if (!status_error) begin
                $display("[FAIL] %s expected status_error", name);
                total_mismatches++;
            end

            if (seen_output != 0) begin
                $display("[FAIL] %s expected no visible output, saw %0d samples", name, seen_output);
                total_mismatches++;
            end
        end
    endtask

    task automatic run_bad_stream_case(input string name, input bit bad_sof, input bit bad_eol, input bit bad_eof);
        begin
            $display("[CASE] %s", name);
            apply_reset();
            drive_config(2, 2);
            send_2x2_stream(bad_sof, bad_eol, bad_eof);
            wait_done_without_output(name);
        end
    endtask

    task automatic run_bad_cfg_case();
        begin
            $display("[CASE] top_bad_cfg_zero_width");
            apply_reset();
            drive_config(0, 2);
            repeat (4) @(posedge clk);
            total_checked++;
            if (!status_error || !status_done || status_busy || out_valid) begin
                $display("[FAIL] top_bad_cfg_zero_width status_error=%0b done=%0b busy=%0b out_valid=%0b",
                         status_error, status_done, status_busy, out_valid);
                total_mismatches++;
            end
        end
    endtask

    initial begin
        total_checked = 0;
        total_mismatches = 0;

        run_good_2x2();
        run_bad_stream_case("top_bad_sof", 1'b1, 1'b0, 1'b0);
        run_bad_stream_case("top_bad_eol", 1'b0, 1'b1, 1'b0);
        run_bad_stream_case("top_bad_eof", 1'b0, 1'b0, 1'b1);
        run_bad_cfg_case();

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt_top checked=%0d mismatches=0", total_checked);
            $finish;
        end else begin
            $display("[FAIL] tb_dwt_top checked=%0d mismatches=%0d", total_checked, total_mismatches);
            $fatal(1);
        end
    end
endmodule
