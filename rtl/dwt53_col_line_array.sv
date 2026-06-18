module dwt53_col_line_array #(
    parameter int DATA_W   = 12,
    parameter int MAX_COLS = 8,
    parameter int MAX_LEN  = 16
) (
    input  logic clk,
    input  logic rst_n,

    input  logic start,
    input  logic [$clog2(MAX_COLS+1)-1:0] cfg_cols,
    input  logic [$clog2(MAX_LEN+1)-1:0] cfg_length,
    input  logic [1:0] cfg_base_band,

    input  logic in_valid,
    output logic in_ready,
    input  logic signed [DATA_W-1:0] in_data,
    input  logic [$clog2(MAX_COLS+1)-1:0] in_col,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [DATA_W-1:0] out_data,
    output logic [1:0] out_band,
    output logic [$clog2(MAX_COLS+1)-1:0] out_x,
    output logic [$clog2(MAX_LEN+1)-1:0] out_y,

    output logic done,
    output logic busy,
    output logic error
);
    localparam int COL_W = $clog2(MAX_COLS+1);
    localparam int LEN_W = $clog2(MAX_LEN+1);

    typedef enum logic [1:0] {
        ST_IDLE,
        ST_RUN,
        ST_DONE
    } state_e;

    state_e state_q;

    logic [COL_W-1:0] cols_q;
    logic [LEN_W-1:0] length_q;
    logic [1:0] base_band_q;

    logic [MAX_COLS-1:0] col_start;
    logic [MAX_COLS-1:0] col_in_valid;
    logic [MAX_COLS-1:0] col_in_ready;
    logic [MAX_COLS-1:0] col_out_valid;
    logic [MAX_COLS-1:0] col_out_ready;
    logic [MAX_COLS-1:0] col_out_is_high;
    logic [MAX_COLS-1:0] col_done;
    logic [MAX_COLS-1:0] col_busy;
    logic [MAX_COLS-1:0] col_error;
    logic signed [DATA_W-1:0] col_out_data [0:MAX_COLS-1];
    logic [LEN_W-1:0] col_out_index [0:MAX_COLS-1];

    logic selected_valid;
    logic [COL_W-1:0] selected_col;
    logic selected_is_high;
    logic [LEN_W-1:0] selected_index;
    logic all_done;
    logic start_ok;
    logic signed [DATA_W-1:0] out_data_mux;
    logic [1:0] out_band_mux;
    logic [COL_W-1:0] out_x_mux;
    logic [LEN_W-1:0] out_y_mux;

    assign start_ok = ((state_q == ST_IDLE) || (state_q == ST_DONE)) &&
                      start &&
                      (cfg_cols != '0) &&
                      (cfg_cols <= MAX_COLS[COL_W-1:0]) &&
                      (cfg_length != '0) &&
                      (cfg_length <= MAX_LEN[LEN_W-1:0]) &&
                      ((cfg_base_band == 2'd0) || (cfg_base_band == 2'd2));

    genvar g;
    generate
        for (g = 0; g < MAX_COLS; g++) begin : gen_col
            localparam logic [COL_W-1:0] COL_ID = g[COL_W-1:0];

            assign col_start[g] = start_ok && (COL_ID < cfg_cols);
            assign col_in_valid[g] = (state_q == ST_RUN) &&
                                     in_valid &&
                                     (in_col == COL_ID) &&
                                     (COL_ID < cols_q);

            dwt53_col_line_buffer #(
                .IN_W(DATA_W),
                .OUT_W(DATA_W),
                .MAX_LEN(MAX_LEN)
            ) u_col (
                .clk(clk),
                .rst_n(rst_n),
                .start(col_start[g]),
                .cfg_length(cfg_length),
                .in_valid(col_in_valid[g]),
                .in_ready(col_in_ready[g]),
                .in_data(in_data),
                .out_valid(col_out_valid[g]),
                .out_ready(col_out_ready[g]),
                .out_data(col_out_data[g]),
                .out_is_high(col_out_is_high[g]),
                .out_index(col_out_index[g]),
                .done(col_done[g]),
                .busy(col_busy[g]),
                .error(col_error[g])
            );
        end
    endgenerate

    always_comb begin
        in_ready = 1'b0;
        if (state_q == ST_RUN) begin
            for (int unsigned i = 0; i < MAX_COLS; i++) begin
                if ((in_col == i[COL_W-1:0]) && (i[COL_W-1:0] < cols_q)) begin
                    in_ready = col_in_ready[i];
                end
            end
        end
    end

    always_comb begin
        selected_valid = 1'b0;
        selected_col = '0;
        selected_is_high = 1'b1;
        selected_index = '1;
        for (int unsigned i = 0; i < MAX_COLS; i++) begin
            if ((i[COL_W-1:0] < cols_q) && col_out_valid[i]) begin
                if (!selected_valid ||
                    (col_out_is_high[i] < selected_is_high) ||
                    ((col_out_is_high[i] == selected_is_high) &&
                     (col_out_index[i] < selected_index)) ||
                    ((col_out_is_high[i] == selected_is_high) &&
                     (col_out_index[i] == selected_index) &&
                     (i[COL_W-1:0] < selected_col))) begin
                    selected_valid = 1'b1;
                    selected_col = i[COL_W-1:0];
                    selected_is_high = col_out_is_high[i];
                    selected_index = col_out_index[i];
                end
            end
        end
    end

    always_comb begin
        for (int unsigned i = 0; i < MAX_COLS; i++) begin
            col_out_ready[i] = selected_valid &&
                               out_ready &&
                               (selected_col == i[COL_W-1:0]);
        end
    end

    always_comb begin
        all_done = 1'b1;
        if (state_q != ST_RUN) begin
            all_done = 1'b0;
        end else begin
            for (int unsigned i = 0; i < MAX_COLS; i++) begin
                if ((i[COL_W-1:0] < cols_q) && !col_done[i]) begin
                    all_done = 1'b0;
                end
            end
        end
    end

    always_comb begin
        out_data_mux = '0;
        out_band_mux = '0;
        out_x_mux = '0;
        out_y_mux = '0;
        if (selected_valid) begin
            out_data_mux = col_out_data[selected_col];
            out_band_mux = base_band_q + {1'b0, col_out_is_high[selected_col]};
            out_x_mux = selected_col;
            out_y_mux = col_out_index[selected_col];
        end
    end

    assign out_valid = selected_valid;
    assign out_data = out_data_mux;
    assign out_band = out_band_mux;
    assign out_x = out_x_mux;
    assign out_y = out_y_mux;
    assign busy = (state_q == ST_RUN);
    assign done = (state_q == ST_DONE);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q <= ST_IDLE;
            cols_q <= '0;
            length_q <= '0;
            base_band_q <= '0;
            error <= 1'b0;
        end else begin
            case (state_q)
                ST_IDLE: begin
                    error <= 1'b0;
                    if (start) begin
                        if (start_ok) begin
                            cols_q <= cfg_cols;
                            length_q <= cfg_length;
                            base_band_q <= cfg_base_band;
                            state_q <= ST_RUN;
                        end else begin
                            error <= 1'b1;
                            state_q <= ST_DONE;
                        end
                    end
                end

                ST_RUN: begin
                    if (|col_error) begin
                        error <= 1'b1;
                        state_q <= ST_DONE;
                    end else if (all_done) begin
                        state_q <= ST_DONE;
                    end
                end

                ST_DONE: begin
                    if (start) begin
                        error <= 1'b0;
                        if (start_ok) begin
                            cols_q <= cfg_cols;
                            length_q <= cfg_length;
                            base_band_q <= cfg_base_band;
                            state_q <= ST_RUN;
                        end else begin
                            error <= 1'b1;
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
