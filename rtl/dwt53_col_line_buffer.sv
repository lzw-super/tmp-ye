module dwt53_col_line_buffer #(
    parameter int IN_W    = 12,
    parameter int OUT_W   = 12,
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
    localparam int IDX_W  = $clog2(MAX_LEN+1);
    localparam int CALC_W = OUT_W + 3;
    localparam logic signed [CALC_W-1:0] UPDATE_BIAS = $signed({{(CALC_W-3){1'b0}}, 3'd2});

    typedef enum logic [1:0] {
        ST_IDLE,
        ST_RUN,
        ST_DONE
    } state_e;

    state_e state_q;

    logic [IDX_W-1:0] length_q;
    logic [IDX_W-1:0] row_q;

    logic signed [OUT_W-1:0] open_low_q;
    logic [IDX_W-1:0] open_low_idx_q;
    logic have_open_low_q;

    logic signed [OUT_W-1:0] raw_high_q;
    logic have_raw_high_q;

    logic signed [OUT_W-1:0] prev_high_q;
    logic have_prev_high_q;

    logic [1:0] queue_count_q;
    logic done_after_queue_q;
    logic signed [OUT_W-1:0] queue_data_q [0:2];
    logic queue_is_high_q [0:2];
    logic [IDX_W-1:0] queue_index_q [0:2];

    function automatic logic signed [CALC_W-1:0] sx(input logic signed [OUT_W-1:0] value);
        sx = $signed({{(CALC_W-OUT_W){value[OUT_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] sx_in(input logic signed [IN_W-1:0] value);
        sx_in = $signed({{(OUT_W-IN_W){value[IN_W-1]}}, value});
    endfunction

    function automatic logic signed [OUT_W-1:0] resize_to_out(input logic signed [CALC_W-1:0] value);
        resize_to_out = value;
    endfunction

    function automatic logic signed [OUT_W-1:0] predict_high(
        input logic signed [OUT_W-1:0] raw_high,
        input logic signed [OUT_W-1:0] left_low,
        input logic signed [OUT_W-1:0] right_low
    );
        predict_high = resize_to_out(sx(raw_high) - ((sx(left_low) + sx(right_low)) >>> 1));
    endfunction

    function automatic logic signed [OUT_W-1:0] update_low(
        input logic signed [OUT_W-1:0] low_sample,
        input logic signed [OUT_W-1:0] left_high,
        input logic signed [OUT_W-1:0] right_high
    );
        update_low = resize_to_out(sx(low_sample) + ((sx(left_high) + sx(right_high) + UPDATE_BIAS) >>> 2));
    endfunction

    assign in_ready = (state_q == ST_RUN) && (queue_count_q == 2'd0);
    assign out_valid = (queue_count_q != 2'd0);
    assign out_data = queue_data_q[0];
    assign out_is_high = queue_is_high_q[0];
    assign out_index = queue_index_q[0];
    assign busy = (state_q == ST_RUN);
    assign done = (state_q == ST_DONE);

    task automatic clear_datapath();
        begin
            length_q <= '0;
            row_q <= '0;
            open_low_q <= '0;
            open_low_idx_q <= '0;
            have_open_low_q <= 1'b0;
            raw_high_q <= '0;
            have_raw_high_q <= 1'b0;
            prev_high_q <= '0;
            have_prev_high_q <= 1'b0;
            queue_count_q <= 2'd0;
            done_after_queue_q <= 1'b0;
            for (int i = 0; i < 3; i++) begin
                queue_data_q[i] <= '0;
                queue_is_high_q[i] <= 1'b0;
                queue_index_q[i] <= '0;
            end
        end
    endtask

    task automatic start_run();
        begin
            clear_datapath();
            length_q <= cfg_length;
            state_q <= ST_RUN;
        end
    endtask

    task automatic enqueue_one(
        input logic signed [OUT_W-1:0] data0,
        input logic is_high0,
        input logic [IDX_W-1:0] index0,
        input logic done_after
    );
        begin
            queue_data_q[0] <= data0;
            queue_is_high_q[0] <= is_high0;
            queue_index_q[0] <= index0;
            queue_count_q <= 2'd1;
            done_after_queue_q <= done_after;
        end
    endtask

    task automatic enqueue_two(
        input logic signed [OUT_W-1:0] data0,
        input logic is_high0,
        input logic [IDX_W-1:0] index0,
        input logic signed [OUT_W-1:0] data1,
        input logic is_high1,
        input logic [IDX_W-1:0] index1,
        input logic done_after
    );
        begin
            queue_data_q[0] <= data0;
            queue_is_high_q[0] <= is_high0;
            queue_index_q[0] <= index0;
            queue_data_q[1] <= data1;
            queue_is_high_q[1] <= is_high1;
            queue_index_q[1] <= index1;
            queue_count_q <= 2'd2;
            done_after_queue_q <= done_after;
        end
    endtask

    task automatic enqueue_three(
        input logic signed [OUT_W-1:0] data0,
        input logic is_high0,
        input logic [IDX_W-1:0] index0,
        input logic signed [OUT_W-1:0] data1,
        input logic is_high1,
        input logic [IDX_W-1:0] index1,
        input logic signed [OUT_W-1:0] data2,
        input logic is_high2,
        input logic [IDX_W-1:0] index2,
        input logic done_after
    );
        begin
            queue_data_q[0] <= data0;
            queue_is_high_q[0] <= is_high0;
            queue_index_q[0] <= index0;
            queue_data_q[1] <= data1;
            queue_is_high_q[1] <= is_high1;
            queue_index_q[1] <= index1;
            queue_data_q[2] <= data2;
            queue_is_high_q[2] <= is_high2;
            queue_index_q[2] <= index2;
            queue_count_q <= 2'd3;
            done_after_queue_q <= done_after;
        end
    endtask

    task automatic consume_output();
        begin
            if (queue_count_q > 2'd1) begin
                queue_data_q[0] <= queue_data_q[1];
                queue_is_high_q[0] <= queue_is_high_q[1];
                queue_index_q[0] <= queue_index_q[1];
                queue_data_q[1] <= queue_data_q[2];
                queue_is_high_q[1] <= queue_is_high_q[2];
                queue_index_q[1] <= queue_index_q[2];
                queue_count_q <= queue_count_q - 2'd1;
            end else begin
                queue_count_q <= 2'd0;
                if (done_after_queue_q) begin
                    state_q <= ST_DONE;
                end
                done_after_queue_q <= 1'b0;
            end
        end
    endtask

    task automatic accept_sample();
        logic signed [OUT_W-1:0] sample;
        logic signed [OUT_W-1:0] pred_high;
        logic signed [OUT_W-1:0] low_update;
        logic signed [OUT_W-1:0] tail_low_update;
        logic [IDX_W-1:0] current_low_idx;
        logic [IDX_W-1:0] current_high_idx;
        logic is_last;
        begin
            sample = sx_in(in_data);
            current_low_idx = row_q >> 1;
            current_high_idx = row_q >> 1;
            is_last = (row_q == (length_q - 1'b1));

            if (row_q[0] == 1'b0) begin
                if (!have_open_low_q) begin
                    open_low_q <= sample;
                    open_low_idx_q <= current_low_idx;
                    have_open_low_q <= 1'b1;
                    if (is_last) begin
                        enqueue_one(sample, 1'b0, current_low_idx, 1'b1);
                    end
                end else begin
                    pred_high = predict_high(raw_high_q, open_low_q, sample);
                    low_update = update_low(open_low_q,
                                            have_prev_high_q ? prev_high_q : pred_high,
                                            pred_high);
                    tail_low_update = update_low(sample, pred_high, pred_high);

                    open_low_q <= sample;
                    open_low_idx_q <= current_low_idx;
                    have_raw_high_q <= 1'b0;
                    prev_high_q <= pred_high;
                    have_prev_high_q <= 1'b1;

                    if (is_last) begin
                        enqueue_three(low_update, 1'b0, open_low_idx_q,
                                      pred_high, 1'b1, current_low_idx - 1'b1,
                                      tail_low_update, 1'b0, current_low_idx,
                                      1'b1);
                    end else begin
                        enqueue_two(low_update, 1'b0, open_low_idx_q,
                                    pred_high, 1'b1, current_low_idx - 1'b1,
                                    1'b0);
                    end
                end
            end else begin
                if (is_last) begin
                    pred_high = predict_high(sample, open_low_q, open_low_q);
                    low_update = update_low(open_low_q,
                                            have_prev_high_q ? prev_high_q : pred_high,
                                            pred_high);
                    prev_high_q <= pred_high;
                    have_prev_high_q <= 1'b1;
                    have_raw_high_q <= 1'b0;
                    enqueue_two(low_update, 1'b0, open_low_idx_q,
                                pred_high, 1'b1, current_high_idx,
                                1'b1);
                end else begin
                    raw_high_q <= sample;
                    have_raw_high_q <= 1'b1;
                end
            end

            row_q <= row_q + 1'b1;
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

                ST_RUN: begin
                    if (out_valid && out_ready) begin
                        consume_output();
                    end else if (in_valid && in_ready) begin
                        accept_sample();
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
