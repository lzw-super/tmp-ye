`timescale 1ns/1ps

module tb_dwt53_col_line_buffer;
    localparam int DATA_W = 12;
    localparam int MAX_LEN = 8;
    localparam int MAX_OUT = 8;

    logic clk;
    logic rst_n;
    logic start;
    logic [$clog2(MAX_LEN+1)-1:0] cfg_length;
    logic in_valid;
    logic in_ready;
    logic signed [DATA_W-1:0] in_data;
    logic out_valid;
    logic out_ready;
    logic signed [DATA_W-1:0] out_data;
    logic out_is_high;
    logic [$clog2(MAX_LEN+1)-1:0] out_index;
    logic done;
    logic busy;
    logic error;

    int total_cases;
    int total_checked;
    int total_mismatches;

    dwt53_col_line_buffer #(
        .IN_W(DATA_W),
        .OUT_W(DATA_W),
        .MAX_LEN(MAX_LEN)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_length(cfg_length),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_is_high(out_is_high),
        .out_index(out_index),
        .done(done),
        .busy(busy),
        .error(error)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic apply_reset();
        begin
            rst_n = 1'b0;
            start = 1'b0;
            cfg_length = '0;
            in_valid = 1'b0;
            in_data = '0;
            out_ready = 1'b1;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic clear_vectors(
        inout logic signed [DATA_W-1:0] input_vec [MAX_LEN],
        inout logic signed [DATA_W-1:0] expected_data [MAX_OUT],
        inout logic expected_is_high [MAX_OUT],
        inout logic [$clog2(MAX_LEN+1)-1:0] expected_index [MAX_OUT]
    );
        begin
            for (int i = 0; i < MAX_LEN; i++) begin
                input_vec[i] = '0;
            end
            for (int i = 0; i < MAX_OUT; i++) begin
                expected_data[i] = '0;
                expected_is_high[i] = 1'b0;
                expected_index[i] = '0;
            end
        end
    endtask

    task automatic run_case(
        input string name,
        input int length,
        input logic signed [DATA_W-1:0] input_vec [MAX_LEN],
        input logic signed [DATA_W-1:0] expected_data [MAX_OUT],
        input logic expected_is_high [MAX_OUT],
        input logic [$clog2(MAX_LEN+1)-1:0] expected_index [MAX_OUT]
    );
        int in_idx;
        int out_idx;
        int timeout;
        begin
            $display("[CASE] %s length=%0d", name, length);
            apply_reset();
            total_cases++;
            in_idx = 0;
            out_idx = 0;
            timeout = 0;

            @(posedge clk);
            cfg_length <= length[$bits(cfg_length)-1:0];
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            in_valid <= 1'b1;
            in_data <= input_vec[0];
            while (out_idx < length) begin
                @(posedge clk);
                timeout++;
                if (timeout > 4000) begin
                    $display("[FAIL] %s timeout waiting for streaming progress", name);
                    total_mismatches++;
                    disable run_case;
                end

                if (out_valid) begin
                    total_checked++;
                    if ((out_data !== expected_data[out_idx]) ||
                        (out_is_high !== expected_is_high[out_idx]) ||
                        (out_index !== expected_index[out_idx])) begin
                        $display("[FAIL] %s sample=%0d actual=(high=%0b,index=%0d,data=%0d) expected=(high=%0b,index=%0d,data=%0d)",
                                 name, out_idx, out_is_high, out_index, out_data,
                                 expected_is_high[out_idx], expected_index[out_idx], expected_data[out_idx]);
                        total_mismatches++;
                    end
                    out_idx++;
                end

                if (in_ready) begin
                    in_idx++;
                    if (in_idx < length) begin
                        in_data <= input_vec[in_idx];
                    end else begin
                        in_valid <= 1'b0;
                        in_data <= '0;
                    end
                end
            end

            if (in_idx != length) begin
                $display("[FAIL] %s accepted input count=%0d expected=%0d", name, in_idx, length);
                total_mismatches++;
            end

            timeout = 0;
            while (!done) begin
                @(posedge clk);
                timeout++;
                if (timeout > 2000) begin
                    $display("[FAIL] %s timeout waiting for done", name);
                    total_mismatches++;
                    disable run_case;
                end
            end

            if (error) begin
                $display("[FAIL] %s unexpected error", name);
                total_mismatches++;
            end
        end
    endtask

    task automatic expect_item(
        inout logic signed [DATA_W-1:0] expected_data [MAX_OUT],
        inout logic expected_is_high [MAX_OUT],
        inout logic [$clog2(MAX_LEN+1)-1:0] expected_index [MAX_OUT],
        input int idx,
        input bit is_high,
        input int sample_idx,
        input int data
    );
        begin
            expected_data[idx] = data[DATA_W-1:0];
            expected_is_high[idx] = is_high;
            expected_index[idx] = sample_idx[$bits(expected_index[0])-1:0];
        end
    endtask

    task automatic run_literal_case(
        input string name,
        input int length,
        input logic signed [DATA_W-1:0] v0,
        input logic signed [DATA_W-1:0] v1,
        input logic signed [DATA_W-1:0] v2,
        input logic signed [DATA_W-1:0] v3,
        input logic signed [DATA_W-1:0] v4,
        input logic signed [DATA_W-1:0] v5
    );
        logic signed [DATA_W-1:0] input_vec [MAX_LEN];
        logic signed [DATA_W-1:0] expected_data [MAX_OUT];
        logic expected_is_high [MAX_OUT];
        logic [$clog2(MAX_LEN+1)-1:0] expected_index [MAX_OUT];
        begin
            clear_vectors(input_vec, expected_data, expected_is_high, expected_index);
            input_vec[0] = v0;
            input_vec[1] = v1;
            input_vec[2] = v2;
            input_vec[3] = v3;
            input_vec[4] = v4;
            input_vec[5] = v5;

            unique case (name)
                "len1": begin
                    expect_item(expected_data, expected_is_high, expected_index, 0, 1'b0, 0, 10);
                end
                "len2": begin
                    expect_item(expected_data, expected_is_high, expected_index, 0, 1'b0, 0, 7);
                    expect_item(expected_data, expected_is_high, expected_index, 1, 1'b1, 0, -6);
                end
                "len3": begin
                    expect_item(expected_data, expected_is_high, expected_index, 0, 1'b0, 0, 8);
                    expect_item(expected_data, expected_is_high, expected_index, 1, 1'b1, 0, -5);
                    expect_item(expected_data, expected_is_high, expected_index, 2, 1'b0, 1, 6);
                end
                "len4": begin
                    expect_item(expected_data, expected_is_high, expected_index, 0, 1'b0, 0, 4);
                    expect_item(expected_data, expected_is_high, expected_index, 1, 1'b1, 0, 2);
                    expect_item(expected_data, expected_is_high, expected_index, 2, 1'b0, 1, 8);
                    expect_item(expected_data, expected_is_high, expected_index, 3, 1'b1, 1, -17);
                end
                "len5": begin
                    expect_item(expected_data, expected_is_high, expected_index, 0, 1'b0, 0, 4);
                    expect_item(expected_data, expected_is_high, expected_index, 1, 1'b1, 0, -6);
                    expect_item(expected_data, expected_is_high, expected_index, 2, 1'b0, 1, 2);
                    expect_item(expected_data, expected_is_high, expected_index, 3, 1'b1, 1, 15);
                    expect_item(expected_data, expected_is_high, expected_index, 4, 1'b0, 2, 0);
                end
                default: begin
                    expect_item(expected_data, expected_is_high, expected_index, 0, 1'b0, 0, 1);
                    expect_item(expected_data, expected_is_high, expected_index, 1, 1'b1, 0, 0);
                    expect_item(expected_data, expected_is_high, expected_index, 2, 1'b0, 1, 4);
                    expect_item(expected_data, expected_is_high, expected_index, 3, 1'b1, 1, -2);
                    expect_item(expected_data, expected_is_high, expected_index, 4, 1'b0, 2, 20);
                    expect_item(expected_data, expected_is_high, expected_index, 5, 1'b1, 2, 16);
                end
            endcase

            run_case(name, length, input_vec, expected_data, expected_is_high, expected_index);
        end
    endtask

    initial begin
        total_cases = 0;
        total_checked = 0;
        total_mismatches = 0;

        run_literal_case("len1", 1, 10, 0, 0, 0, 0, 0);
        run_literal_case("len2", 2, 10, 4, 0, 0, 0, 0);
        run_literal_case("len3", 3, 10, 4, 8, 0, 0, 0);
        run_literal_case("len4", 4, 3, 9, 12, -5, 0, 0);
        run_literal_case("len5", 5, 7, -3, 0, 11, -8, 0);
        run_literal_case("len6", 6, 1, 2, 4, 8, 16, 32);

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt53_col_line_buffer cases=%0d checked=%0d mismatches=%0d",
                     total_cases, total_checked, total_mismatches);
        end else begin
            $display("[FAIL] tb_dwt53_col_line_buffer cases=%0d checked=%0d mismatches=%0d",
                     total_cases, total_checked, total_mismatches);
            $fatal(1);
        end
        $finish;
    end
endmodule
