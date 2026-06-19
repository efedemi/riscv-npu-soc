// =============================================================================
// systolic_mm.sv  —  N x N output-stationary systolic matrix-multiply array
// (from the systolic-matmul project; reused here as the SoC's NPU datapath)
// =============================================================================
`default_nettype none

module pe #(parameter int DATA_W = 8, parameter int ACC_W = 32) (
    input  wire                      clk, rst_n, clr,
    input  wire signed [DATA_W-1:0]  a_in, b_in,
    output reg  signed [DATA_W-1:0]  a_out, b_out,
    output reg  signed [ACC_W-1:0]   acc
);
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)   begin a_out<=0; b_out<=0; acc<=0; end
        else if (clr) begin a_out<=0; b_out<=0; acc<=0; end
        else begin acc <= acc + a_in*b_in; a_out <= a_in; b_out <= b_in; end
    end
endmodule

module systolic_mm #(parameter int N = 2, parameter int DATA_W = 8, parameter int ACC_W = 32) (
    input  wire                  clk, rst_n, clr,
    input  wire [N*DATA_W-1:0]   a_left,
    input  wire [N*DATA_W-1:0]   b_top,
    output wire [N*N*ACC_W-1:0]  c_flat
);
    wire signed [DATA_W-1:0] aw [0:N-1][0:N];
    wire signed [DATA_W-1:0] bw [0:N][0:N-1];
    wire signed [ACC_W-1:0]  cw [0:N-1][0:N-1];
    genvar i, j;
    generate
        for (i=0;i<N;i=i+1) begin: g_arow
            assign aw[i][0] = a_left[i*DATA_W +: DATA_W];
        end
        for (j=0;j<N;j=j+1) begin: g_bcol
            assign bw[0][j] = b_top[j*DATA_W +: DATA_W];
        end
        for (i=0;i<N;i=i+1) begin: g_row
            for (j=0;j<N;j=j+1) begin: g_col
                pe #(.DATA_W(DATA_W), .ACC_W(ACC_W)) u_pe (
                    .clk, .rst_n, .clr,
                    .a_in(aw[i][j]), .b_in(bw[i][j]),
                    .a_out(aw[i][j+1]), .b_out(bw[i+1][j]), .acc(cw[i][j]));
                assign c_flat[(i*N+j)*ACC_W +: ACC_W] = cw[i][j];
            end
        end
    endgenerate
endmodule

`default_nettype wire
