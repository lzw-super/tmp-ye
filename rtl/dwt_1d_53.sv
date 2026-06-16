module dwt_1d_53 #(
    parameter int IN_W   = 12,
    parameter int OUT_W  = 12,
    parameter int MAX_N  = 128
) (
    input  logic clk,
    input  logic rst_n,

    input  logic start,
    input  logic [$clog2(MAX_N+1)-1:0] cfg_len,
    input  logic in_valid,
    output logic in_ready,
    input  logic signed [IN_W-1:0] in_data,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [OUT_W-1:0] out_data,
    output logic out_is_high,

    output logic done,
    output logic busy,
    output logic error
);
    localparam int IDX_W  = $clog2(MAX_N+1);
    localparam int CALC_W = OUT_W + 3;

    typedef enum logic [2:0] {
        ST_IDLE,
        ST_LOAD,
        ST_SPLIT,
        ST_PREDICT,
        ST_UPDATE,
        ST_OUTPUT,
        ST_DONE
    } state_e;

    state_e state_q;

    logic [IDX_W-1:0] len_q;
    logic [IDX_W-1:0] low_len_q;
    logic [IDX_W-1:0] high_len_q;
    logic [IDX_W-1:0] load_idx_q;
    logic [IDX_W-1:0] split_idx_q;
    logic [IDX_W-1:0] pred_idx_q;
    logic [IDX_W-1:0] update_idx_q;
    logic [IDX_W-1:0] out_idx_q;

    logic signed [OUT_W-1:0] x_mem    [0:MAX_N-1];
    logic signed [OUT_W-1:0] low_mem  [0:MAX_N-1];
    logic signed [OUT_W-1:0] high_mem [0:MAX_N-1];

    function automatic logic signed [OUT_W-1:0] resize_to_out(input logic signed [CALC_W-1:0] value);
        resize_to_out = value[OUT_W-1:0];
    endfunction

    function automatic logic signed [CALC_W-1:0] sx(input logic signed [OUT_W-1:0] value);
        sx = {{(CALC_W-OUT_W){value[OUT_W-1]}}, value};
    endfunction

    assign in_ready = (state_q == ST_LOAD);
    assign busy     = (state_q != ST_IDLE) && (state_q != ST_DONE);
    assign done     = (state_q == ST_DONE);

    always_comb begin
        out_valid = 1'b0;
        out_data = '0;
        out_is_high = 1'b0;

        if (state_q == ST_OUTPUT) begin
            out_valid = 1'b1;
            if (out_idx_q < low_len_q) begin
                out_data = low_mem[out_idx_q];
                out_is_high = 1'b0;
            end else begin
                out_data = high_mem[out_idx_q - low_len_q];
                out_is_high = 1'b1;
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            len_q <= '0;
            low_len_q <= '0;
            high_len_q <= '0;
            load_idx_q <= '0;
            split_idx_q <= '0;
            pred_idx_q <= '0;
            update_idx_q <= '0;
            out_idx_q <= '0;
            error <= 1'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    error <= 1'b0;
                    load_idx_q <= '0;
                    split_idx_q <= '0;
                    pred_idx_q <= '0;
                    update_idx_q <= '0;
                    out_idx_q <= '0;
                    if (start) begin
                        if ((cfg_len == '0) || (cfg_len > MAX_N[IDX_W-1:0])) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            len_q <= cfg_len;
                            low_len_q <= (cfg_len + 1'b1) >> 1;
                            high_len_q <= cfg_len >> 1;
                            state_q <= ST_LOAD;
                        end
                    end
                end

                ST_LOAD: begin
                    if (in_valid && in_ready) begin
                        x_mem[load_idx_q] <= {{(OUT_W-IN_W){in_data[IN_W-1]}}, in_data};
                        if (load_idx_q == (len_q - 1'b1)) begin
                            load_idx_q <= '0;
                            state_q <= ST_SPLIT;
                        end else begin
                            load_idx_q <= load_idx_q + 1'b1;
                        end
                    end
                end

                ST_SPLIT: begin
                    low_mem[split_idx_q] <= x_mem[split_idx_q << 1];
                    if (split_idx_q < high_len_q) begin
                        high_mem[split_idx_q] <= x_mem[(split_idx_q << 1) + 1'b1];
                    end

                    if (split_idx_q == (low_len_q - 1'b1)) begin
                        split_idx_q <= '0;
                        if (high_len_q == '0) begin
                            state_q <= ST_OUTPUT;
                        end else begin
                            state_q <= ST_PREDICT;
                        end
                    end else begin
                        split_idx_q <= split_idx_q + 1'b1;
                    end
                end

                ST_PREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    logic signed [CALC_W-1:0] prediction;

                    s0 = sx(low_mem[pred_idx_q]);
                    if ((pred_idx_q + 1'b1) < low_len_q) begin
                        s1 = sx(low_mem[pred_idx_q + 1'b1]);
                    end else begin
                        s1 = sx(low_mem[low_len_q - 1'b1]);
                    end
                    d0 = sx(high_mem[pred_idx_q]);
                    prediction = (s0 + s1) >>> 1;
                    high_mem[pred_idx_q] <= resize_to_out(d0 - prediction);

                    if (pred_idx_q == (high_len_q - 1'b1)) begin
                        pred_idx_q <= '0;
                        state_q <= ST_UPDATE;
                    end else begin
                        pred_idx_q <= pred_idx_q + 1'b1;
                    end
                end

                ST_UPDATE: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] update;

                    s0 = sx(low_mem[update_idx_q]);
                    if (update_idx_q == '0) begin
                        d_left = sx(high_mem[0]);
                    end else begin
                        d_left = sx(high_mem[update_idx_q - 1'b1]);
                    end

                    if (update_idx_q < high_len_q) begin
                        d_right = sx(high_mem[update_idx_q]);
                    end else begin
                        d_right = sx(high_mem[high_len_q - 1'b1]);
                    end

                    update = (d_left + d_right + {{(CALC_W-3){1'b0}}, 3'sd2}) >>> 2;
                    low_mem[update_idx_q] <= resize_to_out(s0 + update);

                    if (update_idx_q == (low_len_q - 1'b1)) begin
                        update_idx_q <= '0;
                        state_q <= ST_OUTPUT;
                    end else begin
                        update_idx_q <= update_idx_q + 1'b1;
                    end
                end

                ST_OUTPUT: begin
                    if (out_valid && out_ready) begin
                        if (out_idx_q == (len_q - 1'b1)) begin
                            out_idx_q <= '0;
                            state_q <= ST_DONE;
                        end else begin
                            out_idx_q <= out_idx_q + 1'b1;
                        end
                    end
                end

                ST_DONE: begin
                    if (start) begin
                        error <= 1'b0;
                        load_idx_q <= '0;
                        split_idx_q <= '0;
                        pred_idx_q <= '0;
                        update_idx_q <= '0;
                        out_idx_q <= '0;
                        if ((cfg_len == '0) || (cfg_len > MAX_N[IDX_W-1:0])) begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end else begin
                            len_q <= cfg_len;
                            low_len_q <= (cfg_len + 1'b1) >> 1;
                            high_len_q <= cfg_len >> 1;
                            state_q <= ST_LOAD;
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
