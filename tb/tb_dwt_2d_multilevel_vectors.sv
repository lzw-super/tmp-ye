`timescale 1ns/1ps

module tb_dwt_2d_multilevel_vectors;
    localparam int DATA_W = 12;
    localparam int MAX_W  = 17;
    localparam int MAX_H  = 15;
    localparam int MAX_PIX = MAX_W * MAX_H;

    typedef struct {
        int width;
        int height;
        int in_w;
        int work_w;
        int levels;
        int ll2_width;
        int ll2_height;
        int lh2_width;
        int lh2_height;
        int hl2_width;
        int hl2_height;
        int hh2_width;
        int hh2_height;
        int lh1_width;
        int lh1_height;
        int hl1_width;
        int hl1_height;
        int hh1_width;
        int hh1_height;
    } multilevel_meta_t;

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
    logic [2:0] out_band;
    logic done;
    logic busy;
    logic error;

    int total_cases;
    int total_checked;
    int total_mismatches;
    int mismatch_prints;

    dwt_2d_multilevel #(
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

    task automatic init_meta(output multilevel_meta_t meta);
        begin
            meta.width = -1;
            meta.height = -1;
            meta.in_w = -1;
            meta.work_w = -1;
            meta.levels = -1;
            meta.ll2_width = -1;
            meta.ll2_height = -1;
            meta.lh2_width = -1;
            meta.lh2_height = -1;
            meta.hl2_width = -1;
            meta.hl2_height = -1;
            meta.hh2_width = -1;
            meta.hh2_height = -1;
            meta.lh1_width = -1;
            meta.lh1_height = -1;
            meta.hl1_width = -1;
            meta.hl1_height = -1;
            meta.hh1_width = -1;
            meta.hh1_height = -1;
        end
    endtask

    task automatic read_multilevel_meta(
        input string case_base,
        output multilevel_meta_t meta,
        output bit ok
    );
        string path;
        string line;
        int fd;
        int value;
        begin
            init_meta(meta);
            ok = 1'b0;
            path = {case_base, "_meta.txt"};
            fd = $fopen(path, "r");
            if (fd == 0) begin
                $display("[FAIL] unable to open meta file: %s", path);
            end else begin
                while ($fgets(line, fd)) begin
                    if ($sscanf(line, "WIDTH=%d", value) == 1) begin
                        meta.width = value;
                    end else if ($sscanf(line, "HEIGHT=%d", value) == 1) begin
                        meta.height = value;
                    end else if ($sscanf(line, "IN_W=%d", value) == 1) begin
                        meta.in_w = value;
                    end else if ($sscanf(line, "WORK_W=%d", value) == 1) begin
                        meta.work_w = value;
                    end else if ($sscanf(line, "LEVELS=%d", value) == 1) begin
                        meta.levels = value;
                    end else if ($sscanf(line, "LL2_WIDTH=%d", value) == 1) begin
                        meta.ll2_width = value;
                    end else if ($sscanf(line, "LL2_HEIGHT=%d", value) == 1) begin
                        meta.ll2_height = value;
                    end else if ($sscanf(line, "LH2_WIDTH=%d", value) == 1) begin
                        meta.lh2_width = value;
                    end else if ($sscanf(line, "LH2_HEIGHT=%d", value) == 1) begin
                        meta.lh2_height = value;
                    end else if ($sscanf(line, "HL2_WIDTH=%d", value) == 1) begin
                        meta.hl2_width = value;
                    end else if ($sscanf(line, "HL2_HEIGHT=%d", value) == 1) begin
                        meta.hl2_height = value;
                    end else if ($sscanf(line, "HH2_WIDTH=%d", value) == 1) begin
                        meta.hh2_width = value;
                    end else if ($sscanf(line, "HH2_HEIGHT=%d", value) == 1) begin
                        meta.hh2_height = value;
                    end else if ($sscanf(line, "LH1_WIDTH=%d", value) == 1) begin
                        meta.lh1_width = value;
                    end else if ($sscanf(line, "LH1_HEIGHT=%d", value) == 1) begin
                        meta.lh1_height = value;
                    end else if ($sscanf(line, "HL1_WIDTH=%d", value) == 1) begin
                        meta.hl1_width = value;
                    end else if ($sscanf(line, "HL1_HEIGHT=%d", value) == 1) begin
                        meta.hl1_height = value;
                    end else if ($sscanf(line, "HH1_WIDTH=%d", value) == 1) begin
                        meta.hh1_width = value;
                    end else if ($sscanf(line, "HH1_HEIGHT=%d", value) == 1) begin
                        meta.hh1_height = value;
                    end
                end
                $fclose(fd);

                ok = (meta.width > 0) && (meta.height > 0) &&
                     (meta.in_w > 0) && (meta.work_w > 0) &&
                     (meta.levels == 2) &&
                     (meta.ll2_width >= 0) && (meta.ll2_height >= 0) &&
                     (meta.lh2_width >= 0) && (meta.lh2_height >= 0) &&
                     (meta.hl2_width >= 0) && (meta.hl2_height >= 0) &&
                     (meta.hh2_width >= 0) && (meta.hh2_height >= 0) &&
                     (meta.lh1_width >= 0) && (meta.lh1_height >= 0) &&
                     (meta.hl1_width >= 0) && (meta.hl1_height >= 0) &&
                     (meta.hh1_width >= 0) && (meta.hh1_height >= 0);
                if (!ok) begin
                    $display("[FAIL] incomplete multilevel meta file: %s", path);
                end
            end
        end
    endtask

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
        inout logic [2:0] expected_band [MAX_PIX]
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
        input logic [2:0] band,
        input bit set_band,
        inout logic signed [DATA_W-1:0] vec [MAX_PIX],
        inout logic [2:0] band_vec [MAX_PIX],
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
        output multilevel_meta_t meta,
        inout logic signed [DATA_W-1:0] input_vec [MAX_PIX],
        inout logic signed [DATA_W-1:0] expected_vec [MAX_PIX],
        inout logic [2:0] expected_band [MAX_PIX],
        output bit ok
    );
        bit meta_ok;
        bit read_ok;
        int offset;
        begin
            ok = 1'b0;
            read_multilevel_meta(case_base, meta, meta_ok);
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
            read_hex_data({case_base, "_input.hex"}, meta.width * meta.height, 0, 3'd0, 1'b0,
                          input_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end

            offset = 0;
            read_hex_data({case_base, "_ll2_exp.hex"}, meta.ll2_width * meta.ll2_height, offset, 3'd0, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.ll2_width * meta.ll2_height;

            read_hex_data({case_base, "_lh2_exp.hex"}, meta.lh2_width * meta.lh2_height, offset, 3'd1, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.lh2_width * meta.lh2_height;

            read_hex_data({case_base, "_hl2_exp.hex"}, meta.hl2_width * meta.hl2_height, offset, 3'd2, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.hl2_width * meta.hl2_height;

            read_hex_data({case_base, "_hh2_exp.hex"}, meta.hh2_width * meta.hh2_height, offset, 3'd3, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.hh2_width * meta.hh2_height;

            read_hex_data({case_base, "_lh1_exp.hex"}, meta.lh1_width * meta.lh1_height, offset, 3'd4, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.lh1_width * meta.lh1_height;

            read_hex_data({case_base, "_hl1_exp.hex"}, meta.hl1_width * meta.hl1_height, offset, 3'd5, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.hl1_width * meta.hl1_height;

            read_hex_data({case_base, "_hh1_exp.hex"}, meta.hh1_width * meta.hh1_height, offset, 3'd6, 1'b1,
                          expected_vec, expected_band, read_ok);
            if (!read_ok) begin
                return;
            end
            offset += meta.hh1_width * meta.hh1_height;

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
        input multilevel_meta_t meta,
        input logic signed [DATA_W-1:0] input_vec [MAX_PIX],
        input logic signed [DATA_W-1:0] expected_vec [MAX_PIX],
        input logic [2:0] expected_band [MAX_PIX]
    );
        int in_idx;
        int out_idx;
        int total_count;
        int timeout;
        begin
            $display("[CASE] %s width=%0d height=%0d levels=%0d", case_base, meta.width, meta.height, meta.levels);
            apply_reset();
            total_cases++;
            in_idx = 0;
            out_idx = 0;
            total_count = meta.width * meta.height;
            timeout = 0;

            @(posedge clk);
            cfg_width <= meta.width[$bits(cfg_width)-1:0];
            cfg_height <= meta.height[$bits(cfg_height)-1:0];
            start <= 1'b1;
            @(posedge clk);
            start <= 1'b0;

            in_valid <= 1'b1;
            in_data <= input_vec[0];
            while (in_idx < total_count) begin
                @(posedge clk);
                timeout++;
                if (timeout > 20000) begin
                    $display("[FAIL] %s timeout waiting for in_ready", case_base);
                    total_mismatches++;
                    disable drive_and_check_case;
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

            timeout = 0;
            while (out_idx < total_count) begin
                @(posedge clk);
                timeout++;
                if (timeout > 500000) begin
                    $display("[FAIL] %s timeout waiting for output", case_base);
                    total_mismatches++;
                    disable drive_and_check_case;
                end
                if (out_valid) begin
                    total_checked++;
                    if (out_data !== expected_vec[out_idx] || out_band !== expected_band[out_idx]) begin
                        if (mismatch_prints < 32) begin
                            $display("[FAIL] %s sample=%0d actual=(band=%0d,data=%0d) expected=(band=%0d,data=%0d)",
                                     case_base, out_idx, out_band, out_data, expected_band[out_idx], expected_vec[out_idx]);
                            mismatch_prints++;
                        end
                        total_mismatches++;
                    end
                    out_idx++;
                end
            end

            timeout = 0;
            while (!done) begin
                @(posedge clk);
                timeout++;
                if (timeout > 20000) begin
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
        multilevel_meta_t meta;
        bit ok;
        logic signed [DATA_W-1:0] input_vec [MAX_PIX];
        logic signed [DATA_W-1:0] expected_vec [MAX_PIX];
        logic [2:0] expected_band [MAX_PIX];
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
                case_base = "../sw/vectors/case_000_multilevel_zero_8x8";
            end
            run_case_base(case_base);
        end

        if (total_mismatches == 0) begin
            $display("[PASS] tb_dwt_2d_multilevel_vectors cases=%0d checked=%0d mismatches=0",
                     total_cases, total_checked);
            $finish;
        end else begin
            $display("[FAIL] tb_dwt_2d_multilevel_vectors cases=%0d checked=%0d mismatches=%0d",
                     total_cases, total_checked, total_mismatches);
            $fatal(1);
        end
    end
endmodule
