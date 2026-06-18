`timescale 1ns/1ps

import dwt_file_io_utils::*;

`ifndef DWT_2D_97_DUT
`define DWT_2D_97_DUT dwt_2d_97_frame
`endif

module tb_dwt_2d_97_vectors;
    localparam int DATA_W = 16;
    localparam int MAX_W  = 17;
    localparam int MAX_H  = 15;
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

    int total_cases;
    int total_checked;
    int total_mismatches;
    int mismatch_prints;

    `DWT_2D_97_DUT #(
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

    function automatic logic signed [DATA_W-1:0] hex_to_signed(input int raw);
        logic [DATA_W-1:0] bits;
        begin
            bits = raw[DATA_W-1:0];
            hex_to_signed = $signed(bits);
        end
    endfunction

    function automatic int band_expected_offset(input dwt_meta_t meta, input int band);
        begin
            case (band)
                2'd0: band_expected_offset = 0;
                2'd1: band_expected_offset = meta.ll_width * meta.ll_height;
                2'd2: band_expected_offset = (meta.ll_width * meta.ll_height) +
                                               (meta.lh_width * meta.lh_height);
                default: band_expected_offset = (meta.ll_width * meta.ll_height) +
                                                (meta.lh_width * meta.lh_height) +
                                                (meta.hl_width * meta.hl_height);
            endcase
        end
    endfunction

    function automatic int band_expected_size(input dwt_meta_t meta, input int band);
        begin
            case (band)
                2'd0: band_expected_size = meta.ll_width * meta.ll_height;
                2'd1: band_expected_size = meta.lh_width * meta.lh_height;
                2'd2: band_expected_size = meta.hl_width * meta.hl_height;
                default: band_expected_size = meta.hh_width * meta.hh_height;
            endcase
        end
    endfunction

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

    task automatic clear_vectors(
        inout logic signed [DATA_W-1:0] input_vec [MAX_PIX],
        inout logic signed [DATA_W-1:0] expected_vec [MAX_PIX],
        inout logic [1:0] expected_band [MAX_PIX]
    );
        begin
            for (int i = 0; i < MAX_PIX; i++) begin
                input_vec[i] = '0;
                expected_vec[i] = '0;
                expected_band[i] = '0;
            end
        end
    endtask

    task automatic read_hex_data(
        input string path,
        input int count,
        input int offset,
        input logic [1:0] band,
        input bit set_band,
        inout logic signed [DATA_W-1:0] vec [MAX_PIX],
        inout logic [1:0] band_vec [MAX_PIX],
        output bit ok
    );
        int fd;
        int raw;
        int status;
        begin
            ok = 1'b0;
            fd = $fopen(path, "r");
            if (fd == 0) begin
                $display("[FAIL] unable to open hex file: %s", path);
            end else if ((offset + count) > MAX_PIX) begin
                $display("[FAIL] hex file %s count exceeds MAX_PIX: offset=%0d count=%0d", path, offset, count);
                $fclose(fd);
            end else begin
                ok = 1'b1;
                for (int i = 0; i < count; i++) begin
                    status = $fscanf(fd, "%h\n", raw);
                    if (status != 1) begin
                        $display("[FAIL] short hex file %s at item %0d/%0d", path, i, count);
                        ok = 1'b0;
                    end else begin
                        vec[offset + i] = hex_to_signed(raw);
                        if (set_band) begin
                            band_vec[offset + i] = band;
                        end
                    end
                end
                $fclose(fd);
            end
        end
    endtask

    task automatic load_case_vectors(
        input string case_base,
        output dwt_meta_t meta,
        inout logic signed [DATA_W-1:0] input_vec [MAX_PIX],
        inout logic signed [DATA_W-1:0] expected_vec [MAX_PIX],
        inout logic [1:0] expected_band [MAX_PIX],
        output bit ok
    );
        bit meta_ok;
        bit read_ok;
        int offset;
        begin
            ok = 1'b0;
            read_dwt_meta(case_base, meta, meta_ok);
            if (!meta_ok) begin
                return;
            end
            if ((meta.width > MAX_W) || (meta.height > MAX_H)) begin
                $display("[FAIL] case %s size %0dx%0d exceeds testbench MAX %0dx%0d",
                         case_base, meta.width, meta.height, MAX_W, MAX_H);
                return;
            end
            if (meta.work_w != DATA_W) begin
                $display("[FAIL] case %s WORK_W=%0d does not match DATA_W=%0d", case_base, meta.work_w, DATA_W);
                return;
            end

            clear_vectors(input_vec, expected_vec, expected_band);
            read_hex_data({case_base, "_input.hex"}, meta.width * meta.height, 0, 2'd0, 1'b0,
                          input_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end

            offset = 0;
            read_hex_data({case_base, "_ll_exp.hex"}, meta.ll_width * meta.ll_height, offset, 2'd0, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.ll_width * meta.ll_height;

            read_hex_data({case_base, "_lh_exp.hex"}, meta.lh_width * meta.lh_height, offset, 2'd1, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.lh_width * meta.lh_height;

            read_hex_data({case_base, "_hl_exp.hex"}, meta.hl_width * meta.hl_height, offset, 2'd2, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.hl_width * meta.hl_height;

            read_hex_data({case_base, "_hh_exp.hex"}, meta.hh_width * meta.hh_height, offset, 2'd3, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.hh_width * meta.hh_height;

            if (offset != (meta.width * meta.height)) begin
                $display("[FAIL] case %s expected packed count %0d != image samples %0d",
                         case_base, offset, meta.width * meta.height);
            end else begin
                ok = 1'b1;
            end
        end
    endtask

    task automatic drive_and_check_case(
        input string case_base,
        input dwt_meta_t meta,
        input logic signed [DATA_W-1:0] input_vec [MAX_PIX],
        input logic signed [DATA_W-1:0] expected_vec [MAX_PIX],
        input logic [1:0] expected_band [MAX_PIX]
    );
        int in_idx;
        int out_idx;
        int total_count;
        int timeout;
        int band_counts [4];
        int expected_idx;
        int expected_size;
        begin
            $display("[CASE] %s width=%0d height=%0d", case_base, meta.width, meta.height);
            apply_reset();
            total_cases++;
            in_idx = 0;
            out_idx = 0;
            total_count = meta.width * meta.height;
            timeout = 0;
            for (int band = 0; band < 4; band++) begin
                band_counts[band] = 0;
            end

            @(posedge clk);
            cfg_width <= meta.width[$bits(cfg_width)-1:0];
            cfg_height <= meta.height[$bits(cfg_height)-1:0];
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            in_valid <= 1'b1;
            in_data <= input_vec[0];
            while (out_idx < total_count) begin
                @(posedge clk);
                timeout++;
                if (timeout > 400000) begin
                    $display("[FAIL] %s timeout waiting for streaming progress in=%0d out=%0d expected=%0d",
                             case_base, in_idx, out_idx, total_count);
                    total_mismatches++;
                    disable drive_and_check_case;
                end

                if (out_valid) begin
                    total_checked++;
                    expected_size = band_expected_size(meta, out_band);
                    expected_idx = band_expected_offset(meta, out_band) + band_counts[out_band];
                    if (band_counts[out_band] >= expected_size) begin
                        if (mismatch_prints < 32) begin
                            $display("[FAIL] %s sample=%0d actual=(band=%0d,data=%0d) exceeds expected band count %0d",
                                     case_base, out_idx, out_band, out_data, expected_size);
                            mismatch_prints++;
                        end
                        total_mismatches++;
                    end else if (out_data !== expected_vec[expected_idx] ||
                                 out_band !== expected_band[expected_idx]) begin
                        if (mismatch_prints < 32) begin
                            $display("[FAIL] %s sample=%0d band_sample=%0d actual=(band=%0d,data=%0d) expected=(band=%0d,data=%0d)",
                                     case_base, out_idx, band_counts[out_band],
                                     out_band, out_data, expected_band[expected_idx], expected_vec[expected_idx]);
                            mismatch_prints++;
                        end
                        total_mismatches++;
                    end
                    if (band_counts[out_band] < expected_size) begin
                        band_counts[out_band]++;
                    end
                    out_idx++;
                end

                if (in_ready) begin
                    in_idx++;
                    if (in_idx < total_count) begin
                        in_data <= input_vec[in_idx];
                    end else begin
                        in_valid <= 1'b0;
                        in_data <= '0;
                    end
                end
            end
            @(posedge clk);
            in_valid <= 1'b0;
            in_data <= '0;

            if (in_idx != total_count) begin
                $display("[FAIL] %s accepted input count=%0d expected=%0d", case_base, in_idx, total_count);
                total_mismatches++;
            end

            for (int band = 0; band < 4; band++) begin
                expected_size = band_expected_size(meta, band);
                if (band_counts[band] != expected_size) begin
                    $display("[FAIL] %s band=%0d count=%0d expected=%0d",
                             case_base, band, band_counts[band], expected_size);
                    total_mismatches++;
                end
            end

            timeout = 0;
            while (!done) begin
                @(posedge clk);
                timeout++;
                if (timeout > 30000) begin
                    $display("[FAIL] %s timeout waiting for done", case_base);
                    total_mismatches++;
                    disable drive_and_check_case;
                end
            end

            if (error) begin
                $display("[FAIL] %s unexpected error", case_base);
                total_mismatches++;
            end

            repeat (2) @(posedge clk);
        end
    endtask

    task automatic run_case_base(input string case_base);
        dwt_meta_t meta;
        bit ok;
        logic signed [DATA_W-1:0] input_vec [MAX_PIX];
        logic signed [DATA_W-1:0] expected_vec [MAX_PIX];
        logic [1:0] expected_band [MAX_PIX];
        begin
            load_case_vectors(case_base, meta, input_vec, expected_vec, expected_band, ok);
            if (ok) begin
                drive_and_check_case(case_base, meta, input_vec, expected_vec, expected_band);
            end else begin
                total_mismatches++;
            end
        end
    endtask

    task automatic run_case_list(input string list_path);
        int fd;
        int status;
        string case_base;
        begin
            fd = $fopen(list_path, "r");
            if (fd == 0) begin
                $display("[FAIL] unable to open case list: %s", list_path);
                total_mismatches++;
            end else begin
                while (!$feof(fd)) begin
                    status = $fscanf(fd, "%s\n", case_base);
                    if (status == 1) begin
                        run_case_base(case_base);
                    end
                end
                $fclose(fd);
            end
        end
    endtask

    initial begin
        string case_base;
        string case_list;

        total_cases = 0;
        total_checked = 0;
        total_mismatches = 0;
        mismatch_prints = 0;

        if ($value$plusargs("CASE_LIST=%s", case_list)) begin
            run_case_list(case_list);
        end else begin
            if (!$value$plusargs("CASE=%s", case_base)) begin
                case_base = "../sw/vectors/case_002_dwt97_random_8x8";
            end
            run_case_base(case_base);
        end

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt_2d_97_vectors cases=%0d checked=%0d mismatches=0",
                     total_cases, total_checked);
            $finish;
        end else begin
            $display("[FAIL] tb_dwt_2d_97_vectors cases=%0d checked=%0d mismatches=%0d",
                     total_cases, total_checked, total_mismatches);
            $fatal(1);
        end
    end
endmodule
