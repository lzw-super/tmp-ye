`timescale 1ns/1ps

module tb_dwt_2d_frame;
    localparam int DATA_W = 12;
    localparam int MAX_W  = 8;
    localparam int MAX_H  = 8;
    localparam int MAX_PIX = MAX_W * MAX_H;

    logic clk;
    logic rst_n;
    logic start;
    logic [$clog2(MAX_W+1)-1:0] cfg_width;
    logic [$clog2(MAX_H+1)-1:0] cfg_height;
    logic in_valid;
    logic in_ready;
    logic signed [DATA_W-1:0] in_data;
    logic out_valid;
    logic out_ready;
    logic signed [DATA_W-1:0] out_data;
    logic [1:0] out_band;
    logic done;
    logic busy;
    logic error;

    int total_checked;
    int total_mismatches;

    dwt_2d_frame #(
        .IN_W(DATA_W),
        .OUT_W(DATA_W),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_width(cfg_width),
        .cfg_height(cfg_height),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band),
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
            cfg_width = '0;
            cfg_height = '0;
            in_valid = 1'b0;
            in_data = '0;
            out_ready = 1'b1;
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (2) @(posedge clk);
        end
    endtask

    task automatic clear_data(output logic signed [DATA_W-1:0] vec [MAX_PIX]);
        for (int i = 0; i < MAX_PIX; i++) begin
            vec[i] = '0;
        end
    endtask

    task automatic clear_bands(output logic [1:0] vec [MAX_PIX]);
        for (int i = 0; i < MAX_PIX; i++) begin
            vec[i] = '0;
        end
    endtask

    task automatic run_case(
        input string name,
        input int width,
        input int height,
        input logic signed [DATA_W-1:0] input_vec [MAX_PIX],
        input logic signed [DATA_W-1:0] expected_vec [MAX_PIX],
        input logic [1:0] expected_band [MAX_PIX]
    );
        int in_idx;
        int out_idx;
        int total_count;
        int timeout;
        begin
            $display("[CASE] %s width=%0d height=%0d", name, width, height);
            in_idx = 0;
            out_idx = 0;
            total_count = width * height;
            timeout = 0;

            @(posedge clk);
            cfg_width <= width[$bits(cfg_width)-1:0];
            cfg_height <= height[$bits(cfg_height)-1:0];
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            while (in_idx < total_count) begin
                @(posedge clk);
                timeout++;
                if (timeout > 2000) begin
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

            timeout = 0;
            while (out_idx < total_count) begin
                @(posedge clk);
                timeout++;
                if (timeout > 10000) begin
                    $display("[FAIL] %s timeout waiting for output", name);
                    total_mismatches++;
                    disable run_case;
                end
                if (out_valid) begin
                    total_checked++;
                    if ((out_data !== expected_vec[out_idx]) || (out_band !== expected_band[out_idx])) begin
                        $display("[FAIL] %s sample %0d actual=(band=%0d,data=%0d) expected=(band=%0d,data=%0d)",
                                 name, out_idx, out_band, out_data, expected_band[out_idx], expected_vec[out_idx]);
                        total_mismatches++;
                    end
                    out_idx++;
                end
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

            repeat (2) @(posedge clk);
        end
    endtask

    initial begin
        logic signed [DATA_W-1:0] input_vec [MAX_PIX];
        logic signed [DATA_W-1:0] expected_vec [MAX_PIX];
        logic [1:0] expected_band [MAX_PIX];

        total_checked = 0;
        total_mismatches = 0;
        apply_reset();

        clear_data(input_vec);
        clear_data(expected_vec);
        clear_bands(expected_band);
        input_vec[0] = 12'sd1;
        input_vec[1] = 12'sd2;
        input_vec[2] = 12'sd3;
        input_vec[3] = 12'sd4;
        expected_vec[0] = 12'sd3; expected_band[0] = 2'd0;
        expected_vec[1] = 12'sd2; expected_band[1] = 2'd1;
        expected_vec[2] = 12'sd1; expected_band[2] = 2'd2;
        expected_vec[3] = 12'sd0; expected_band[3] = 2'd3;
        run_case("small2x2", 2, 2, input_vec, expected_vec, expected_band);

        clear_data(input_vec);
        clear_data(expected_vec);
        clear_bands(expected_band);
        for (int i = 0; i < 15; i++) begin
            input_vec[i] = i[DATA_W-1:0];
        end
        expected_vec[0]  = 12'sd0;  expected_band[0]  = 2'd0;
        expected_vec[1]  = 12'sd2;  expected_band[1]  = 2'd0;
        expected_vec[2]  = 12'sd4;  expected_band[2]  = 2'd0;
        expected_vec[3]  = 12'sd10; expected_band[3]  = 2'd0;
        expected_vec[4]  = 12'sd12; expected_band[4]  = 2'd0;
        expected_vec[5]  = 12'sd14; expected_band[5]  = 2'd0;
        expected_vec[6]  = 12'sd0;  expected_band[6]  = 2'd1;
        expected_vec[7]  = 12'sd0;  expected_band[7]  = 2'd1;
        expected_vec[8]  = 12'sd0;  expected_band[8]  = 2'd1;
        expected_vec[9]  = 12'sd0;  expected_band[9]  = 2'd2;
        expected_vec[10] = 12'sd0;  expected_band[10] = 2'd2;
        expected_vec[11] = 12'sd0;  expected_band[11] = 2'd2;
        expected_vec[12] = 12'sd0;  expected_band[12] = 2'd2;
        expected_vec[13] = 12'sd0;  expected_band[13] = 2'd3;
        expected_vec[14] = 12'sd0;  expected_band[14] = 2'd3;
        run_case("ramp5x3", 5, 3, input_vec, expected_vec, expected_band);

        clear_data(input_vec);
        clear_data(expected_vec);
        clear_bands(expected_band);
        for (int y = 0; y < 3; y++) begin
            for (int x = 0; x < 5; x++) begin
                input_vec[y * 5 + x] = ((x + y) & 1) ? 12'sd255 : 12'sd0;
            end
        end
        expected_vec[0]  = 12'sd128;  expected_band[0]  = 2'd0;
        expected_vec[1]  = 12'sd128;  expected_band[1]  = 2'd0;
        expected_vec[2]  = 12'sd128;  expected_band[2]  = 2'd0;
        expected_vec[3]  = 12'sd128;  expected_band[3]  = 2'd0;
        expected_vec[4]  = 12'sd128;  expected_band[4]  = 2'd0;
        expected_vec[5]  = 12'sd128;  expected_band[5]  = 2'd0;
        expected_vec[6]  = 12'sd0;    expected_band[6]  = 2'd1;
        expected_vec[7]  = 12'sd0;    expected_band[7]  = 2'd1;
        expected_vec[8]  = 12'sd0;    expected_band[8]  = 2'd1;
        expected_vec[9]  = 12'sd0;    expected_band[9]  = 2'd2;
        expected_vec[10] = 12'sd0;    expected_band[10] = 2'd2;
        expected_vec[11] = 12'sd0;    expected_band[11] = 2'd2;
        expected_vec[12] = 12'sd0;    expected_band[12] = 2'd2;
        expected_vec[13] = -12'sd510; expected_band[13] = 2'd3;
        expected_vec[14] = -12'sd510; expected_band[14] = 2'd3;
        run_case("checker5x3", 5, 3, input_vec, expected_vec, expected_band);

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt_2d_frame checked=%0d mismatches=0", total_checked);
            $finish;
        end else begin
            $display("[FAIL] tb_dwt_2d_frame checked=%0d mismatches=%0d", total_checked, total_mismatches);
            $fatal(1);
        end
    end
endmodule
