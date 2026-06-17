module dwt_frame_mem #(
    parameter int DATA_W = 12,
    parameter int MAX_W  = 8,
    parameter int MAX_H  = 8,
    parameter int BANKS  = 7
) (
    input  logic clk,

    input  logic wr_en,
    input  logic [$clog2(BANKS)-1:0] wr_bank,
    input  logic [$clog2(MAX_W+1)-1:0] wr_x,
    input  logic [$clog2(MAX_H+1)-1:0] wr_y,
    input  logic signed [DATA_W-1:0] wr_data,

    input  logic [$clog2(BANKS)-1:0] rd_bank,
    input  logic [$clog2(MAX_W+1)-1:0] rd_x,
    input  logic [$clog2(MAX_H+1)-1:0] rd_y,
    output logic signed [DATA_W-1:0] rd_data
);
    logic signed [DATA_W-1:0] mem [0:BANKS-1][0:MAX_H-1][0:MAX_W-1];

    assign rd_data = mem[rd_bank][rd_y][rd_x];

    always_ff @(posedge clk) begin
        if (wr_en) begin
            mem[wr_bank][wr_y][wr_x] <= wr_data;
        end
    end
endmodule
