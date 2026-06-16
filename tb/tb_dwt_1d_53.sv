`timescale 1ns/1ps

module tb_dwt_1d_53;
    localparam int DATA_W = 12;
    localparam int MAX_N  = 16;

    logic clk;
    logic rst_n;
    logic start;
    logic [$clog2(MAX_N+1)-1:0] cfg_len;
    logic in_valid;
    logic in_ready;
    logic signed [DATA_W-1:0] in_data;
    logic out_valid;
    logic out_ready;
    logic signed [DATA_W-1:0] out_data;
    logic out_is_high;
    logic done;
    logic busy;
    logic error;

    int total_checked;
    int total_mismatches;

    dwt_1d_53 #(
        .IN_W(DATA_W),
        .OUT_W(DATA_W),
        .MAX_N(MAX_N)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_len(cfg_len),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_is_high(out_is_high),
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
            cfg_len = '0;
            in_valid = 1'b0;
            in_data = '0;
            out_ready = 1'b1;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic run_case(
        input string name,
        input int len,
        input logic signed [DATA_W-1:0] input_vec [MAX_N],
        input logic signed [DATA_W-1:0] expected_vec [MAX_N]
    );
        int in_idx;
        int out_idx;
        int expected_count;
        int timeout;
        begin
            $display("[CASE] %s len=%0d", name, len);
            expected_count = len;
            in_idx = 0;
            out_idx = 0;
            timeout = 0;

            @(posedge clk);
            cfg_len <= len[$bits(cfg_len)-1:0];
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            while (in_idx < len) begin
                @(posedge clk);
                timeout++;
                if (timeout > 1000) begin
                    $display("[FAIL] %s timeout waiting for in_ready", name);
                    total_mismatches++;
                    disable run_case;
                end
                in_valid <= 1'b1;
                in_data <= input_vec[in_idx];
                if (in_ready) begin
                    in_idx++;
                end
            end
            @(posedge clk);
            in_valid <= 1'b0;
            in_data <= '0;

            while (out_idx < expected_count) begin
                @(posedge clk);
                timeout++;
                if (timeout > 1000) begin
                    $display("[FAIL] %s timeout waiting for output", name);
                    total_mismatches++;
                    disable run_case;
                end
                if (out_valid) begin
                    total_checked++;
                    if (out_data !== expected_vec[out_idx]) begin
                        $display("[FAIL] %s sample %0d actual=%0d expected=%0d high=%0b",
                                 name, out_idx, out_data, expected_vec[out_idx], out_is_high);
                        total_mismatches++;
                    end
                    out_idx++;
                end
            end

            timeout = 0;
            while (!done) begin
                @(posedge clk);
                timeout++;
                if (timeout > 1000) begin
                    $display("[FAIL] %s timeout waiting for done", name);
                    total_mismatches++;
                    disable run_case;
                end
            end

            if (error) begin
                $display("[FAIL] %s unexpected error", name);
                total_mismatches++;
            end

            repeat (2) @(posedge clk);
        end
    endtask

    task automatic clear_vec(output logic signed [DATA_W-1:0] vec [MAX_N]);
        int i;
        begin
            for (i = 0; i < MAX_N; i++) begin
                vec[i] = '0;
            end
        end
    endtask

    initial begin
        logic signed [DATA_W-1:0] input_vec [MAX_N];
        logic signed [DATA_W-1:0] expected_vec [MAX_N];

        total_checked = 0;
        total_mismatches = 0;
        apply_reset();

        clear_vec(input_vec);
        clear_vec(expected_vec);
        input_vec[0] = 12'sd5;
        expected_vec[0] = 12'sd5;
        run_case("single", 1, input_vec, expected_vec);

        clear_vec(input_vec);
        clear_vec(expected_vec);
        input_vec[0] = 12'sd4;
        input_vec[1] = 12'sd8;
        input_vec[2] = 12'sd6;
        input_vec[3] = 12'sd10;
        expected_vec[0] = 12'sd6;
        expected_vec[1] = 12'sd8;
        expected_vec[2] = 12'sd3;
        expected_vec[3] = 12'sd4;
        run_case("even4", 4, input_vec, expected_vec);

        clear_vec(input_vec);
        clear_vec(expected_vec);
        input_vec[0] = 12'sd0;
        input_vec[1] = 12'sd255;
        input_vec[2] = 12'sd1;
        input_vec[3] = 12'sd254;
        input_vec[4] = 12'sd2;
        expected_vec[0] = 12'sd128;
        expected_vec[1] = 12'sd128;
        expected_vec[2] = 12'sd129;
        expected_vec[3] = 12'sd255;
        expected_vec[4] = 12'sd253;
        run_case("odd5", 5, input_vec, expected_vec);

        clear_vec(input_vec);
        clear_vec(expected_vec);
        input_vec[0] = -12'sd3;
        input_vec[1] = 12'sd7;
        input_vec[2] = -12'sd11;
        input_vec[3] = 12'sd15;
        input_vec[4] = -12'sd19;
        input_vec[5] = 12'sd23;
        input_vec[6] = -12'sd29;
        expected_vec[0] = 12'sd4;
        expected_vec[1] = 12'sd0;
        expected_vec[2] = 12'sd0;
        expected_vec[3] = -12'sd5;
        expected_vec[4] = 12'sd14;
        expected_vec[5] = 12'sd30;
        expected_vec[6] = 12'sd47;
        run_case("signed7", 7, input_vec, expected_vec);

        clear_vec(input_vec);
        clear_vec(expected_vec);
        for (int i = 0; i < 8; i++) begin
            input_vec[i] = i[DATA_W-1:0];
        end
        expected_vec[0] = 12'sd0;
        expected_vec[1] = 12'sd2;
        expected_vec[2] = 12'sd4;
        expected_vec[3] = 12'sd6;
        expected_vec[4] = 12'sd0;
        expected_vec[5] = 12'sd0;
        expected_vec[6] = 12'sd0;
        expected_vec[7] = 12'sd1;
        run_case("ramp8", 8, input_vec, expected_vec);

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt_1d_53 checked=%0d mismatches=0", total_checked);
            $finish;
        end else begin
            $display("[FAIL] tb_dwt_1d_53 checked=%0d mismatches=%0d", total_checked, total_mismatches);
            $fatal(1);
        end
    end

endmodule
