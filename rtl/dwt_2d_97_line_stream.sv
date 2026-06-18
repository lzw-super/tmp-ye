module dwt_2d_97_line_stream #(
    parameter int IN_W  = 16,
    parameter int OUT_W = 16,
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
    localparam int CALC_W = OUT_W + 6;
    localparam int COEF_FRAC = 14;
    localparam int COEF_W = 17;
    localparam int PROD_W = CALC_W + COEF_W;

    localparam logic signed [PROD_W-1:0] ROUND_POS = 39'sd8192;
    localparam logic signed [PROD_W-1:0] ROUND_NEG = 39'sd8191;

    typedef enum logic [4:0] {
        ST_IDLE,
        ST_START_ARRAYS,
        ST_LOAD_ROW,
        ST_ROW_SPLIT,
        ST_ROW_P1,
        ST_ROW_U1,
        ST_ROW_P2,
        ST_ROW_U2,
        ST_ROW_SCALE_L,
        ST_ROW_SCALE_H,
        ST_MUL,
        ST_MUL_ACC,
        ST_MUL_ROUND,
        ST_WRITE,
        ST_FEED_LOW,
        ST_FEED_HIGH,
        ST_DRAIN,
        ST_DONE
    } state_e;

    typedef enum logic [2:0] {
        OP_ROW_P1,
        OP_ROW_U1,
        OP_ROW_P2,
        OP_ROW_U2,
        OP_ROW_SCALE_L,
        OP_ROW_SCALE_H
    } op_e;

    state_e state_q;
    op_e op_q;

    logic [X_W-1:0] width_q;
    logic [Y_W-1:0] height_q;
    logic [X_W-1:0] low_w_q;
    logic [X_W-1:0] high_w_q;
    logic [X_W-1:0] x_q;
    logic [Y_W-1:0] y_q;

    logic signed [OUT_W-1:0] row_in_mem [0:MAX_W-1];
    logic signed [OUT_W-1:0] row_l_cur [0:MAX_W-1];
    logic signed [OUT_W-1:0] row_h_cur [0:MAX_W-1];

    logic signed [OUT_W-1:0] pipe_base_q;
    logic signed [OUT_W-1:0] pipe_product_q;
    logic signed [PROD_W-1:0] pipe_product_full_q;
    logic signed [CALC_W-1:0] pipe_value_q;
    logic [2:0] mul_term_idx_q;

    logic low_start;
    logic low_in_valid;
    logic low_in_ready;
    logic signed [OUT_W-1:0] low_in_data;
    logic [X_W-1:0] low_in_col;
    logic low_out_valid;
    logic low_out_ready;
    logic signed [OUT_W-1:0] low_out_data;
    logic [1:0] low_out_band;
    logic low_done;
    logic low_busy;
    logic low_error;

    logic high_start;
    logic high_in_valid;
    logic high_in_ready;
    logic signed [OUT_W-1:0] high_in_data;
    logic [X_W-1:0] high_in_col;
    logic high_out_valid;
    logic high_out_ready;
    logic signed [OUT_W-1:0] high_out_data;
    logic [1:0] high_out_band;
    logic high_done;
    logic high_busy;
    logic high_error;

    logic high_path_active_q;

    function automatic logic signed [CALC_W-1:0] sx(input logic signed [OUT_W-1:0] value);
        sx = $signed({{(CALC_W-OUT_W){value[OUT_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] sx_in(input logic signed [IN_W-1:0] value);
        sx_in = $signed({{(OUT_W-IN_W){value[IN_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] resize_to_out(input logic signed [CALC_W-1:0] value);
        resize_to_out = $signed(value[OUT_W-1:0]);
    endfunction

    function automatic logic signed [PROD_W-1:0] sx_product_value(input logic signed [CALC_W-1:0] value);
        sx_product_value = $signed({{(PROD_W-CALC_W){value[CALC_W-1]}}, value});
    endfunction

    function automatic logic is_alpha_op(input op_e op);
        is_alpha_op = (op == OP_ROW_P1);
    endfunction

    function automatic logic is_beta_op(input op_e op);
        is_beta_op = (op == OP_ROW_U1);
    endfunction

    function automatic logic is_gamma_op(input op_e op);
        is_gamma_op = (op == OP_ROW_P2);
    endfunction

    function automatic logic is_delta_op(input op_e op);
        is_delta_op = (op == OP_ROW_U2);
    endfunction

    function automatic logic is_k_op(input op_e op);
        is_k_op = (op == OP_ROW_SCALE_L);
    endfunction

    function automatic logic is_k_inv_op(input op_e op);
        is_k_inv_op = (op == OP_ROW_SCALE_H);
    endfunction

    function automatic logic [2:0] csd_term_count(input op_e op);
        if (is_alpha_op(op) || is_k_op(op)) begin
            csd_term_count = 3'd7;
        end else if (is_delta_op(op) || is_k_inv_op(op)) begin
            csd_term_count = 3'd5;
        end else begin
            csd_term_count = 3'd4;
        end
    endfunction

    function automatic logic [4:0] csd_term_shift(input op_e op, input logic [2:0] index);
        if (is_alpha_op(op)) begin
            case (index)
                3'd0: csd_term_shift = 5'd0;
                3'd1: csd_term_shift = 5'd2;
                3'd2: csd_term_shift = 5'd7;
                3'd3: csd_term_shift = 5'd9;
                3'd4: csd_term_shift = 5'd11;
                3'd5: csd_term_shift = 5'd13;
                default: csd_term_shift = 5'd15;
            endcase
        end else if (is_beta_op(op)) begin
            case (index)
                3'd0: csd_term_shift = 5'd2;
                3'd1: csd_term_shift = 5'd5;
                3'd2: csd_term_shift = 5'd7;
                default: csd_term_shift = 5'd10;
            endcase
        end else if (is_gamma_op(op)) begin
            case (index)
                3'd0: csd_term_shift = 5'd1;
                3'd1: csd_term_shift = 5'd7;
                3'd2: csd_term_shift = 5'd11;
                default: csd_term_shift = 5'd14;
            endcase
        end else if (is_delta_op(op)) begin
            case (index)
                3'd0: csd_term_shift = 5'd1;
                3'd1: csd_term_shift = 5'd5;
                3'd2: csd_term_shift = 5'd7;
                3'd3: csd_term_shift = 5'd10;
                default: csd_term_shift = 5'd13;
            endcase
        end else if (is_k_op(op)) begin
            case (index)
                3'd0: csd_term_shift = 5'd0;
                3'd1: csd_term_shift = 5'd2;
                3'd2: csd_term_shift = 5'd4;
                3'd3: csd_term_shift = 5'd7;
                3'd4: csd_term_shift = 5'd9;
                3'd5: csd_term_shift = 5'd11;
                default: csd_term_shift = 5'd14;
            endcase
        end else begin
            case (index)
                3'd0: csd_term_shift = 5'd2;
                3'd1: csd_term_shift = 5'd4;
                3'd2: csd_term_shift = 5'd6;
                3'd3: csd_term_shift = 5'd11;
                default: csd_term_shift = 5'd14;
            endcase
        end
    endfunction

    function automatic logic csd_term_negative(input op_e op, input logic [2:0] index);
        if (is_alpha_op(op)) begin
            case (index)
                3'd1,
                3'd4,
                3'd6: csd_term_negative = 1'b1;
                default: csd_term_negative = 1'b0;
            endcase
        end else if (is_beta_op(op)) begin
            case (index)
                3'd0,
                3'd3: csd_term_negative = 1'b1;
                default: csd_term_negative = 1'b0;
            endcase
        end else if (is_gamma_op(op)) begin
            csd_term_negative = (index == 3'd2);
        end else if (is_delta_op(op)) begin
            case (index)
                3'd1,
                3'd3: csd_term_negative = 1'b1;
                default: csd_term_negative = 1'b0;
            endcase
        end else if (is_k_op(op)) begin
            case (index)
                3'd0,
                3'd3: csd_term_negative = 1'b1;
                default: csd_term_negative = 1'b0;
            endcase
        end else begin
            csd_term_negative = (index != 3'd4);
        end
    endfunction

    function automatic logic signed [PROD_W-1:0] csd_term_value(
        input logic signed [CALC_W-1:0] value,
        input op_e op,
        input logic [2:0] index
    );
        logic signed [PROD_W-1:0] x;
        begin
            x = sx_product_value(value);
            csd_term_value = x <<< csd_term_shift(op, index);
        end
    endfunction

    function automatic logic signed [PROD_W-1:0] csd_accumulate_next(
        input logic signed [PROD_W-1:0] acc,
        input logic signed [CALC_W-1:0] value,
        input op_e op,
        input logic [2:0] index
    );
        logic signed [PROD_W-1:0] term;
        begin
            term = csd_term_value(value, op, index);
            csd_accumulate_next = csd_term_negative(op, index) ? (acc - term) : (acc + term);
        end
    endfunction

    function automatic logic csd_term_last(input op_e op, input logic [2:0] index);
        csd_term_last = (index == (csd_term_count(op) - 3'd1));
    endfunction

    function automatic logic signed [OUT_W-1:0] round_q14_product(
        input logic signed [PROD_W-1:0] prod
    );
        logic signed [PROD_W-1:0] rounded;
        logic signed [PROD_W-1:0] shifted;
        begin
            rounded = prod[PROD_W-1] ? (prod + ROUND_NEG) : (prod + ROUND_POS);
            shifted = rounded >>> COEF_FRAC;
            round_q14_product = $signed(shifted[OUT_W-1:0]);
        end
    endfunction

    function automatic logic is_scale_op(input op_e op);
        is_scale_op = (op == OP_ROW_SCALE_L) || (op == OP_ROW_SCALE_H);
    endfunction

    assign low_start = (state_q == ST_START_ARRAYS);
    assign high_start = (state_q == ST_START_ARRAYS) && (high_w_q != '0);

    assign low_in_valid = (state_q == ST_FEED_LOW);
    assign low_in_data = row_l_cur[x_q];
    assign low_in_col = x_q;

    assign high_in_valid = (state_q == ST_FEED_HIGH);
    assign high_in_data = row_h_cur[x_q];
    assign high_in_col = x_q;

    assign low_out_ready = out_ready && low_out_valid;
    assign high_out_ready = out_ready && !low_out_valid && high_out_valid;

    assign out_valid = low_out_valid || high_out_valid;
    assign out_data = low_out_valid ? low_out_data : high_out_data;
    assign out_band = low_out_valid ? low_out_band : high_out_band;

    assign in_ready = (state_q == ST_LOAD_ROW);
    assign busy = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done = (state_q == ST_DONE);

    dwt97_col_line_array #(
        .DATA_W(OUT_W),
        .MAX_COLS(MAX_W),
        .MAX_LEN(MAX_H)
    ) u_low_cols (
        .clk(clk),
        .rst_n(rst_n),
        .start(low_start),
        .cfg_cols(low_w_q),
        .cfg_length(height_q),
        .cfg_base_band(2'd0),
        .in_valid(low_in_valid),
        .in_ready(low_in_ready),
        .in_data(low_in_data),
        .in_col(low_in_col),
        .out_valid(low_out_valid),
        .out_ready(low_out_ready),
        .out_data(low_out_data),
        .out_band(low_out_band),
        .out_x(),
        .out_y(),
        .done(low_done),
        .busy(low_busy),
        .error(low_error)
    );

    dwt97_col_line_array #(
        .DATA_W(OUT_W),
        .MAX_COLS(MAX_W),
        .MAX_LEN(MAX_H)
    ) u_high_cols (
        .clk(clk),
        .rst_n(rst_n),
        .start(high_start),
        .cfg_cols(high_w_q),
        .cfg_length(height_q),
        .cfg_base_band(2'd2),
        .in_valid(high_in_valid),
        .in_ready(high_in_ready),
        .in_data(high_in_data),
        .in_col(high_in_col),
        .out_valid(high_out_valid),
        .out_ready(high_out_ready),
        .out_data(high_out_data),
        .out_band(high_out_band),
        .out_x(),
        .out_y(),
        .done(high_done),
        .busy(high_busy),
        .error(high_error)
    );

    task automatic latch_config();
        begin
            width_q <= cfg_width;
            height_q <= cfg_height;
            low_w_q <= (cfg_width >> 1) + cfg_width[0];
            high_w_q <= cfg_width >> 1;
            x_q <= '0;
            y_q <= '0;
            high_path_active_q <= (cfg_width >> 1) != '0;
            state_q <= ST_START_ARRAYS;
        end
    endtask

    task automatic start_pipe_op(
        input op_e op,
        input logic signed [OUT_W-1:0] base,
        input logic signed [CALC_W-1:0] value
    );
        begin
            op_q <= op;
            pipe_base_q <= base;
            pipe_value_q <= value;
            state_q <= ST_MUL;
        end
    endtask

    task automatic advance_after_low_feed();
        begin
            if (x_q == (low_w_q - 1'b1)) begin
                x_q <= '0;
                if (high_w_q == '0) begin
                    if (y_q == (height_q - 1'b1)) begin
                        state_q <= ST_DRAIN;
                    end else begin
                        y_q <= y_q + 1'b1;
                        state_q <= ST_LOAD_ROW;
                    end
                end else begin
                    state_q <= ST_FEED_HIGH;
                end
            end else begin
                x_q <= x_q + 1'b1;
            end
        end
    endtask

    task automatic advance_after_high_feed();
        begin
            if (x_q == (high_w_q - 1'b1)) begin
                x_q <= '0;
                if (y_q == (height_q - 1'b1)) begin
                    state_q <= ST_DRAIN;
                end else begin
                    y_q <= y_q + 1'b1;
                    state_q <= ST_LOAD_ROW;
                end
            end else begin
                x_q <= x_q + 1'b1;
            end
        end
    endtask

    task automatic advance_row_write(input logic [X_W-1:0] max_x, input state_e next_state);
        begin
            if (x_q == (max_x - 1'b1)) begin
                x_q <= '0;
                state_q <= next_state;
            end else begin
                x_q <= x_q + 1'b1;
                state_q <= op_q_to_state(op_q);
            end
        end
    endtask

    function automatic state_e op_q_to_state(input op_e op);
        begin
            case (op)
                OP_ROW_P1: op_q_to_state = ST_ROW_P1;
                OP_ROW_U1: op_q_to_state = ST_ROW_U1;
                OP_ROW_P2: op_q_to_state = ST_ROW_P2;
                OP_ROW_U2: op_q_to_state = ST_ROW_U2;
                OP_ROW_SCALE_L: op_q_to_state = ST_ROW_SCALE_L;
                default: op_q_to_state = ST_ROW_SCALE_H;
            endcase
        end
    endfunction

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            op_q <= OP_ROW_P1;
            width_q <= '0;
            height_q <= '0;
            low_w_q <= '0;
            high_w_q <= '0;
            x_q <= '0;
            y_q <= '0;
            pipe_base_q <= '0;
            pipe_product_q <= '0;
            pipe_product_full_q <= '0;
            pipe_value_q <= '0;
            mul_term_idx_q <= '0;
            high_path_active_q <= 1'b0;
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
                            latch_config();
                        end
                    end
                end

                ST_START_ARRAYS: begin
                    state_q <= ST_LOAD_ROW;
                end

                ST_LOAD_ROW: begin
                    if (in_valid && in_ready) begin
                        row_in_mem[x_q] <= sx_in(in_data);
                        if (x_q == (width_q - 1'b1)) begin
                            x_q <= '0;
                            state_q <= ST_ROW_SPLIT;
                        end else begin
                            x_q <= x_q + 1'b1;
                        end
                    end
                end

                ST_ROW_SPLIT: begin
                    row_l_cur[x_q] <= row_in_mem[x_q << 1];
                    if (x_q < high_w_q) begin
                        row_h_cur[x_q] <= row_in_mem[(x_q << 1) + 1'b1];
                    end

                    if (x_q == (low_w_q - 1'b1)) begin
                        x_q <= '0;
                        state_q <= (high_w_q == '0) ? ST_ROW_SCALE_L : ST_ROW_P1;
                    end else begin
                        x_q <= x_q + 1'b1;
                    end
                end

                ST_ROW_P1: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(row_l_cur[x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_cur[x_q + 1'b1]) : sx(row_l_cur[low_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_P1, row_h_cur[x_q], s0 + s1);
                end

                ST_ROW_U1: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (x_q == '0) ? sx(row_h_cur[0]) : sx(row_h_cur[x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_cur[x_q]) : sx(row_h_cur[high_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_U1, row_l_cur[x_q], d_left + d_right);
                end

                ST_ROW_P2: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(row_l_cur[x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_cur[x_q + 1'b1]) : sx(row_l_cur[low_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_P2, row_h_cur[x_q], s0 + s1);
                end

                ST_ROW_U2: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (x_q == '0) ? sx(row_h_cur[0]) : sx(row_h_cur[x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_cur[x_q]) : sx(row_h_cur[high_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_U2, row_l_cur[x_q], d_left + d_right);
                end

                ST_ROW_SCALE_L: begin
                    start_pipe_op(OP_ROW_SCALE_L, '0, sx(row_l_cur[x_q]));
                end

                ST_ROW_SCALE_H: begin
                    start_pipe_op(OP_ROW_SCALE_H, '0, sx(row_h_cur[x_q]));
                end

                ST_MUL: begin
                    pipe_product_full_q <= '0;
                    mul_term_idx_q <= '0;
                    state_q <= ST_MUL_ACC;
                end

                ST_MUL_ACC: begin
                    pipe_product_full_q <= csd_accumulate_next(
                        pipe_product_full_q,
                        pipe_value_q,
                        op_q,
                        mul_term_idx_q
                    );
                    if (csd_term_last(op_q, mul_term_idx_q)) begin
                        state_q <= ST_MUL_ROUND;
                    end else begin
                        mul_term_idx_q <= mul_term_idx_q + 3'd1;
                    end
                end

                ST_MUL_ROUND: begin
                    pipe_product_q <= round_q14_product(pipe_product_full_q);
                    state_q <= ST_WRITE;
                end

                ST_WRITE: begin
                    logic signed [OUT_W-1:0] write_value;
                    write_value = is_scale_op(op_q) ? pipe_product_q : resize_to_out(sx(pipe_base_q) + sx(pipe_product_q));
                    case (op_q)
                        OP_ROW_P1: begin
                            row_h_cur[x_q] <= write_value;
                            advance_row_write(high_w_q, ST_ROW_U1);
                        end
                        OP_ROW_U1: begin
                            row_l_cur[x_q] <= write_value;
                            advance_row_write(low_w_q, ST_ROW_P2);
                        end
                        OP_ROW_P2: begin
                            row_h_cur[x_q] <= write_value;
                            advance_row_write(high_w_q, ST_ROW_U2);
                        end
                        OP_ROW_U2: begin
                            row_l_cur[x_q] <= write_value;
                            advance_row_write(low_w_q, ST_ROW_SCALE_L);
                        end
                        OP_ROW_SCALE_L: begin
                            row_l_cur[x_q] <= write_value;
                            if (x_q == (low_w_q - 1'b1)) begin
                                x_q <= '0;
                                state_q <= (high_w_q == '0) ? ST_FEED_LOW : ST_ROW_SCALE_H;
                            end else begin
                                x_q <= x_q + 1'b1;
                                state_q <= ST_ROW_SCALE_L;
                            end
                        end
                        OP_ROW_SCALE_H: begin
                            row_h_cur[x_q] <= write_value;
                            if (x_q == (high_w_q - 1'b1)) begin
                                x_q <= '0;
                                state_q <= ST_FEED_LOW;
                            end else begin
                                x_q <= x_q + 1'b1;
                                state_q <= ST_ROW_SCALE_H;
                            end
                        end
                        default: begin
                            state_q <= ST_IDLE;
                            error <= 1'b1;
                        end
                    endcase
                end

                ST_FEED_LOW: begin
                    if (low_in_ready) begin
                        advance_after_low_feed();
                    end
                end

                ST_FEED_HIGH: begin
                    if (high_in_ready) begin
                        advance_after_high_feed();
                    end
                end

                ST_DRAIN: begin
                    if (low_error || high_error) begin
                        error <= 1'b1;
                        state_q <= ST_DONE;
                    end else if (low_done && (!high_path_active_q || high_done)) begin
                        state_q <= ST_DONE;
                    end
                end

                ST_DONE: begin
                    if (start) begin
                        error <= 1'b0;
                        if ((cfg_width == '0) || (cfg_height == '0) ||
                            (cfg_width > MAX_W[X_W-1:0]) || (cfg_height > MAX_H[Y_W-1:0])) begin
                            error <= 1'b1;
                        end else begin
                            latch_config();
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
