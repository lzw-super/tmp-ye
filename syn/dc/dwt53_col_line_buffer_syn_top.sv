module dwt53_col_line_buffer_syn_top (
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [3:0] cfg_length,
    input  logic in_valid,
    output logic in_ready,
    input  logic signed [11:0] in_data,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [11:0] out_data,
    output logic out_is_high,
    output logic [3:0] out_index,
    output logic done,
    output logic busy,
    output logic error
);
    dwt53_col_line_buffer #(
        .IN_W(12),
        .OUT_W(12),
        .MAX_LEN(8)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_length(cfg_length),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_is_high(out_is_high),
        .out_index(out_index),
        .done(done),
        .busy(busy),
        .error(error)
    );
endmodule
