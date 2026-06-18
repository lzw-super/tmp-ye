module dwt_2d_53_line_stream_syn_top (
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [2:0] cfg_width,
    input  logic [1:0] cfg_height,
    input  logic in_valid,
    output logic in_ready,
    input  logic signed [11:0] in_data,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [11:0] out_data,
    output logic [1:0] out_band,
    output logic done,
    output logic busy,
    output logic error
);
    dwt_2d_53_line_stream #(
        .IN_W(12),
        .OUT_W(12),
        .MAX_W(5),
        .MAX_H(3)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_width(cfg_width),
        .cfg_height(cfg_height),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band),
        .done(done),
        .busy(busy),
        .error(error)
    );
endmodule
