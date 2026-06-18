module dwt97_col_line_array_syn_top (
    input  logic clk,
    input  logic rst_n,
    input  logic start,
    input  logic [1:0] cfg_cols,
    input  logic [3:0] cfg_length,
    input  logic [1:0] cfg_base_band,
    input  logic in_valid,
    output logic in_ready,
    input  logic signed [15:0] in_data,
    input  logic [1:0] in_col,
    output logic out_valid,
    input  logic out_ready,
    output logic signed [15:0] out_data,
    output logic [1:0] out_band,
    output logic [1:0] out_x,
    output logic [3:0] out_y,
    output logic done,
    output logic busy,
    output logic error
);
    dwt97_col_line_array #(
        .DATA_W(16),
        .MAX_COLS(3),
        .MAX_LEN(8)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .start(start),
        .cfg_cols(cfg_cols),
        .cfg_length(cfg_length),
        .cfg_base_band(cfg_base_band),
        .in_valid(in_valid),
        .in_ready(in_ready),
        .in_data(in_data),
        .in_col(in_col),
        .out_valid(out_valid),
        .out_ready(out_ready),
        .out_data(out_data),
        .out_band(out_band),
        .out_x(out_x),
        .out_y(out_y),
        .done(done),
        .busy(busy),
        .error(error)
    );
endmodule
