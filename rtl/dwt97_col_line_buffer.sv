module dwt97_col_line_buffer #(
    parameter int IN_W    = 16,
    parameter int OUT_W   = 16,
    parameter int MAX_LEN = 16
) (
    input  logic clk,
    input  logic rst_n,

    input  logic start,
    input  logic [$clog2(MAX_LEN+1)-1:0] cfg_length,

    input  logic in_valid,
    output logic in_ready,
    input  logic signed [IN_W-1:0] in_data,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [OUT_W-1:0] out_data,
    output logic out_is_high,
    output logic [$clog2(MAX_LEN+1)-1:0] out_index,

    output logic done,
    output logic busy,
    output logic error
);
    localparam int IDX_W = $clog2(MAX_LEN+1);
    localparam int CALC_W = OUT_W + 6;
    localparam int COEF_FRAC = 14;
    localparam int COEF_W = 17;
    localparam int PROD_W = CALC_W + COEF_W;
    localparam logic signed [PROD_W-1:0] ROUND_POS = $signed({{(PROD_W-14){1'b0}}, 14'd8192});
    localparam logic signed [PROD_W-1:0] ROUND_NEG = $signed({{(PROD_W-13){1'b0}}, 13'd8191});

    typedef enum logic [3:0] {
        ST_IDLE,
        ST_LOAD,
        ST_P1,
        ST_U1,
        ST_P2,
        ST_U2,
        ST_SCALE_L,
        ST_SCALE_H,
        ST_MUL,
        ST_MUL_ACC,
        ST_MUL_ROUND,
        ST_WRITE,
        ST_OUT_LOW,
        ST_OUT_HIGH,
        ST_DONE
    } state_e;

    typedef enum logic [2:0] {
        OP_P1,
        OP_U1,
        OP_P2,
        OP_U2,
        OP_SCALE_L,
        OP_SCALE_H
    } op_e;

    state_e state_q;
    op_e op_q;

    logic [IDX_W-1:0] length_q;
    logic [IDX_W-1:0] low_len_q;
    logic [IDX_W-1:0] high_len_q;
    logic [IDX_W-1:0] row_q;
    logic [IDX_W-1:0] x_q;
    logic [IDX_W-1:0] out_idx_q;

    logic signed [OUT_W-1:0] low_mem [0:MAX_LEN-1];
    logic signed [OUT_W-1:0] high_mem [0:MAX_LEN-1];

    logic signed [OUT_W-1:0] pipe_base_q;
    logic signed [OUT_W-1:0] pipe_product_q;
    logic signed [CALC_W-1:0] pipe_value_q;
    logic signed [PROD_W-1:0] pipe_product_full_q;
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
        is_alpha_op = (op == OP_P1);
    endfunction

    function automatic logic is_beta_op(input op_e op);
        is_beta_op = (op == OP_U1);
    endfunction

    function automatic logic is_gamma_op(input op_e op);
        is_gamma_op = (op == OP_P2);
    endfunction

    function automatic logic is_delta_op(input op_e op);
        is_delta_op = (op == OP_U2);
    endfunction

    function automatic logic is_k_op(input op_e op);
        is_k_op = (op == OP_SCALE_L);
    endfunction

    function automatic logic is_k_inv_op(input op_e op);
        is_k_inv_op = (op == OP_SCALE_H);
    endfunction

    function automatic logic is_scale_op(input op_e op);
        is_scale_op = is_k_op(op) || is_k_inv_op(op);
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

    function automatic logic signed [OUT_W-1:0] round_q14_product(input logic signed [PROD_W-1:0] prod);
        logic signed [PROD_W-1:0] rounded;
        logic signed [PROD_W-1:0] shifted;
        begin
            rounded = prod[PROD_W-1] ? (prod + ROUND_NEG) : (prod + ROUND_POS);
            shifted = rounded >>> COEF_FRAC;
            round_q14_product = $signed(shifted[OUT_W-1:0]);
        end
    endfunction

    assign in_ready = (state_q == ST_LOAD);
    assign out_valid = (state_q == ST_OUT_LOW) || (state_q == ST_OUT_HIGH);
    assign out_data = (state_q == ST_OUT_HIGH) ? high_mem[out_idx_q] : low_mem[out_idx_q];
    assign out_is_high = (state_q == ST_OUT_HIGH);
    assign out_index = out_idx_q;
    assign busy = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done = (state_q == ST_DONE);

    task automatic clear_datapath();
        begin
            length_q <= '0;
            low_len_q <= '0;
            high_len_q <= '0;
            row_q <= '0;
            x_q <= '0;
            out_idx_q <= '0;
            op_q <= OP_P1;
            pipe_base_q <= '0;
            pipe_product_q <= '0;
            pipe_value_q <= '0;
            pipe_product_full_q <= '0;
            mul_term_idx_q <= '0;
            for (int i = 0; i < MAX_LEN; i++) begin
                low_mem[i] <= '0;
                high_mem[i] <= '0;
            end
        end
    endtask

    task automatic start_run();
        begin
            clear_datapath();
            length_q <= cfg_length;
            low_len_q <= (cfg_length >> 1) + cfg_length[0];
            high_len_q <= cfg_length >> 1;
            state_q <= ST_LOAD;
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

    task automatic advance_after_write(input state_e same_state, input logic [IDX_W-1:0] limit, input state_e next_state);
        begin
            if (x_q == (limit - 1'b1)) begin
                x_q <= '0;
                state_q <= next_state;
            end else begin
                x_q <= x_q + 1'b1;
                state_q <= same_state;
            end
        end
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            error <= 1'b0;
            clear_datapath();
        end else begin
            case (state_q)
                ST_IDLE: begin
                    error <= 1'b0;
                    if (start) begin
                        if ((cfg_length == '0) || (cfg_length > MAX_LEN[IDX_W-1:0])) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            start_run();
                        end
                    end
                end

                ST_LOAD: begin
                    if (in_valid && in_ready) begin
                        if (row_q[0] == 1'b0) begin
                            low_mem[row_q >> 1] <= sx_in(in_data);
                        end else begin
                            high_mem[row_q >> 1] <= sx_in(in_data);
                        end

                        if (row_q == (length_q - 1'b1)) begin
                            row_q <= '0;
                            x_q <= '0;
                            state_q <= (high_len_q == '0) ? ST_SCALE_L : ST_P1;
                        end else begin
                            row_q <= row_q + 1'b1;
                        end
                    end
                end

                ST_P1: begin
                    start_pipe_op(OP_P1,
                                  high_mem[x_q],
                                  sx(low_mem[x_q]) + sx((x_q + 1'b1 < low_len_q) ? low_mem[x_q + 1'b1] : low_mem[low_len_q - 1'b1]));
                end

                ST_U1: begin
                    start_pipe_op(OP_U1,
                                  low_mem[x_q],
                                  sx((x_q == '0) ? high_mem[0] : high_mem[x_q - 1'b1]) +
                                  sx((x_q < high_len_q) ? high_mem[x_q] : high_mem[high_len_q - 1'b1]));
                end

                ST_P2: begin
                    start_pipe_op(OP_P2,
                                  high_mem[x_q],
                                  sx(low_mem[x_q]) + sx((x_q + 1'b1 < low_len_q) ? low_mem[x_q + 1'b1] : low_mem[low_len_q - 1'b1]));
                end

                ST_U2: begin
                    start_pipe_op(OP_U2,
                                  low_mem[x_q],
                                  sx((x_q == '0) ? high_mem[0] : high_mem[x_q - 1'b1]) +
                                  sx((x_q < high_len_q) ? high_mem[x_q] : high_mem[high_len_q - 1'b1]));
                end

                ST_SCALE_L: begin
                    start_pipe_op(OP_SCALE_L, '0, sx(low_mem[x_q]));
                end

                ST_SCALE_H: begin
                    start_pipe_op(OP_SCALE_H, '0, sx(high_mem[x_q]));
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
                        OP_P1: begin
                            high_mem[x_q] <= write_value;
                            advance_after_write(ST_P1, high_len_q, ST_U1);
                        end
                        OP_U1: begin
                            low_mem[x_q] <= write_value;
                            advance_after_write(ST_U1, low_len_q, ST_P2);
                        end
                        OP_P2: begin
                            high_mem[x_q] <= write_value;
                            advance_after_write(ST_P2, high_len_q, ST_U2);
                        end
                        OP_U2: begin
                            low_mem[x_q] <= write_value;
                            advance_after_write(ST_U2, low_len_q, ST_SCALE_L);
                        end
                        OP_SCALE_L: begin
                            low_mem[x_q] <= write_value;
                            if (x_q == (low_len_q - 1'b1)) begin
                                x_q <= '0;
                                out_idx_q <= '0;
                                state_q <= (high_len_q == '0) ? ST_OUT_LOW : ST_SCALE_H;
                            end else begin
                                x_q <= x_q + 1'b1;
                                state_q <= ST_SCALE_L;
                            end
                        end
                        OP_SCALE_H: begin
                            high_mem[x_q] <= write_value;
                            if (x_q == (high_len_q - 1'b1)) begin
                                x_q <= '0;
                                out_idx_q <= '0;
                                state_q <= ST_OUT_LOW;
                            end else begin
                                x_q <= x_q + 1'b1;
                                state_q <= ST_SCALE_H;
                            end
                        end
                        default: begin
                            state_q <= ST_DONE;
                            error <= 1'b1;
                        end
                    endcase
                end

                ST_OUT_LOW: begin
                    if (out_ready) begin
                        if (out_idx_q == (low_len_q - 1'b1)) begin
                            if (high_len_q == '0) begin
                                state_q <= ST_DONE;
                            end else begin
                                out_idx_q <= '0;
                                state_q <= ST_OUT_HIGH;
                            end
                        end else begin
                            out_idx_q <= out_idx_q + 1'b1;
                        end
                    end
                end

                ST_OUT_HIGH: begin
                    if (out_ready) begin
                        if (out_idx_q == (high_len_q - 1'b1)) begin
                            state_q <= ST_DONE;
                        end else begin
                            out_idx_q <= out_idx_q + 1'b1;
                        end
                    end
                end

                ST_DONE: begin
                    if (start) begin
                        error <= 1'b0;
                        if ((cfg_length == '0) || (cfg_length > MAX_LEN[IDX_W-1:0])) begin
                            error <= 1'b1;
                        end else begin
                            start_run();
                        end
                    end
                end

                default: begin
                    state_q <= ST_IDLE;
                    error <= 1'b1;
                    clear_datapath();
                end
            endcase
        end
    end
endmodule
