`timescale 1ns/1ps

module tb_dwt97_col_line_array;
    localparam int DATA_W   = 16;
    localparam int MAX_COLS = 3;
    localparam int MAX_LEN  = 8;

    logic clk;
    logic rst_n;
    logic start;
    logic [$clog2(MAX_COLS+1)-1:0] cfg_cols;
    logic [$clog2(MAX_LEN+1)-1:0] cfg_length;
    logic [1:0] cfg_base_band;
    logic in_valid;
    logic in_ready;
    logic signed [DATA_W-1:0] in_data;
    logic [$clog2(MAX_COLS+1)-1:0] in_col;
    logic out_valid;
    logic out_ready;
    logic signed [DATA_W-1:0] out_data;
    logic [1:0] out_band;
    logic [$clog2(MAX_COLS+1)-1:0] out_x;
    logic [$clog2(MAX_LEN+1)-1:0] out_y;
    logic done;
    logic busy;
    logic error;

    int total_cases;
    int total_checked;
    int total_mismatches;

    dwt97_col_line_array #(
        .DATA_W(DATA_W),
        .MAX_COLS(MAX_COLS),
        .MAX_LEN(MAX_LEN)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_cols(cfg_cols),
        .cfg_length(cfg_length),
        .cfg_base_band(cfg_base_band),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_col(in_col),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band),
        .out_x(out_x),
        .out_y(out_y),
        .done(done),
        .busy(busy),
        .error(error)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    function automatic int low_len(input int length);
        low_len = (length >> 1) + (length & 1);
    endfunction

    function automatic int high_len(input int length);
        high_len = length >> 1;
    endfunction

    task automatic apply_reset();
        begin
            rst_n = 1'b0;
            start = 1'b0;
            cfg_cols = '0;
            cfg_length = '0;
            cfg_base_band = '0;
            in_valid = 1'b0;
            in_data = '0;
            in_col = '0;
            out_ready = 1'b1;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic clear_case(
        inout logic signed [DATA_W-1:0] input_matrix [MAX_LEN][MAX_COLS],
        inout logic signed [DATA_W-1:0] expected [4][MAX_COLS][MAX_LEN],
        inout bit expected_valid [4][MAX_COLS][MAX_LEN],
        inout bit seen [4][MAX_COLS][MAX_LEN]
    );
        begin
            for (int y = 0; y < MAX_LEN; y++) begin
                for (int x = 0; x < MAX_COLS; x++) begin
                    input_matrix[y][x] = '0;
                end
            end
            for (int band = 0; band < 4; band++) begin
                for (int x = 0; x < MAX_COLS; x++) begin
                    for (int y = 0; y < MAX_LEN; y++) begin
                        expected[band][x][y] = '0;
                        expected_valid[band][x][y] = 1'b0;
                        seen[band][x][y] = 1'b0;
                    end
                end
            end
        end
    endtask

    task automatic set_expected(
        inout logic signed [DATA_W-1:0] expected [4][MAX_COLS][MAX_LEN],
        inout bit expected_valid [4][MAX_COLS][MAX_LEN],
        input int band,
        input int x,
        input int y,
        input int value
    );
        begin
            expected[band][x][y] = value[DATA_W-1:0];
            expected_valid[band][x][y] = 1'b1;
        end
    endtask

    task automatic drive_and_check(
        input string name,
        input int cols,
        input int length,
        input logic [1:0] base_band,
        input logic signed [DATA_W-1:0] input_matrix [MAX_LEN][MAX_COLS],
        input logic signed [DATA_W-1:0] expected [4][MAX_COLS][MAX_LEN],
        input bit expected_valid [4][MAX_COLS][MAX_LEN],
        inout bit seen [4][MAX_COLS][MAX_LEN]
    );
        int in_idx;
        int checked;
        int expected_total;
        int timeout;
        int y;
        int x;
        int low_band;
        int high_band;
        int band_counts [4];
        int expected_x;
        int expected_y;
        begin
            $display("[CASE] %s cols=%0d length=%0d base_band=%0d", name, cols, length, base_band);
            apply_reset();
            total_cases++;
            in_idx = 0;
            checked = 0;
            expected_total = cols * length;
            timeout = 0;
            low_band = base_band;
            high_band = base_band + 1;
            for (int band = 0; band < 4; band++) begin
                band_counts[band] = 0;
            end

            @(posedge clk);
            cfg_cols <= cols[$bits(cfg_cols)-1:0];
            cfg_length <= length[$bits(cfg_length)-1:0];
            cfg_base_band <= base_band;
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            in_valid <= 1'b1;
            in_col <= '0;
            in_data <= input_matrix[0][0];
            while (checked < expected_total) begin
                @(posedge clk);
                timeout++;
                if (timeout > 80000) begin
                    $display("[FAIL] %s timeout checked=%0d expected=%0d in_idx=%0d",
                             name, checked, expected_total, in_idx);
                    total_mismatches++;
                    disable drive_and_check;
                end

                if (out_valid) begin
                    if ((out_band >= 4) || (out_x >= cols) || (out_y >= length)) begin
                        $display("[FAIL] %s invalid output meta band=%0d x=%0d y=%0d data=%0d",
                                 name, out_band, out_x, out_y, out_data);
                        total_mismatches++;
                    end else begin
                        if ((out_band == low_band) &&
                            (band_counts[low_band] < (cols * low_len(length)))) begin
                            expected_y = band_counts[low_band] / cols;
                            expected_x = band_counts[low_band] % cols;
                            if ((out_x != expected_x) || (out_y != expected_y)) begin
                                $display("[FAIL] %s low-order band=%0d sample=%0d actual=(x=%0d,y=%0d) expected=(x=%0d,y=%0d)",
                                         name, out_band, band_counts[low_band],
                                         out_x, out_y, expected_x, expected_y);
                                total_mismatches++;
                            end
                            band_counts[low_band]++;
                        end else if ((out_band == high_band) &&
                                     (band_counts[high_band] < (cols * high_len(length)))) begin
                            expected_y = band_counts[high_band] / cols;
                            expected_x = band_counts[high_band] % cols;
                            if ((out_x != expected_x) || (out_y != expected_y)) begin
                                $display("[FAIL] %s high-order band=%0d sample=%0d actual=(x=%0d,y=%0d) expected=(x=%0d,y=%0d)",
                                         name, out_band, band_counts[high_band],
                                         out_x, out_y, expected_x, expected_y);
                                total_mismatches++;
                            end
                            band_counts[high_band]++;
                        end else begin
                            $display("[FAIL] %s output band=%0d exceeds expected band count", name, out_band);
                            total_mismatches++;
                        end

                        if (!expected_valid[out_band][out_x][out_y]) begin
                            $display("[FAIL] %s unexpected output band=%0d x=%0d y=%0d data=%0d",
                                     name, out_band, out_x, out_y, out_data);
                            total_mismatches++;
                        end else if (seen[out_band][out_x][out_y]) begin
                            $display("[FAIL] %s duplicate output band=%0d x=%0d y=%0d",
                                     name, out_band, out_x, out_y);
                            total_mismatches++;
                        end else if (out_data !== expected[out_band][out_x][out_y]) begin
                            $display("[FAIL] %s mismatch band=%0d x=%0d y=%0d actual=%0d expected=%0d",
                                     name, out_band, out_x, out_y, out_data, expected[out_band][out_x][out_y]);
                            total_mismatches++;
                        end else begin
                            seen[out_band][out_x][out_y] = 1'b1;
                        end
                    end
                    checked++;
                    total_checked++;
                end

                if (in_valid && in_ready) begin
                    in_idx++;
                    if (in_idx < (cols * length)) begin
                        y = in_idx / cols;
                        x = in_idx % cols;
                        in_col <= x[$bits(in_col)-1:0];
                        in_data <= input_matrix[y][x];
                    end else begin
                        in_valid <= 1'b0;
                        in_col <= '0;
                        in_data <= '0;
                    end
                end
            end

            for (int cx = 0; cx < cols; cx++) begin
                for (int ly = 0; ly < low_len(length); ly++) begin
                    if (!seen[low_band][cx][ly]) begin
                        $display("[FAIL] %s missing low band=%0d x=%0d y=%0d", name, low_band, cx, ly);
                        total_mismatches++;
                    end
                end
                for (int hy = 0; hy < high_len(length); hy++) begin
                    if (!seen[high_band][cx][hy]) begin
                        $display("[FAIL] %s missing high band=%0d x=%0d y=%0d", name, high_band, cx, hy);
                        total_mismatches++;
                    end
                end
            end
            if (band_counts[low_band] != (cols * low_len(length))) begin
                $display("[FAIL] %s low band count=%0d expected=%0d",
                         name, band_counts[low_band], cols * low_len(length));
                total_mismatches++;
            end
            if (band_counts[high_band] != (cols * high_len(length))) begin
                $display("[FAIL] %s high band count=%0d expected=%0d",
                         name, band_counts[high_band], cols * high_len(length));
                total_mismatches++;
            end

            timeout = 0;
            while (!done) begin
                @(posedge clk);
                timeout++;
                if (timeout > 4000) begin
                    $display("[FAIL] %s timeout waiting for done", name);
                    total_mismatches++;
                    disable drive_and_check;
                end
            end

            if (error) begin
                $display("[FAIL] %s unexpected error", name);
                total_mismatches++;
            end
        end
    endtask

    task automatic run_low_path_case();
        logic signed [DATA_W-1:0] input_matrix [MAX_LEN][MAX_COLS];
        logic signed [DATA_W-1:0] expected [4][MAX_COLS][MAX_LEN];
        bit expected_valid [4][MAX_COLS][MAX_LEN];
        bit seen [4][MAX_COLS][MAX_LEN];
        begin
            clear_case(input_matrix, expected, expected_valid, seen);

            input_matrix[0][0] = 7;   input_matrix[0][1] = 10;
            input_matrix[1][0] = -3;  input_matrix[1][1] = 4;
            input_matrix[2][0] = 0;   input_matrix[2][1] = 8;
            input_matrix[3][0] = 11;  input_matrix[3][1] = 0;
            input_matrix[4][0] = -8;  input_matrix[4][1] = 2;

            set_expected(expected, expected_valid, 0, 0, 0, 1);
            set_expected(expected, expected_valid, 0, 0, 1, 1);
            set_expected(expected, expected_valid, 0, 0, 2, 1);
            set_expected(expected, expected_valid, 1, 0, 0, -7);
            set_expected(expected, expected_valid, 1, 0, 1, 11);

            set_expected(expected, expected_valid, 0, 1, 0, 10);
            set_expected(expected, expected_valid, 0, 1, 1, 7);
            set_expected(expected, expected_valid, 0, 1, 2, 0);
            set_expected(expected, expected_valid, 1, 1, 0, -4);
            set_expected(expected, expected_valid, 1, 1, 1, -3);

            drive_and_check("low_cols2_len5", 2, 5, 2'd0,
                            input_matrix, expected, expected_valid, seen);
        end
    endtask

    task automatic run_high_path_case();
        logic signed [DATA_W-1:0] input_matrix [MAX_LEN][MAX_COLS];
        logic signed [DATA_W-1:0] expected [4][MAX_COLS][MAX_LEN];
        bit expected_valid [4][MAX_COLS][MAX_LEN];
        bit seen [4][MAX_COLS][MAX_LEN];
        begin
            clear_case(input_matrix, expected, expected_valid, seen);

            input_matrix[0][0] = 3;   input_matrix[0][1] = 1;  input_matrix[0][2] = 6;
            input_matrix[1][0] = 9;   input_matrix[1][1] = 2;  input_matrix[1][2] = -2;
            input_matrix[2][0] = 12;  input_matrix[2][1] = 4;  input_matrix[2][2] = 5;
            input_matrix[3][0] = -5;  input_matrix[3][1] = 8;  input_matrix[3][2] = 7;

            set_expected(expected, expected_valid, 2, 0, 0, 9);
            set_expected(expected, expected_valid, 2, 0, 1, 10);
            set_expected(expected, expected_valid, 3, 0, 0, 3);
            set_expected(expected, expected_valid, 3, 0, 1, -15);

            set_expected(expected, expected_valid, 2, 1, 0, 2);
            set_expected(expected, expected_valid, 2, 1, 1, 8);
            set_expected(expected, expected_valid, 3, 1, 0, 0);
            set_expected(expected, expected_valid, 3, 1, 1, 3);

            set_expected(expected, expected_valid, 2, 2, 0, 2);
            set_expected(expected, expected_valid, 2, 2, 1, 5);
            set_expected(expected, expected_valid, 3, 2, 0, -6);
            set_expected(expected, expected_valid, 3, 2, 1, 2);

            drive_and_check("high_cols3_len4", 3, 4, 2'd2,
                            input_matrix, expected, expected_valid, seen);
        end
    endtask

    task automatic run_len8_case();
        logic signed [DATA_W-1:0] input_matrix [MAX_LEN][MAX_COLS];
        logic signed [DATA_W-1:0] expected [4][MAX_COLS][MAX_LEN];
        bit expected_valid [4][MAX_COLS][MAX_LEN];
        bit seen [4][MAX_COLS][MAX_LEN];
        begin
            clear_case(input_matrix, expected, expected_valid, seen);

            input_matrix[0][0] = 255;   input_matrix[0][1] = 3;   input_matrix[0][2] = -12;
            input_matrix[1][0] = -12;   input_matrix[1][1] = 9;   input_matrix[1][2] = 0;
            input_matrix[2][0] = 0;     input_matrix[2][1] = 12;  input_matrix[2][2] = 33;
            input_matrix[3][0] = 33;    input_matrix[3][1] = -5;  input_matrix[3][2] = -128;
            input_matrix[4][0] = -128;  input_matrix[4][1] = 7;   input_matrix[4][2] = 64;
            input_matrix[5][0] = 64;    input_matrix[5][1] = 11;  input_matrix[5][2] = 17;
            input_matrix[6][0] = 17;    input_matrix[6][1] = -8;  input_matrix[6][2] = -5;
            input_matrix[7][0] = -5;    input_matrix[7][1] = 2;   input_matrix[7][2] = 6;

            set_expected(expected, expected_valid, 0, 0, 0, 198);
            set_expected(expected, expected_valid, 0, 0, 1, -6);
            set_expected(expected, expected_valid, 0, 0, 2, -63);
            set_expected(expected, expected_valid, 0, 0, 3, 40);
            set_expected(expected, expected_valid, 1, 0, 0, -124);
            set_expected(expected, expected_valid, 1, 0, 1, 96);
            set_expected(expected, expected_valid, 1, 0, 2, 97);
            set_expected(expected, expected_valid, 1, 0, 3, -41);

            set_expected(expected, expected_valid, 0, 1, 0, 9);
            set_expected(expected, expected_valid, 0, 1, 1, 11);
            set_expected(expected, expected_valid, 0, 1, 2, 7);
            set_expected(expected, expected_valid, 0, 1, 3, -1);
            set_expected(expected, expected_valid, 1, 1, 0, 3);
            set_expected(expected, expected_valid, 1, 1, 1, -13);
            set_expected(expected, expected_valid, 1, 1, 2, 10);
            set_expected(expected, expected_valid, 1, 1, 3, 8);

            set_expected(expected, expected_valid, 0, 2, 0, -7);
            set_expected(expected, expected_valid, 0, 2, 1, -25);
            set_expected(expected, expected_valid, 0, 2, 2, 9);
            set_expected(expected, expected_valid, 0, 2, 3, 5);
            set_expected(expected, expected_valid, 1, 2, 0, 3);
            set_expected(expected, expected_valid, 1, 2, 1, -144);
            set_expected(expected, expected_valid, 1, 2, 2, -4);
            set_expected(expected, expected_valid, 1, 2, 3, 16);

            drive_and_check("low_cols3_len8_mixed", 3, 8, 2'd0,
                            input_matrix, expected, expected_valid, seen);
        end
    endtask

    initial begin
        total_cases = 0;
        total_checked = 0;
        total_mismatches = 0;

        run_low_path_case();
        run_high_path_case();
        run_len8_case();

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt97_col_line_array cases=%0d checked=%0d mismatches=%0d",
                     total_cases, total_checked, total_mismatches);
        end else begin
            $display("[FAIL] tb_dwt97_col_line_array cases=%0d checked=%0d mismatches=%0d",
                     total_cases, total_checked, total_mismatches);
            $fatal(1);
        end
        $finish;
    end
endmodule
