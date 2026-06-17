module dwt_top_syn_top (
    input  logic clk,
    input  logic rst_n,
    input  logic cfg_start,
    input  logic [4:0] cfg_width,
    input  logic [3:0] cfg_height,
    output logic status_busy,
    output logic status_done,
    output logic status_error,
    input  logic in_valid,
    output logic in_ready,
    input  logic [7:0] in_data,
    input  logic in_sof,
    input  logic in_eol,
    input  logic in_eof,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [11:0] out_data,
    output logic [1:0] out_band
);
    dwt_top #(
        .IN_W(8),
        .WORK_W(12),
        .MAX_W(17),
        .MAX_H(15)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .cfg_start(cfg_start),
        .cfg_width(cfg_width),
        .cfg_height(cfg_height),
        .status_busy(status_busy),
        .status_done(status_done),
        .status_error(status_error),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_sof(in_sof),
        .in_eol(in_eol),
        .in_eof(in_eof),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band)
    );
endmodule
