module dwt_2d_97_frame #(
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

    localparam logic signed [COEF_W-1:0] COEF_ALPHA = -17'sd25987;
    localparam logic signed [COEF_W-1:0] COEF_BETA  = -17'sd868;
    localparam logic signed [COEF_W-1:0] COEF_GAMMA = 17'sd14466;
    localparam logic signed [COEF_W-1:0] COEF_DELTA = 17'sd7266;
    localparam logic signed [COEF_W-1:0] COEF_K     = 17'sd18835;
    localparam logic signed [COEF_W-1:0] COEF_K_INV = 17'sd14252;
    localparam logic signed [PROD_W-1:0] ROUND_POS  = 39'sd8192;
    localparam logic signed [PROD_W-1:0] ROUND_NEG  = 39'sd8191;

    typedef enum logic [4:0] {
        ST_IDLE,
        ST_LOAD,
        ST_ROW_SPLIT,
        ST_MUL,
        ST_MUL_ACC,
        ST_MUL_ROUND,
        ST_WRITE,
        ST_ROW_P1,
        ST_ROW_U1,
        ST_ROW_P2,
        ST_ROW_U2,
        ST_ROW_SCALE_L,
        ST_ROW_SCALE_H,
        ST_COL_L_SPLIT,
        ST_COL_L_P1,
        ST_COL_L_U1,
        ST_COL_L_P2,
        ST_COL_L_U2,
        ST_COL_L_SCALE_LL,
        ST_COL_L_SCALE_LH,
        ST_COL_H_SPLIT,
        ST_COL_H_P1,
        ST_COL_H_U1,
        ST_COL_H_P2,
        ST_COL_H_U2,
        ST_COL_H_SCALE_HL,
        ST_COL_H_SCALE_HH,
        ST_OUTPUT,
        ST_DONE
    } state_e;

    typedef enum logic [4:0] {
        OP_ROW_P1,
        OP_ROW_U1,
        OP_ROW_P2,
        OP_ROW_U2,
        OP_ROW_SCALE_L,
        OP_ROW_SCALE_H,
        OP_COL_L_P1,
        OP_COL_L_U1,
        OP_COL_L_P2,
        OP_COL_L_U2,
        OP_COL_L_SCALE_LL,
        OP_COL_L_SCALE_LH,
        OP_COL_H_P1,
        OP_COL_H_U1,
        OP_COL_H_P2,
        OP_COL_H_U2,
        OP_COL_H_SCALE_HL,
        OP_COL_H_SCALE_HH
    } op_e;

    state_e state_q;
    op_e op_q;

    logic [X_W-1:0] width_q;
    logic [Y_W-1:0] height_q;
    logic [X_W-1:0] low_w_q;
    logic [X_W-1:0] high_w_q;
    logic [Y_W-1:0] low_h_q;
    logic [Y_W-1:0] high_h_q;

    logic [X_W-1:0] x_q;
    logic [Y_W-1:0] y_q;
    logic writer_start_q;
    logic writer_done;
    logic [X_W-1:0] writer_x;
    logic [Y_W-1:0] writer_y;
    logic signed [OUT_W-1:0] writer_ll_data;
    logic signed [OUT_W-1:0] writer_lh_data;
    logic signed [OUT_W-1:0] writer_hl_data;
    logic signed [OUT_W-1:0] writer_hh_data;

    logic signed [OUT_W-1:0] image_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] row_l_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] row_h_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] ll_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] lh_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] hl_mem [0:MAX_H-1][0:MAX_W-1];
    logic signed [OUT_W-1:0] hh_mem [0:MAX_H-1][0:MAX_W-1];

    logic signed [OUT_W-1:0] pipe_base_q;
    logic signed [OUT_W-1:0] pipe_product_q;
    logic signed [PROD_W-1:0] pipe_product_full_q;
    logic signed [CALC_W-1:0] pipe_value_q;
    logic signed [COEF_W-1:0] pipe_coef_q;
    logic [2:0] mul_term_idx_q;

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
        case (op)
            OP_ROW_P1,
            OP_COL_L_P1,
            OP_COL_H_P1: is_alpha_op = 1'b1;
            default: is_alpha_op = 1'b0;
        endcase
    endfunction

    function automatic logic is_beta_op(input op_e op);
        case (op)
            OP_ROW_U1,
            OP_COL_L_U1,
            OP_COL_H_U1: is_beta_op = 1'b1;
            default: is_beta_op = 1'b0;
        endcase
    endfunction

    function automatic logic is_gamma_op(input op_e op);
        case (op)
            OP_ROW_P2,
            OP_COL_L_P2,
            OP_COL_H_P2: is_gamma_op = 1'b1;
            default: is_gamma_op = 1'b0;
        endcase
    endfunction

    function automatic logic is_delta_op(input op_e op);
        case (op)
            OP_ROW_U2,
            OP_COL_L_U2,
            OP_COL_H_U2: is_delta_op = 1'b1;
            default: is_delta_op = 1'b0;
        endcase
    endfunction

    function automatic logic is_k_op(input op_e op);
        case (op)
            OP_ROW_SCALE_L,
            OP_COL_L_SCALE_LL,
            OP_COL_H_SCALE_HL: is_k_op = 1'b1;
            default: is_k_op = 1'b0;
        endcase
    endfunction

    function automatic logic is_k_inv_op(input op_e op);
        case (op)
            OP_ROW_SCALE_H,
            OP_COL_L_SCALE_LH,
            OP_COL_H_SCALE_HH: is_k_inv_op = 1'b1;
            default: is_k_inv_op = 1'b0;
        endcase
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
        begin
            csd_term_last = (index == (csd_term_count(op) - 3'd1));
        end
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
        case (op)
            OP_ROW_SCALE_L,
            OP_ROW_SCALE_H,
            OP_COL_L_SCALE_LL,
            OP_COL_L_SCALE_LH,
            OP_COL_H_SCALE_HL,
            OP_COL_H_SCALE_HH: is_scale_op = 1'b1;
            default: is_scale_op = 1'b0;
        endcase
    endfunction

    assign in_ready = (state_q == ST_LOAD);
    assign busy = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done = (state_q == ST_DONE);

    assign writer_ll_data = ll_mem[writer_y][writer_x];
    assign writer_lh_data = lh_mem[writer_y][writer_x];
    assign writer_hl_data = hl_mem[writer_y][writer_x];
    assign writer_hh_data = hh_mem[writer_y][writer_x];

    dwt_subband_writer #(
        .DATA_W(OUT_W),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H)
    ) u_subband_writer (
        .clk(clk),
        .rst_n(rst_n),
        .start(writer_start_q),
        .low_w(low_w_q),
        .high_w(high_w_q),
        .low_h(low_h_q),
        .high_h(high_h_q),
        .rd_x(writer_x),
        .rd_y(writer_y),
        .ll_data(writer_ll_data),
        .lh_data(writer_lh_data),
        .hl_data(writer_hl_data),
        .hh_data(writer_hh_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band),
        .done_pulse(writer_done)
    );

    task automatic reset_counters();
        begin
            x_q <= '0;
            y_q <= '0;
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
                    if (next_state == ST_OUTPUT) begin
                        writer_start_q <= 1'b1;
                    end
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
                    if (next_state == ST_OUTPUT) begin
                        writer_start_q <= 1'b1;
                    end
                    state_q <= next_state;
                end else begin
                    x_q <= x_q + 1'b1;
                end
            end else begin
                y_q <= y_q + 1'b1;
            end
        end
    endtask

    task automatic start_output_or_h();
        begin
            x_q <= '0;
            y_q <= '0;
            if (high_w_q == '0) begin
                writer_start_q <= 1'b1;
                state_q <= ST_OUTPUT;
            end else begin
                state_q <= ST_COL_H_SPLIT;
            end
        end
    endtask

    task automatic start_pipe_op(
        input op_e op,
        input logic signed [OUT_W-1:0] base,
        input logic signed [CALC_W-1:0] value,
        input logic signed [COEF_W-1:0] coef
    );
        begin
            op_q <= op;
            pipe_base_q <= base;
            pipe_value_q <= value;
            pipe_coef_q <= coef;
            state_q <= ST_MUL;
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
            op_q <= OP_ROW_P1;
            pipe_base_q <= '0;
            pipe_product_q <= '0;
            pipe_product_full_q <= '0;
            pipe_value_q <= '0;
            pipe_coef_q <= '0;
            mul_term_idx_q <= '0;
            x_q <= '0;
            y_q <= '0;
            writer_start_q <= 1'b0;
            error <= 1'b0;
        end else begin
            writer_start_q <= 1'b0;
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
                        state_q <= (high_w_q == '0) ? ST_ROW_SCALE_L : ST_ROW_P1;
                    end else begin
                        advance_xy(low_w_q, height_q, ST_ROW_P1);
                    end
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
                            row_h_mem[y_q][x_q] <= write_value;
                            state_q <= ST_ROW_P1;
                            advance_xy(high_w_q, height_q, ST_ROW_U1);
                        end
                        OP_ROW_U1: begin
                            row_l_mem[y_q][x_q] <= write_value;
                            state_q <= ST_ROW_U1;
                            advance_xy(low_w_q, height_q, ST_ROW_P2);
                        end
                        OP_ROW_P2: begin
                            row_h_mem[y_q][x_q] <= write_value;
                            state_q <= ST_ROW_P2;
                            advance_xy(high_w_q, height_q, ST_ROW_U2);
                        end
                        OP_ROW_U2: begin
                            row_l_mem[y_q][x_q] <= write_value;
                            state_q <= ST_ROW_U2;
                            advance_xy(low_w_q, height_q, ST_ROW_SCALE_L);
                        end
                        OP_ROW_SCALE_L: begin
                            row_l_mem[y_q][x_q] <= write_value;
                            if ((x_q == (low_w_q - 1'b1)) && (y_q == (height_q - 1'b1))) begin
                                x_q <= '0;
                                y_q <= '0;
                                state_q <= (high_w_q == '0) ? ST_COL_L_SPLIT : ST_ROW_SCALE_H;
                            end else begin
                                state_q <= ST_ROW_SCALE_L;
                                advance_xy(low_w_q, height_q, ST_ROW_SCALE_H);
                            end
                        end
                        OP_ROW_SCALE_H: begin
                            row_h_mem[y_q][x_q] <= write_value;
                            state_q <= ST_ROW_SCALE_H;
                            advance_xy(high_w_q, height_q, ST_COL_L_SPLIT);
                        end
                        OP_COL_L_P1: begin
                            lh_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_L_P1;
                            advance_yx(high_h_q, low_w_q, ST_COL_L_U1);
                        end
                        OP_COL_L_U1: begin
                            ll_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_L_U1;
                            advance_yx(low_h_q, low_w_q, ST_COL_L_P2);
                        end
                        OP_COL_L_P2: begin
                            lh_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_L_P2;
                            advance_yx(high_h_q, low_w_q, ST_COL_L_U2);
                        end
                        OP_COL_L_U2: begin
                            ll_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_L_U2;
                            advance_yx(low_h_q, low_w_q, ST_COL_L_SCALE_LL);
                        end
                        OP_COL_L_SCALE_LL: begin
                            ll_mem[y_q][x_q] <= write_value;
                            if ((y_q == (low_h_q - 1'b1)) && (x_q == (low_w_q - 1'b1))) begin
                                if (high_h_q == '0) begin
                                    start_output_or_h();
                                end else begin
                                    x_q <= '0;
                                    y_q <= '0;
                                    state_q <= ST_COL_L_SCALE_LH;
                                end
                            end else begin
                                state_q <= ST_COL_L_SCALE_LL;
                                advance_yx(low_h_q, low_w_q, ST_COL_L_SCALE_LH);
                            end
                        end
                        OP_COL_L_SCALE_LH: begin
                            lh_mem[y_q][x_q] <= write_value;
                            if ((y_q == (high_h_q - 1'b1)) && (x_q == (low_w_q - 1'b1))) begin
                                start_output_or_h();
                            end else begin
                                state_q <= ST_COL_L_SCALE_LH;
                                advance_yx(high_h_q, low_w_q, ST_COL_H_SPLIT);
                            end
                        end
                        OP_COL_H_P1: begin
                            hh_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_H_P1;
                            advance_yx(high_h_q, high_w_q, ST_COL_H_U1);
                        end
                        OP_COL_H_U1: begin
                            hl_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_H_U1;
                            advance_yx(low_h_q, high_w_q, ST_COL_H_P2);
                        end
                        OP_COL_H_P2: begin
                            hh_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_H_P2;
                            advance_yx(high_h_q, high_w_q, ST_COL_H_U2);
                        end
                        OP_COL_H_U2: begin
                            hl_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_H_U2;
                            advance_yx(low_h_q, high_w_q, ST_COL_H_SCALE_HL);
                        end
                        OP_COL_H_SCALE_HL: begin
                            hl_mem[y_q][x_q] <= write_value;
                            if ((y_q == (low_h_q - 1'b1)) && (x_q == (high_w_q - 1'b1))) begin
                                x_q <= '0;
                                y_q <= '0;
                                if (high_h_q == '0) begin
                                    writer_start_q <= 1'b1;
                                    state_q <= ST_OUTPUT;
                                end else begin
                                    state_q <= ST_COL_H_SCALE_HH;
                                end
                            end else begin
                                state_q <= ST_COL_H_SCALE_HL;
                                advance_yx(low_h_q, high_w_q, ST_COL_H_SCALE_HH);
                            end
                        end
                        OP_COL_H_SCALE_HH: begin
                            hh_mem[y_q][x_q] <= write_value;
                            state_q <= ST_COL_H_SCALE_HH;
                            advance_yx(high_h_q, high_w_q, ST_OUTPUT);
                        end
                        default: begin
                            state_q <= ST_IDLE;
                            error <= 1'b1;
                        end
                    endcase
                end

                ST_ROW_P1: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(row_l_mem[y_q][x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_mem[y_q][x_q + 1'b1]) : sx(row_l_mem[y_q][low_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_P1, row_h_mem[y_q][x_q], s0 + s1, COEF_ALPHA);
                end

                ST_ROW_U1: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (x_q == '0) ? sx(row_h_mem[y_q][0]) : sx(row_h_mem[y_q][x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_mem[y_q][x_q]) : sx(row_h_mem[y_q][high_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_U1, row_l_mem[y_q][x_q], d_left + d_right, COEF_BETA);
                end

                ST_ROW_P2: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(row_l_mem[y_q][x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_mem[y_q][x_q + 1'b1]) : sx(row_l_mem[y_q][low_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_P2, row_h_mem[y_q][x_q], s0 + s1, COEF_GAMMA);
                end

                ST_ROW_U2: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (x_q == '0) ? sx(row_h_mem[y_q][0]) : sx(row_h_mem[y_q][x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_mem[y_q][x_q]) : sx(row_h_mem[y_q][high_w_q - 1'b1]);
                    start_pipe_op(OP_ROW_U2, row_l_mem[y_q][x_q], d_left + d_right, COEF_DELTA);
                end

                ST_ROW_SCALE_L: begin
                    start_pipe_op(OP_ROW_SCALE_L, '0, sx(row_l_mem[y_q][x_q]), COEF_K);
                end

                ST_ROW_SCALE_H: begin
                    start_pipe_op(OP_ROW_SCALE_H, '0, sx(row_h_mem[y_q][x_q]), COEF_K_INV);
                end

                ST_COL_L_SPLIT: begin
                    ll_mem[y_q][x_q] <= row_l_mem[y_q << 1][x_q];
                    if (y_q < high_h_q) begin
                        lh_mem[y_q][x_q] <= row_l_mem[(y_q << 1) + 1'b1][x_q];
                    end

                    if ((y_q == (low_h_q - 1'b1)) && (x_q == (low_w_q - 1'b1))) begin
                        x_q <= '0;
                        y_q <= '0;
                        state_q <= (high_h_q == '0) ? ST_COL_L_SCALE_LL : ST_COL_L_P1;
                    end else begin
                        advance_yx(low_h_q, low_w_q, ST_COL_L_P1);
                    end
                end

                ST_COL_L_P1: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(ll_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(ll_mem[y_q + 1'b1][x_q]) : sx(ll_mem[low_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_L_P1, lh_mem[y_q][x_q], s0 + s1, COEF_ALPHA);
                end

                ST_COL_L_U1: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (y_q == '0) ? sx(lh_mem[0][x_q]) : sx(lh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(lh_mem[y_q][x_q]) : sx(lh_mem[high_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_L_U1, ll_mem[y_q][x_q], d_left + d_right, COEF_BETA);
                end

                ST_COL_L_P2: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(ll_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(ll_mem[y_q + 1'b1][x_q]) : sx(ll_mem[low_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_L_P2, lh_mem[y_q][x_q], s0 + s1, COEF_GAMMA);
                end

                ST_COL_L_U2: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (y_q == '0) ? sx(lh_mem[0][x_q]) : sx(lh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(lh_mem[y_q][x_q]) : sx(lh_mem[high_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_L_U2, ll_mem[y_q][x_q], d_left + d_right, COEF_DELTA);
                end

                ST_COL_L_SCALE_LL: begin
                    start_pipe_op(OP_COL_L_SCALE_LL, '0, sx(ll_mem[y_q][x_q]), COEF_K);
                end

                ST_COL_L_SCALE_LH: begin
                    start_pipe_op(OP_COL_L_SCALE_LH, '0, sx(lh_mem[y_q][x_q]), COEF_K_INV);
                end

                ST_COL_H_SPLIT: begin
                    hl_mem[y_q][x_q] <= row_h_mem[y_q << 1][x_q];
                    if (y_q < high_h_q) begin
                        hh_mem[y_q][x_q] <= row_h_mem[(y_q << 1) + 1'b1][x_q];
                    end

                    if ((y_q == (low_h_q - 1'b1)) && (x_q == (high_w_q - 1'b1))) begin
                        x_q <= '0;
                        y_q <= '0;
                        state_q <= (high_h_q == '0) ? ST_COL_H_SCALE_HL : ST_COL_H_P1;
                    end else begin
                        advance_yx(low_h_q, high_w_q, ST_COL_H_P1);
                    end
                end

                ST_COL_H_P1: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(hl_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(hl_mem[y_q + 1'b1][x_q]) : sx(hl_mem[low_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_H_P1, hh_mem[y_q][x_q], s0 + s1, COEF_ALPHA);
                end

                ST_COL_H_U1: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (y_q == '0) ? sx(hh_mem[0][x_q]) : sx(hh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(hh_mem[y_q][x_q]) : sx(hh_mem[high_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_H_U1, hl_mem[y_q][x_q], d_left + d_right, COEF_BETA);
                end

                ST_COL_H_P2: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    s0 = sx(hl_mem[y_q][x_q]);
                    s1 = (y_q + 1'b1 < low_h_q) ? sx(hl_mem[y_q + 1'b1][x_q]) : sx(hl_mem[low_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_H_P2, hh_mem[y_q][x_q], s0 + s1, COEF_GAMMA);
                end

                ST_COL_H_U2: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    d_left = (y_q == '0) ? sx(hh_mem[0][x_q]) : sx(hh_mem[y_q - 1'b1][x_q]);
                    d_right = (y_q < high_h_q) ? sx(hh_mem[y_q][x_q]) : sx(hh_mem[high_h_q - 1'b1][x_q]);
                    start_pipe_op(OP_COL_H_U2, hl_mem[y_q][x_q], d_left + d_right, COEF_DELTA);
                end

                ST_COL_H_SCALE_HL: begin
                    start_pipe_op(OP_COL_H_SCALE_HL, '0, sx(hl_mem[y_q][x_q]), COEF_K);
                end

                ST_COL_H_SCALE_HH: begin
                    start_pipe_op(OP_COL_H_SCALE_HH, '0, sx(hh_mem[y_q][x_q]), COEF_K_INV);
                end

                ST_OUTPUT: begin
                    if (writer_done) begin
                        state_q <= ST_DONE;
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
