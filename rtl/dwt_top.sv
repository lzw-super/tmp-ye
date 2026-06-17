module dwt_top #(
    parameter int IN_W   = 8,
    parameter int WORK_W = 12,
    parameter int MAX_W  = 17,
    parameter int MAX_H  = 15
) (
    input  logic clk,
    input  logic rst_n,

    input  logic cfg_start,
    input  logic [$clog2(MAX_W+1)-1:0] cfg_width,
    input  logic [$clog2(MAX_H+1)-1:0] cfg_height,
    output logic status_busy,
    output logic status_done,
    output logic status_error,

    input  logic in_valid,
    output logic in_ready,
    input  logic [IN_W-1:0] in_data,
    input  logic in_sof,
    input  logic in_eol,
    input  logic in_eof,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [WORK_W-1:0] out_data,
    output logic [1:0] out_band
);
    localparam int X_W = $clog2(MAX_W+1);
    localparam int Y_W = $clog2(MAX_H+1);

    logic frame_start_q;
    logic [X_W-1:0] width_q;
    logic [Y_W-1:0] height_q;
    logic [X_W-1:0] load_x_q;
    logic [Y_W-1:0] load_y_q;
    logic cfg_error_q;
    logic stream_error_q;
    logic busy_start_error_q;

    logic frame_in_valid;
    logic frame_in_ready;
    logic signed [WORK_W-1:0] frame_in_data;
    logic frame_out_valid;
    logic frame_out_ready;
    logic signed [WORK_W-1:0] frame_out_data;
    logic [1:0] frame_out_band;
    logic frame_done;
    logic frame_busy;
    logic frame_error;

    logic input_fire;
    logic expect_sof;
    logic expect_eol;
    logic expect_eof;
    logic error_active;

    generate
        if (WORK_W > IN_W) begin : gen_input_zero_extend
            assign frame_in_data = $signed({{(WORK_W-IN_W){1'b0}}, in_data});
        end else begin : gen_input_truncate
            assign frame_in_data = $signed(in_data[WORK_W-1:0]);
        end
    endgenerate

    assign input_fire = in_valid && in_ready;
    assign expect_sof = (load_x_q == '0) && (load_y_q == '0);
    assign expect_eol = (load_x_q == (width_q - 1'b1));
    assign expect_eof = expect_eol && (load_y_q == (height_q - 1'b1));

    assign error_active = cfg_error_q | stream_error_q | busy_start_error_q | frame_error;

    assign frame_in_valid = in_valid && !cfg_error_q;
    assign in_ready = frame_in_ready && !cfg_error_q;

    assign frame_out_ready = out_ready || error_active;
    assign out_valid = frame_out_valid && !error_active;
    assign out_data = frame_out_data;
    assign out_band = frame_out_band;

    assign status_busy = frame_busy;
    assign status_done = cfg_error_q || frame_done;
    assign status_error = error_active;

    dwt_2d_frame #(
        .IN_W(WORK_W),
        .OUT_W(WORK_W),
        .MAX_W(MAX_W),
        .MAX_H(MAX_H)
    ) u_frame (
        .clk(clk),
        .rst_n(rst_n),
        .start(frame_start_q),
        .cfg_width(width_q),
        .cfg_height(height_q),
        .in_valid(frame_in_valid),
        .in_ready(frame_in_ready),
        .in_data(frame_in_data),
        .out_valid(frame_out_valid),
        .out_ready(frame_out_ready),
        .out_data(frame_out_data),
        .out_band(frame_out_band),
        .done(frame_done),
        .busy(frame_busy),
        .error(frame_error)
    );

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            frame_start_q <= 1'b0;
            width_q <= '0;
            height_q <= '0;
            load_x_q <= '0;
            load_y_q <= '0;
            cfg_error_q <= 1'b0;
            stream_error_q <= 1'b0;
            busy_start_error_q <= 1'b0;
        end else begin
            frame_start_q <= 1'b0;

            if (cfg_start) begin
                if (frame_busy) begin
                    busy_start_error_q <= 1'b1;
                end else begin
                    width_q <= cfg_width;
                    height_q <= cfg_height;
                    load_x_q <= '0;
                    load_y_q <= '0;
                    stream_error_q <= 1'b0;
                    busy_start_error_q <= 1'b0;

                    if ((cfg_width == '0) || (cfg_height == '0) ||
                        (cfg_width > MAX_W[X_W-1:0]) || (cfg_height > MAX_H[Y_W-1:0])) begin
                        cfg_error_q <= 1'b1;
                    end else begin
                        cfg_error_q <= 1'b0;
                        frame_start_q <= 1'b1;
                    end
                end
            end

            if (input_fire) begin
                if ((in_sof != expect_sof) || (in_eol != expect_eol) || (in_eof != expect_eof)) begin
                    stream_error_q <= 1'b1;
                end

                if (expect_eol) begin
                    load_x_q <= '0;
                    if (!expect_eof) begin
                        load_y_q <= load_y_q + 1'b1;
                    end
                end else begin
                    load_x_q <= load_x_q + 1'b1;
                end
            end
        end
    end
endmodule
