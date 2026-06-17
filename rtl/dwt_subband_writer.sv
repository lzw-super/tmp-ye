module dwt_subband_writer #(
    parameter int DATA_W = 12,
    parameter int MAX_W  = 8,
    parameter int MAX_H  = 8
) (
    input  logic clk,
    input  logic rst_n,

    input  logic start,
    input  logic [$clog2(MAX_W+1)-1:0] low_w,
    input  logic [$clog2(MAX_W+1)-1:0] high_w,
    input  logic [$clog2(MAX_H+1)-1:0] low_h,
    input  logic [$clog2(MAX_H+1)-1:0] high_h,

    output logic [$clog2(MAX_W+1)-1:0] rd_x,
    output logic [$clog2(MAX_H+1)-1:0] rd_y,
    input  logic signed [DATA_W-1:0] ll_data,
    input  logic signed [DATA_W-1:0] lh_data,
    input  logic signed [DATA_W-1:0] hl_data,
    input  logic signed [DATA_W-1:0] hh_data,

    output logic out_valid,
    input  logic out_ready,
    output logic signed [DATA_W-1:0] out_data,
    output logic [1:0] out_band,
    output logic done_pulse
);
    localparam int X_W = $clog2(MAX_W+1);
    localparam int Y_W = $clog2(MAX_H+1);

    logic active_q;
    logic [1:0] band_q;
    logic [X_W-1:0] x_q;
    logic [Y_W-1:0] y_q;

    logic [X_W-1:0] band_w;
    logic [Y_W-1:0] band_h;
    logic last_x;
    logic last_y;

    always_comb begin
        unique case (band_q)
            2'd0: begin
                band_w = low_w;
                band_h = low_h;
                out_data = ll_data;
            end
            2'd1: begin
                band_w = low_w;
                band_h = high_h;
                out_data = lh_data;
            end
            2'd2: begin
                band_w = high_w;
                band_h = low_h;
                out_data = hl_data;
            end
            default: begin
                band_w = high_w;
                band_h = high_h;
                out_data = hh_data;
            end
        endcase
    end

    assign rd_x = x_q;
    assign rd_y = y_q;
    assign out_band = band_q;
    assign out_valid = active_q;
    assign last_x = (x_q == (band_w - 1'b1));
    assign last_y = (y_q == (band_h - 1'b1));

    task automatic move_to_next_band();
        begin
            x_q <= '0;
            y_q <= '0;
            unique case (band_q)
                2'd0: begin
                    if (high_h != '0) begin
                        band_q <= 2'd1;
                    end else if (high_w != '0) begin
                        band_q <= 2'd2;
                    end else begin
                        active_q <= 1'b0;
                        done_pulse <= 1'b1;
                    end
                end
                2'd1: begin
                    if (high_w != '0) begin
                        band_q <= 2'd2;
                    end else begin
                        active_q <= 1'b0;
                        done_pulse <= 1'b1;
                    end
                end
                2'd2: begin
                    if (high_h != '0) begin
                        band_q <= 2'd3;
                    end else begin
                        active_q <= 1'b0;
                        done_pulse <= 1'b1;
                    end
                end
                default: begin
                    active_q <= 1'b0;
                    done_pulse <= 1'b1;
                end
            endcase
        end
    endtask

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            active_q <= 1'b0;
            band_q <= 2'd0;
            x_q <= '0;
            y_q <= '0;
            done_pulse <= 1'b0;
        end else begin
            done_pulse <= 1'b0;

            if (start) begin
                active_q <= 1'b1;
                band_q <= 2'd0;
                x_q <= '0;
                y_q <= '0;
            end else if (active_q && out_valid && out_ready) begin
                if (last_x && last_y) begin
                    move_to_next_band();
                end else if (last_x) begin
                    x_q <= '0;
                    y_q <= y_q + 1'b1;
                end else begin
                    x_q <= x_q + 1'b1;
                end
            end
        end
    end
endmodule
