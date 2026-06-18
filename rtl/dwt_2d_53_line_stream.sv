module dwt_2d_53_line_stream #(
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
        ST_START_ARRAYS,
        ST_LOAD_ROW,
        ST_ROW_SPLIT,
        ST_ROW_PREDICT,
        ST_ROW_UPDATE,
        ST_FEED_LOW,
        ST_FEED_HIGH,
        ST_DRAIN,
        ST_DONE
    } state_e;

    state_e state_q;

    logic [X_W-1:0] width_q;
    logic [Y_W-1:0] height_q;
    logic [X_W-1:0] low_w_q;
    logic [X_W-1:0] high_w_q;
    logic [X_W-1:0] x_q;
    logic [Y_W-1:0] y_q;

    logic signed [OUT_W-1:0] row_in_mem [0:MAX_W-1];
    logic signed [OUT_W-1:0] row_l_cur [0:MAX_W-1];
    logic signed [OUT_W-1:0] row_h_cur [0:MAX_W-1];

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
        resize_to_out = value;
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

    dwt53_col_line_array #(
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

    dwt53_col_line_array #(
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

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            width_q <= '0;
            height_q <= '0;
            low_w_q <= '0;
            high_w_q <= '0;
            x_q <= '0;
            y_q <= '0;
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
                        if (high_w_q == '0) begin
                            state_q <= ST_FEED_LOW;
                        end else begin
                            state_q <= ST_ROW_PREDICT;
                        end
                    end else begin
                        x_q <= x_q + 1'b1;
                    end
                end

                ST_ROW_PREDICT: begin
                    logic signed [CALC_W-1:0] s0;
                    logic signed [CALC_W-1:0] s1;
                    logic signed [CALC_W-1:0] d0;
                    s0 = sx(row_l_cur[x_q]);
                    s1 = (x_q + 1'b1 < low_w_q) ? sx(row_l_cur[x_q + 1'b1]) : sx(row_l_cur[low_w_q - 1'b1]);
                    d0 = sx(row_h_cur[x_q]);
                    row_h_cur[x_q] <= resize_to_out(d0 - ((s0 + s1) >>> 1));
                    if (x_q == (high_w_q - 1'b1)) begin
                        x_q <= '0;
                        state_q <= ST_ROW_UPDATE;
                    end else begin
                        x_q <= x_q + 1'b1;
                    end
                end

                ST_ROW_UPDATE: begin
                    logic signed [CALC_W-1:0] d_left;
                    logic signed [CALC_W-1:0] d_right;
                    logic signed [CALC_W-1:0] s0;
                    s0 = sx(row_l_cur[x_q]);
                    d_left = (x_q == '0) ? sx(row_h_cur[0]) : sx(row_h_cur[x_q - 1'b1]);
                    d_right = (x_q < high_w_q) ? sx(row_h_cur[x_q]) : sx(row_h_cur[high_w_q - 1'b1]);
                    row_l_cur[x_q] <= resize_to_out(s0 + ((d_left + d_right + UPDATE_BIAS) >>> 2));
                    if (x_q == (low_w_q - 1'b1)) begin
                        x_q <= '0;
                        state_q <= ST_FEED_LOW;
                    end else begin
                        x_q <= x_q + 1'b1;
                    end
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
