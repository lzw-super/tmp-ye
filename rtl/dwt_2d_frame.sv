module dwt_2d_frame #(
    parameter int IN_W  = 12,
    parameter int OUT_W = 12,
    parameter int MAX_W = 8,
    parameter int MAX_H = 8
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
    output logic [1:0] out_band,

    output logic done,
    output logic busy,
    output logic error
);
    localparam int X_W = $clog2(MAX_W+1);
    localparam int Y_W = $clog2(MAX_H+1);
    localparam int CALC_W = OUT_W + 3;
    localparam logic signed [CALC_W-1:0] UPDATE_BIAS = $signed({{(CALC_W-3){1'b0}}, 3'd2});

    typedef enum logic [3:0] {
        ST_IDLE,
        ST_LOAD,
        ST_ROW_SPLIT,
        ST_ROW_PREDICT,
        ST_ROW_UPDATE,
        ST_COL_L_SPLIT,
        ST_COL_L_PREDICT,
        ST_COL_L_UPDATE,
        ST_COL_H_SPLIT,
        ST_COL_H_PREDICT,
        ST_COL_H_UPDATE,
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

    logic [X_W-1:0] x_q;
    logic [Y_W-1:0] y_q;
    logic [1:0] out_band_q;
    logic [X_W-1:0] out_x_q;
    logic [Y_W-1:0] out_y_q;

    logic signed [OUT_W-1:0] image_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] row_l_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] row_h_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] ll_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] lh_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] hl_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] hh_mem [0:MAX_H-1][0:MAX_W-1];

    function automatic logic signed [CALC_W-1:0] sx(input logic signed [OUT_W-1:0] value);
        sx = $signed({{(CALC_W-OUT_W){value[OUT_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] sx_in(input logic signed [IN_W-1:0] value);
        sx_in = $signed({{(OUT_W-IN_W){value[IN_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] resize_to_out(input logic signed [CALC_W-1:0] value);
        resize_to_out = $signed(value[OUT_W-1:0]);
    endfunction

    assign in_ready = (state_q == ST_LOAD);
    assign busy = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done = (state_q == ST_DONE);

    always_comb begin
        out_valid = 1'b0;
        out_data = '0;
        out_band = out_band_q;

        if (state_q == ST_OUTPUT) begin
            out_valid = 1'b1;
            unique case (out_band_q)
                2'd0: begin
                    out_data = ll_mem[out_y_q][out_x_q];
                    out_band = 2'd0;
                end
                2'd1: begin
                    out_data = lh_mem[out_y_q][out_x_q];
                    out_band = 2'd1;
                end
                2'd2: begin
                    out_data = hl_mem[out_y_q][out_x_q];
                    out_band = 2'd2;
                end
                default: begin
                    out_data = hh_mem[out_y_q][out_x_q];
                    out_band = 2'd3;
                end
            endcase
        end
    end

    task automatic reset_counters();
        begin
            x_q <= '0;
            y_q <= '0;
            out_x_q <= '0;
            out_y_q <= '0;
            out_band_q <= 2'd0;
        end
    endtask

    task automatic latch_config_and_load();
        begin
            width_q <= cfg_width;
            height_q <= cfg_height;
            low_w_q <= (cfg_width >> 1) + cfg_width[0];
            high_w_q <= cfg_width >> 1;
            low_h_q <= (cfg_height >> 1) + cfg_height[0];
            high_h_q <= cfg_height >> 1;
            reset_counters();
            state_q <= ST_LOAD;
        end
    endtask

    task automatic advance_xy(input logic [X_W-1:0] max_x, input logic [Y_W-1:0] max_y, input state_e next_state);
        begin
            if (x_q == (max_x - 1'b1)) begin
                x_q <= '0;
                if (y_q == (max_y - 1'b1)) begin
                    y_q <= '0;
                    state_q <= next_state;
                end else begin
                    y_q <= y_q + 1'b1;
                end
            end else begin
                x_q <= x_q + 1'b1;
            end
        end
    endtask

    task automatic advance_yx(input logic [Y_W-1:0] max_y, input logic [X_W-1:0] max_x, input state_e next_state);
        begin
            if (y_q == (max_y - 1'b1)) begin
                y_q <= '0;
                if (x_q == (max_x - 1'b1)) begin
                    x_q <= '0;
                    state_q <= next_state;
                end else begin
                    x_q <= x_q + 1'b1;
                end
            end else begin
                y_q <= y_q + 1'b1;
            end
        end
    endtask

    task automatic advance_output_band();
        begin
            out_x_q <= '0;
            out_y_q <= '0;
            out_band_q <= out_band_q + 2'd1;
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
            x_q <= '0;
            y_q <= '0;
            out_x_q <= '0;
            out_y_q <= '0;
            out_band_q <= '0;
            error <= 1'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    error <= 1'b0;
                    if (start) begin
                        if ((cfg_width == '0) || (cfg_height == '0) ||
                            (cfg_width > MAX_W[X_W-1:0]) || (cfg_height > MAX_H[Y_W-1:0])) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            latch_config_and_load();
                        end
                    end
                end

                ST_LOAD: begin
                    if (in_valid && in_ready) begin
                        image_mem[y_q][x_q] <= sx_in(in_data);
                        advance_xy(width_q, height_q, ST_ROW_SPLIT);
                    end
                end

                ST_ROW_SPLIT: begin
                    row_l_mem[y_q][x_q] <= image_mem[y_q][x_q << 1];
                    if (x_q < high_w_q) begin
                        row_h_mem[y_q][x_q] <= image_mem[y_q][(x_q << 1) + 1'b1];
                    end

                    if ((x_q == (low_w_q - 1'b1)) && (y_q == (height_q - 1'b1))) begin
                        x_q <= '0;
                        y_q <= '0;
                        if (high_w_q == '0) begin
                            state_q <= ST_COL_L_SPLIT;
                        end else begin
                            state_q <= ST_ROW_PREDICT;
                        end
                    end else begin
                        advance_xy(low_w_q, height_q, ST_ROW_PREDICT);
                    end
                end

                ST_ROW_PREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(row_l_mem[y_q][x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_mem[y_q][x_q + 1'b1]) : sx(row_l_mem[y_q][low_w_q - 1'b1]);
                    d0 = sx(row_h_mem[y_q][x_q]);
                    row_h_mem[y_q][x_q] <= resize_to_out(d0 - ((s0 + s1) >>> 1));
                    advance_xy(high_w_q, height_q, ST_ROW_UPDATE);
                end

                ST_ROW_UPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(row_l_mem[y_q][x_q]);
                    d_left = (x_q == '0) ? sx(row_h_mem[y_q][0]) : sx(row_h_mem[y_q][x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_mem[y_q][x_q]) : sx(row_h_mem[y_q][high_w_q - 1'b1]);
                    row_l_mem[y_q][x_q] <= resize_to_out(s0 + ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    advance_xy(low_w_q, height_q, ST_COL_L_SPLIT);
                end

                ST_COL_L_SPLIT: begin
                    ll_mem[y_q][x_q] <= row_l_mem[y_q << 1][x_q];
                    if (y_q < high_h_q) begin
                        lh_mem[y_q][x_q] <= row_l_mem[(y_q << 1) + 1'b1][x_q];
                    end

                    if ((y_q == (low_h_q - 1'b1)) && (x_q == (low_w_q - 1'b1))) begin
                        x_q <= '0;
                        y_q <= '0;
                        if (high_h_q == '0) begin
                            state_q <= (high_w_q == '0) ? ST_OUTPUT : ST_COL_H_SPLIT;
                        end else begin
                            state_q <= ST_COL_L_PREDICT;
                        end
                    end else begin
                        advance_yx(low_h_q, low_w_q, ST_COL_L_PREDICT);
                    end
                end

                ST_COL_L_PREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(ll_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(ll_mem[y_q + 1'b1][x_q]) : sx(ll_mem[low_h_q - 1'b1][x_q]);
                    d0 = sx(lh_mem[y_q][x_q]);
                    lh_mem[y_q][x_q] <= resize_to_out(d0 - ((s0 + s1) >>> 1));
                    advance_yx(high_h_q, low_w_q, ST_COL_L_UPDATE);
                end

                ST_COL_L_UPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(ll_mem[y_q][x_q]);
                    d_left = (y_q == '0) ? sx(lh_mem[0][x_q]) : sx(lh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(lh_mem[y_q][x_q]) : sx(lh_mem[high_h_q - 1'b1][x_q]);
                    ll_mem[y_q][x_q] <= resize_to_out(s0 + ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    if ((y_q == (low_h_q - 1'b1)) && (x_q == (low_w_q - 1'b1))) begin
                        x_q <= '0;
                        y_q <= '0;
                        state_q <= (high_w_q == '0) ? ST_OUTPUT : ST_COL_H_SPLIT;
                    end else begin
                        advance_yx(low_h_q, low_w_q, ST_COL_H_SPLIT);
                    end
                end

                ST_COL_H_SPLIT: begin
                    hl_mem[y_q][x_q] <= row_h_mem[y_q << 1][x_q];
                    if (y_q < high_h_q) begin
                        hh_mem[y_q][x_q] <= row_h_mem[(y_q << 1) + 1'b1][x_q];
                    end

                    if ((y_q == (low_h_q - 1'b1)) && (x_q == (high_w_q - 1'b1))) begin
                        x_q <= '0;
                        y_q <= '0;
                        if (high_h_q == '0) begin
                            state_q <= ST_OUTPUT;
                        end else begin
                            state_q <= ST_COL_H_PREDICT;
                        end
                    end else begin
                        advance_yx(low_h_q, high_w_q, ST_COL_H_PREDICT);
                    end
                end

                ST_COL_H_PREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(hl_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(hl_mem[y_q + 1'b1][x_q]) : sx(hl_mem[low_h_q - 1'b1][x_q]);
                    d0 = sx(hh_mem[y_q][x_q]);
                    hh_mem[y_q][x_q] <= resize_to_out(d0 - ((s0 + s1) >>> 1));
                    advance_yx(high_h_q, high_w_q, ST_COL_H_UPDATE);
                end

                ST_COL_H_UPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(hl_mem[y_q][x_q]);
                    d_left = (y_q == '0) ? sx(hh_mem[0][x_q]) : sx(hh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(hh_mem[y_q][x_q]) : sx(hh_mem[high_h_q - 1'b1][x_q]);
                    hl_mem[y_q][x_q] <= resize_to_out(s0 + ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    advance_yx(low_h_q, high_w_q, ST_OUTPUT);
                end

                ST_OUTPUT: begin
                    if (out_valid && out_ready) begin
                        unique case (out_band_q)
                            2'd0: begin
                                if ((out_x_q == (low_w_q - 1'b1)) && (out_y_q == (low_h_q - 1'b1))) begin
                                    out_x_q <= '0;
                                    out_y_q <= '0;
                                    out_band_q <= 2'd1;
                                end else if (out_x_q == (low_w_q - 1'b1)) begin
                                    out_x_q <= '0;
                                    out_y_q <= out_y_q + 1'b1;
                                end else begin
                                    out_x_q <= out_x_q + 1'b1;
                                end
                            end
                            2'd1: begin
                                if ((out_x_q == (low_w_q - 1'b1)) && (out_y_q == (high_h_q - 1'b1))) begin
                                    out_x_q <= '0;
                                    out_y_q <= '0;
                                    out_band_q <= 2'd2;
                                end else if (out_x_q == (low_w_q - 1'b1)) begin
                                    out_x_q <= '0;
                                    out_y_q <= out_y_q + 1'b1;
                                end else begin
                                    out_x_q <= out_x_q + 1'b1;
                                end
                            end
                            2'd2: begin
                                if ((out_x_q == (high_w_q - 1'b1)) && (out_y_q == (low_h_q - 1'b1))) begin
                                    out_x_q <= '0;
                                    out_y_q <= '0;
                                    out_band_q <= 2'd3;
                                end else if (out_x_q == (high_w_q - 1'b1)) begin
                                    out_x_q <= '0;
                                    out_y_q <= out_y_q + 1'b1;
                                end else begin
                                    out_x_q <= out_x_q + 1'b1;
                                end
                            end
                            default: begin
                                if ((out_x_q == (high_w_q - 1'b1)) && (out_y_q == (high_h_q - 1'b1))) begin
                                    out_x_q <= '0;
                                    out_y_q <= '0;
                                    out_band_q <= 2'd0;
                                    state_q <= ST_DONE;
                                end else if (out_x_q == (high_w_q - 1'b1)) begin
                                    out_x_q <= '0;
                                    out_y_q <= out_y_q + 1'b1;
                                end else begin
                                    out_x_q <= out_x_q + 1'b1;
                                end
                            end
                        endcase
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
                            latch_config_and_load();
                        end
                    end
                end

                default: begin
                    state_q <= ST_IDLE;
                    error <= 1'b1;
                end
            endcase
        end
    end
endmodule
