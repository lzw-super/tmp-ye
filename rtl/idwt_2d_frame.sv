module idwt_2d_frame #(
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
    input  logic [1:0] in_band,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [OUT_W-1:0] out_data,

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
        ST_COL_L_UNUPDATE,
        ST_COL_L_UNPREDICT,
        ST_COL_L_MERGE,
        ST_COL_H_UNUPDATE,
        ST_COL_H_UNPREDICT,
        ST_COL_H_MERGE,
        ST_ROW_UNUPDATE,
        ST_ROW_UNPREDICT,
        ST_ROW_MERGE,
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
    logic [1:0] load_band_q;
    logic [X_W-1:0] load_x_q;
    logic [Y_W-1:0] load_y_q;

    logic [X_W-1:0] load_band_w;
    logic [Y_W-1:0] load_band_h;

    logic signed [OUT_W-1:0] ll_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] lh_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] hl_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] hh_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] row_l_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] row_h_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] image_mem [0:MAX_H-1][0:MAX_W-1];

    function automatic logic signed [CALC_W-1:0] sx(input logic signed [OUT_W-1:0] value);
        sx = $signed({{(CALC_W-OUT_W){value[OUT_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] sx_in(input logic signed [IN_W-1:0] value);
        sx_in = $signed({{(OUT_W-IN_W){value[IN_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] resize_to_out(input logic signed [CALC_W-1:0] value);
        resize_to_out = value;
    endfunction

    assign in_ready = (state_q == ST_LOAD);
    assign busy = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done = (state_q == ST_DONE);
    assign out_valid = (state_q == ST_OUTPUT);

    always_comb begin
        out_data = '0;
        if (state_q == ST_OUTPUT) begin
            out_data = image_mem[y_q][x_q];
        end
    end

    always_comb begin
        unique case (load_band_q)
            2'd0: begin
                load_band_w = low_w_q;
                load_band_h = low_h_q;
            end
            2'd1: begin
                load_band_w = low_w_q;
                load_band_h = high_h_q;
            end
            2'd2: begin
                load_band_w = high_w_q;
                load_band_h = low_h_q;
            end
            default: begin
                load_band_w = high_w_q;
                load_band_h = high_h_q;
            end
        endcase
    end

    task automatic reset_counters();
        begin
            x_q <= '0;
            y_q <= '0;
            load_band_q <= 2'd0;
            load_x_q <= '0;
            load_y_q <= '0;
        end
    endtask

    task automatic start_col_l_inverse();
        begin
            x_q <= '0;
            y_q <= '0;
            if (high_h_q == '0) begin
                state_q <= ST_COL_L_MERGE;
            end else begin
                state_q <= ST_COL_L_UNUPDATE;
            end
        end
    endtask

    task automatic start_col_h_inverse_or_rows();
        begin
            x_q <= '0;
            y_q <= '0;
            if (high_w_q == '0) begin
                state_q <= ST_ROW_MERGE;
            end else if (high_h_q == '0) begin
                state_q <= ST_COL_H_MERGE;
            end else begin
                state_q <= ST_COL_H_UNUPDATE;
            end
        end
    endtask

    task automatic start_row_inverse_or_merge();
        begin
            x_q <= '0;
            y_q <= '0;
            if (high_w_q == '0) begin
                state_q <= ST_ROW_MERGE;
            end else begin
                state_q <= ST_ROW_UNUPDATE;
            end
        end
    endtask

    task automatic start_output();
        begin
            x_q <= '0;
            y_q <= '0;
            state_q <= ST_OUTPUT;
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

    task automatic advance_load_position();
        begin
            if ((load_x_q == (load_band_w - 1'b1)) && (load_y_q == (load_band_h - 1'b1))) begin
                load_x_q <= '0;
                load_y_q <= '0;
                unique case (load_band_q)
                    2'd0: begin
                        if (high_h_q != '0) begin
                            load_band_q <= 2'd1;
                        end else if (high_w_q != '0) begin
                            load_band_q <= 2'd2;
                        end else begin
                            start_col_l_inverse();
                        end
                    end
                    2'd1: begin
                        if (high_w_q != '0) begin
                            load_band_q <= 2'd2;
                        end else begin
                            start_col_l_inverse();
                        end
                    end
                    2'd2: begin
                        if (high_h_q != '0) begin
                            load_band_q <= 2'd3;
                        end else begin
                            start_col_l_inverse();
                        end
                    end
                    default: begin
                        start_col_l_inverse();
                    end
                endcase
            end else if (load_x_q == (load_band_w - 1'b1)) begin
                load_x_q <= '0;
                load_y_q <= load_y_q + 1'b1;
            end else begin
                load_x_q <= load_x_q + 1'b1;
            end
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
            load_band_q <= 2'd0;
            load_x_q <= '0;
            load_y_q <= '0;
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
                        if (in_band != load_band_q) begin
                            error <= 1'b1;
                        end

                        unique case (load_band_q)
                            2'd0: ll_mem[load_y_q][load_x_q] <= sx_in(in_data);
                            2'd1: lh_mem[load_y_q][load_x_q] <= sx_in(in_data);
                            2'd2: hl_mem[load_y_q][load_x_q] <= sx_in(in_data);
                            default: hh_mem[load_y_q][load_x_q] <= sx_in(in_data);
                        endcase
                        advance_load_position();
                    end
                end

                ST_COL_L_UNUPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(ll_mem[y_q][x_q]);
                    d_left = (y_q == '0) ? sx(lh_mem[0][x_q]) : sx(lh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(lh_mem[y_q][x_q]) : sx(lh_mem[high_h_q - 1'b1][x_q]);
                    ll_mem[y_q][x_q] <= resize_to_out(s0 - ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    advance_yx(low_h_q, low_w_q, ST_COL_L_UNPREDICT);
                end

                ST_COL_L_UNPREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(ll_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(ll_mem[y_q + 1'b1][x_q]) : sx(ll_mem[low_h_q - 1'b1][x_q]);
                    d0 = sx(lh_mem[y_q][x_q]);
                    lh_mem[y_q][x_q] <= resize_to_out(d0 + ((s0 + s1) >>> 1));
                    advance_yx(high_h_q, low_w_q, ST_COL_L_MERGE);
                end

                ST_COL_L_MERGE: begin
                    if (y_q[0]) begin
                        row_l_mem[y_q][x_q] <= lh_mem[y_q >> 1][x_q];
                    end else begin
                        row_l_mem[y_q][x_q] <= ll_mem[y_q >> 1][x_q];
                    end

                    if ((y_q == (height_q - 1'b1)) && (x_q == (low_w_q - 1'b1))) begin
                        start_col_h_inverse_or_rows();
                    end else begin
                        advance_yx(height_q, low_w_q, ST_COL_H_UNUPDATE);
                    end
                end

                ST_COL_H_UNUPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(hl_mem[y_q][x_q]);
                    d_left = (y_q == '0) ? sx(hh_mem[0][x_q]) : sx(hh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(hh_mem[y_q][x_q]) : sx(hh_mem[high_h_q - 1'b1][x_q]);
                    hl_mem[y_q][x_q] <= resize_to_out(s0 - ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    advance_yx(low_h_q, high_w_q, ST_COL_H_UNPREDICT);
                end

                ST_COL_H_UNPREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(hl_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(hl_mem[y_q + 1'b1][x_q]) : sx(hl_mem[low_h_q - 1'b1][x_q]);
                    d0 = sx(hh_mem[y_q][x_q]);
                    hh_mem[y_q][x_q] <= resize_to_out(d0 + ((s0 + s1) >>> 1));
                    advance_yx(high_h_q, high_w_q, ST_COL_H_MERGE);
                end

                ST_COL_H_MERGE: begin
                    if (y_q[0]) begin
                        row_h_mem[y_q][x_q] <= hh_mem[y_q >> 1][x_q];
                    end else begin
                        row_h_mem[y_q][x_q] <= hl_mem[y_q >> 1][x_q];
                    end

                    if ((y_q == (height_q - 1'b1)) && (x_q == (high_w_q - 1'b1))) begin
                        start_row_inverse_or_merge();
                    end else begin
                        advance_yx(height_q, high_w_q, ST_ROW_UNUPDATE);
                    end
                end

                ST_ROW_UNUPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(row_l_mem[y_q][x_q]);
                    d_left = (x_q == '0) ? sx(row_h_mem[y_q][0]) : sx(row_h_mem[y_q][x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_mem[y_q][x_q]) : sx(row_h_mem[y_q][high_w_q - 1'b1]);
                    row_l_mem[y_q][x_q] <= resize_to_out(s0 - ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    advance_xy(low_w_q, height_q, ST_ROW_UNPREDICT);
                end

                ST_ROW_UNPREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(row_l_mem[y_q][x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_mem[y_q][x_q + 1'b1]) : sx(row_l_mem[y_q][low_w_q - 1'b1]);
                    d0 = sx(row_h_mem[y_q][x_q]);
                    row_h_mem[y_q][x_q] <= resize_to_out(d0 + ((s0 + s1) >>> 1));
                    advance_xy(high_w_q, height_q, ST_ROW_MERGE);
                end

                ST_ROW_MERGE: begin
                    if (x_q[0]) begin
                        image_mem[y_q][x_q] <= row_h_mem[y_q][x_q >> 1];
                    end else begin
                        image_mem[y_q][x_q] <= row_l_mem[y_q][x_q >> 1];
                    end
                    if ((x_q == (width_q - 1'b1)) && (y_q == (height_q - 1'b1))) begin
                        start_output();
                    end else begin
                        advance_xy(width_q, height_q, ST_OUTPUT);
                    end
                end

                ST_OUTPUT: begin
                    if (out_valid && out_ready) begin
                        advance_xy(width_q, height_q, ST_DONE);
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
