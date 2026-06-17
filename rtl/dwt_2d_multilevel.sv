module dwt_2d_multilevel #(
    parameter int IN_W  = 12,
    parameter int OUT_W = 12,
    parameter int MAX_W = 17,
    parameter int MAX_H = 15
) (
    input  logic clk,
    input  logic rst_n,

    input  logic start,
    input  logic [$clog2(MAX_W+1)-1:0] cfg_width,
    input  logic [$clog2(MAX_H+1)-1:0] cfg_height,

    input  logic in_valid,
    output logic in_ready,
    input  logic signed [IN_W-1:0] in_data,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [OUT_W-1:0] out_data,
    output logic [2:0] out_band,

    output logic done,
    output logic busy,
    output logic error
);
    localparam int X_W = $clog2(MAX_W+1);
    localparam int Y_W = $clog2(MAX_H+1);
    localparam int MAX_PIX = MAX_W * MAX_H;
    localparam int COUNT_W = $clog2(MAX_PIX+1);

    typedef enum logic [2:0] {
        ST_IDLE,
        ST_L1_RUN,
        ST_L2_LOAD,
        ST_L2_DRAIN,
        ST_OUTPUT,
        ST_DONE
    } state_e;

    state_e state_q;

    logic [X_W-1:0] width_q;
    logic [Y_W-1:0] height_q;
    logic [X_W-1:0] low_w_q;
    logic [X_W-1:0] high_w_q;
    logic [Y_W-1:0] low_h_q;
    logic [Y_W-1:0] high_h_q;
    logic [X_W-1:0] l2_low_w_q;
    logic [X_W-1:0] l2_high_w_q;
    logic [Y_W-1:0] l2_low_h_q;
    logic [Y_W-1:0] l2_high_h_q;

    logic l1_start_q;
    logic l1_in_ready;
    logic l1_out_valid;
    logic l1_out_ready;
    logic signed [OUT_W-1:0] l1_out_data;
    logic [1:0] l1_out_band;
    logic l1_done;
    logic l1_busy;
    logic l1_error;

    logic l2_start_q;
    logic l2_in_valid;
    logic l2_in_ready;
    logic signed [OUT_W-1:0] l2_in_data;
    logic l2_out_valid;
    logic l2_out_ready;
    logic signed [OUT_W-1:0] l2_out_data;
    logic [1:0] l2_out_band;
    logic l2_done;
    logic l2_busy;
    logic l2_error;

    logic signed [OUT_W-1:0] ll1_mem [0:MAX_PIX-1];
    logic signed [OUT_W-1:0] output_data_mem [0:MAX_PIX-1];
    logic [2:0] output_band_mem [0:MAX_PIX-1];

    logic [COUNT_W-1:0] l1_ll_count_q;
    logic [COUNT_W-1:0] l1_lh_count_q;
    logic [COUNT_W-1:0] l1_hl_count_q;
    logic [COUNT_W-1:0] l1_hh_count_q;
    logic [COUNT_W-1:0] l2_ll_count_q;
    logic [COUNT_W-1:0] l2_lh_count_q;
    logic [COUNT_W-1:0] l2_hl_count_q;
    logic [COUNT_W-1:0] l2_hh_count_q;
    logic [COUNT_W-1:0] l2_in_idx_q;
    logic [COUNT_W-1:0] out_idx_q;

    logic [COUNT_W-1:0] total_count;
    logic [COUNT_W-1:0] l1_ll_total;
    logic [COUNT_W-1:0] l1_lh_total;
    logic [COUNT_W-1:0] l1_hl_total;
    logic [COUNT_W-1:0] l1_hh_total;
    logic [COUNT_W-1:0] l2_ll_total;
    logic [COUNT_W-1:0] l2_lh_total;
    logic [COUNT_W-1:0] l2_hl_total;
    logic [COUNT_W-1:0] l2_hh_total;
    logic [COUNT_W-1:0] base_l2_lh;
    logic [COUNT_W-1:0] base_l2_hl;
    logic [COUNT_W-1:0] base_l2_hh;
    logic [COUNT_W-1:0] base_lh1;
    logic [COUNT_W-1:0] base_hl1;
    logic [COUNT_W-1:0] base_hh1;

    function automatic logic [X_W-1:0] ceil_half_x(input logic [X_W-1:0] value);
        ceil_half_x = (value >> 1) + value[0];
    endfunction

    function automatic logic [X_W-1:0] floor_half_x(input logic [X_W-1:0] value);
        floor_half_x = value >> 1;
    endfunction

    function automatic logic [Y_W-1:0] ceil_half_y(input logic [Y_W-1:0] value);
        ceil_half_y = (value >> 1) + value[0];
    endfunction

    function automatic logic [Y_W-1:0] floor_half_y(input logic [Y_W-1:0] value);
        floor_half_y = value >> 1;
    endfunction

    assign total_count = width_q * height_q;
    assign l1_ll_total = low_w_q * low_h_q;
    assign l1_lh_total = low_w_q * high_h_q;
    assign l1_hl_total = high_w_q * low_h_q;
    assign l1_hh_total = high_w_q * high_h_q;
    assign l2_ll_total = l2_low_w_q * l2_low_h_q;
    assign l2_lh_total = l2_low_w_q * l2_high_h_q;
    assign l2_hl_total = l2_high_w_q * l2_low_h_q;
    assign l2_hh_total = l2_high_w_q * l2_high_h_q;
    assign base_l2_lh = l2_ll_total;
    assign base_l2_hl = l2_ll_total + l2_lh_total;
    assign base_l2_hh = l2_ll_total + l2_lh_total + l2_hl_total;
    assign base_lh1 = l1_ll_total;
    assign base_hl1 = l1_ll_total + l1_lh_total;
    assign base_hh1 = l1_ll_total + l1_lh_total + l1_hl_total;

    assign in_ready = (state_q == ST_L1_RUN) && l1_in_ready;
    assign busy = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done = (state_q == ST_DONE);

    assign l1_out_ready = (state_q == ST_L1_RUN);
    assign l2_out_ready = (state_q == ST_L2_LOAD) || (state_q == ST_L2_DRAIN);
    assign l2_in_valid = (state_q == ST_L2_LOAD) && (l2_in_idx_q < l1_ll_total);
    assign l2_in_data = ll1_mem[l2_in_idx_q];

    always_comb begin
        out_valid = (state_q == ST_OUTPUT);
        out_data = '0;
        out_band = '0;
        if (state_q == ST_OUTPUT) begin
            out_data = output_data_mem[out_idx_q];
            out_band = output_band_mem[out_idx_q];
        end
    end

    dwt_2d_frame #(
        .IN_W(IN_W),
        .OUT_W(OUT_W),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H)
    ) u_level1 (
        .clk(clk),
        .rst_n(rst_n),
        .start(l1_start_q),
        .cfg_width(width_q),
        .cfg_height(height_q),
        .in_valid((state_q == ST_L1_RUN) && in_valid),
        .in_ready(l1_in_ready),
        .in_data(in_data),
        .out_valid(l1_out_valid),
        .out_ready(l1_out_ready),
        .out_data(l1_out_data),
        .out_band(l1_out_band),
        .done(l1_done),
        .busy(l1_busy),
        .error(l1_error)
    );

    dwt_2d_frame #(
        .IN_W(OUT_W),
        .OUT_W(OUT_W),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H)
    ) u_level2 (
        .clk(clk),
        .rst_n(rst_n),
        .start(l2_start_q),
        .cfg_width(low_w_q),
        .cfg_height(low_h_q),
        .in_valid(l2_in_valid),
        .in_ready(l2_in_ready),
        .in_data(l2_in_data),
        .out_valid(l2_out_valid),
        .out_ready(l2_out_ready),
        .out_data(l2_out_data),
        .out_band(l2_out_band),
        .done(l2_done),
        .busy(l2_busy),
        .error(l2_error)
    );

    task automatic clear_counters();
        begin
            l1_ll_count_q <= '0;
            l1_lh_count_q <= '0;
            l1_hl_count_q <= '0;
            l1_hh_count_q <= '0;
            l2_ll_count_q <= '0;
            l2_lh_count_q <= '0;
            l2_hl_count_q <= '0;
            l2_hh_count_q <= '0;
            l2_in_idx_q <= '0;
            out_idx_q <= '0;
        end
    endtask

    task automatic latch_config();
        logic [X_W-1:0] next_low_w;
        logic [Y_W-1:0] next_low_h;
        begin
            next_low_w = ceil_half_x(cfg_width);
            next_low_h = ceil_half_y(cfg_height);
            width_q <= cfg_width;
            height_q <= cfg_height;
            low_w_q <= next_low_w;
            high_w_q <= floor_half_x(cfg_width);
            low_h_q <= next_low_h;
            high_h_q <= floor_half_y(cfg_height);
            l2_low_w_q <= ceil_half_x(next_low_w);
            l2_high_w_q <= floor_half_x(next_low_w);
            l2_low_h_q <= ceil_half_y(next_low_h);
            l2_high_h_q <= floor_half_y(next_low_h);
        end
    endtask

    task automatic capture_l1_output();
        logic [COUNT_W-1:0] wr_idx;
        begin
            unique case (l1_out_band)
                2'd0: begin
                    ll1_mem[l1_ll_count_q] <= l1_out_data;
                    l1_ll_count_q <= l1_ll_count_q + 1'b1;
                end
                2'd1: begin
                    wr_idx = base_lh1 + l1_lh_count_q;
                    output_data_mem[wr_idx] <= l1_out_data;
                    output_band_mem[wr_idx] <= 3'd4;
                    l1_lh_count_q <= l1_lh_count_q + 1'b1;
                end
                2'd2: begin
                    wr_idx = base_hl1 + l1_hl_count_q;
                    output_data_mem[wr_idx] <= l1_out_data;
                    output_band_mem[wr_idx] <= 3'd5;
                    l1_hl_count_q <= l1_hl_count_q + 1'b1;
                end
                default: begin
                    wr_idx = base_hh1 + l1_hh_count_q;
                    output_data_mem[wr_idx] <= l1_out_data;
                    output_band_mem[wr_idx] <= 3'd6;
                    l1_hh_count_q <= l1_hh_count_q + 1'b1;
                end
            endcase
        end
    endtask

    task automatic capture_l2_output();
        logic [COUNT_W-1:0] wr_idx;
        begin
            unique case (l2_out_band)
                2'd0: begin
                    wr_idx = l2_ll_count_q;
                    output_data_mem[wr_idx] <= l2_out_data;
                    output_band_mem[wr_idx] <= 3'd0;
                    l2_ll_count_q <= l2_ll_count_q + 1'b1;
                end
                2'd1: begin
                    wr_idx = base_l2_lh + l2_lh_count_q;
                    output_data_mem[wr_idx] <= l2_out_data;
                    output_band_mem[wr_idx] <= 3'd1;
                    l2_lh_count_q <= l2_lh_count_q + 1'b1;
                end
                2'd2: begin
                    wr_idx = base_l2_hl + l2_hl_count_q;
                    output_data_mem[wr_idx] <= l2_out_data;
                    output_band_mem[wr_idx] <= 3'd2;
                    l2_hl_count_q <= l2_hl_count_q + 1'b1;
                end
                default: begin
                    wr_idx = base_l2_hh + l2_hh_count_q;
                    output_data_mem[wr_idx] <= l2_out_data;
                    output_band_mem[wr_idx] <= 3'd3;
                    l2_hh_count_q <= l2_hh_count_q + 1'b1;
                end
            endcase
        end
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            width_q <= '0;
            height_q <= '0;
            low_w_q <= '0;
            high_w_q <= '0;
            low_h_q <= '0;
            high_h_q <= '0;
            l2_low_w_q <= '0;
            l2_high_w_q <= '0;
            l2_low_h_q <= '0;
            l2_high_h_q <= '0;
            l1_start_q <= 1'b0;
            l2_start_q <= 1'b0;
            error <= 1'b0;
            clear_counters();
        end else begin
            l1_start_q <= 1'b0;
            l2_start_q <= 1'b0;

            if (l1_out_valid && l1_out_ready) begin
                capture_l1_output();
            end
            if (l2_out_valid && l2_out_ready) begin
                capture_l2_output();
            end

            case (state_q)
                ST_IDLE: begin
                    error <= 1'b0;
                    if (start) begin
                        if ((cfg_width == '0) || (cfg_height == '0) ||
                            (cfg_width > MAX_W[X_W-1:0]) || (cfg_height > MAX_H[Y_W-1:0])) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            latch_config();
                            clear_counters();
                            l1_start_q <= 1'b1;
                            state_q <= ST_L1_RUN;
                        end
                    end
                end

                ST_L1_RUN: begin
                    if (l1_done) begin
                        if (l1_error || (l1_ll_count_q != l1_ll_total)) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            l2_start_q <= 1'b1;
                            l2_in_idx_q <= '0;
                            state_q <= ST_L2_LOAD;
                        end
                    end
                end

                ST_L2_LOAD: begin
                    if (l2_in_valid && l2_in_ready) begin
                        if (l2_in_idx_q == (l1_ll_total - 1'b1)) begin
                            l2_in_idx_q <= l2_in_idx_q + 1'b1;
                            state_q <= ST_L2_DRAIN;
                        end else begin
                            l2_in_idx_q <= l2_in_idx_q + 1'b1;
                        end
                    end
                end

                ST_L2_DRAIN: begin
                    if (l2_done) begin
                        if (l2_error) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            out_idx_q <= '0;
                            state_q <= ST_OUTPUT;
                        end
                    end
                end

                ST_OUTPUT: begin
                    if (out_ready) begin
                        if (out_idx_q == (total_count - 1'b1)) begin
                            state_q <= ST_DONE;
                        end else begin
                            out_idx_q <= out_idx_q + 1'b1;
                        end
                    end
                end

                ST_DONE: begin
                    if (start) begin
                        error <= 1'b0;
                        if ((cfg_width == '0) || (cfg_height == '0) ||
                            (cfg_width > MAX_W[X_W-1:0]) || (cfg_height > MAX_H[Y_W-1:0])) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            latch_config();
                            clear_counters();
                            l1_start_q <= 1'b1;
                            state_q <= ST_L1_RUN;
                        end
                    end
                end

                default: begin
                    error <= 1'b1;
                    state_q <= ST_IDLE;
                end
            endcase
        end
    end
endmodule
