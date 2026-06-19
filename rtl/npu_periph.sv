// =============================================================================
// npu_periph.sv  —  the systolic NPU wrapped as a memory-mapped accelerator
// -----------------------------------------------------------------------------
// Register map (byte offsets within the peripheral):
//   0x00..0x0C  A[0][0] A[0][1] A[1][0] A[1][1]   (write operands)
//   0x10..0x1C  B[0][0] B[0][1] B[1][0] B[1][1]   (write operands)
//   0x20        CONTROL : write bit0=1 -> start a multiply
//   0x24        STATUS  : read  bit0   -> done
//   0x30..0x3C  C[0][0] C[0][1] C[1][0] C[1][1]   (read results)
//
// On start it clears the array, streams the stored operands in with the correct
// systolic skew, then raises `done`. The CPU polls STATUS and reads the result.
// Fixed for a 2x2 array (the register map is size-specific).
// =============================================================================
`default_nettype none

module npu_periph #(parameter int N = 2, parameter int DATA_W = 8, parameter int ACC_W = 32) (
    input  wire        clk, rst_n,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    input  wire        we,
    output reg  [31:0] rdata
);
    logic [DATA_W-1:0] A_reg [0:1][0:1];
    logic [DATA_W-1:0] B_reg [0:1][0:1];

    typedef enum logic [1:0] {IDLE, CLR, RUN, DONE} st_t;
    st_t  state;
    logic [5:0] t;
    logic done, arr_clr;

    // operands fed to the array this cycle (skewed)
    logic [DATA_W-1:0] a0, a1, b0, b1;
    wire  [N*DATA_W-1:0] a_left = {a1, a0};
    wire  [N*DATA_W-1:0] b_top  = {b1, b0};
    wire  [N*N*ACC_W-1:0] c_flat;

    systolic_mm #(.N(N), .DATA_W(DATA_W), .ACC_W(ACC_W)) u_arr (
        .clk, .rst_n, .clr(arr_clr), .a_left, .b_top, .c_flat);

    // helper nets (avoid procedural part-selects of wdata)
    wire [DATA_W-1:0] wbyte = wdata[DATA_W-1:0];
    wire              wd0   = wdata[0];
    wire [7:0]        off   = addr[7:0];

    // result slices as nets
    wire [ACC_W-1:0] c00 = c_flat[0*ACC_W +: ACC_W];
    wire [ACC_W-1:0] c01 = c_flat[1*ACC_W +: ACC_W];
    wire [ACC_W-1:0] c10 = c_flat[2*ACC_W +: ACC_W];
    wire [ACC_W-1:0] c11 = c_flat[3*ACC_W +: ACC_W];

    // ---- skewed operand feed (combinational, active during RUN) ----
    always_comb begin
        a0 = '0; a1 = '0; b0 = '0; b1 = '0;
        if (state == RUN) begin
            if (t == 0) a0 = A_reg[0][0]; else if (t == 1) a0 = A_reg[0][1];
            if (t == 1) a1 = A_reg[1][0]; else if (t == 2) a1 = A_reg[1][1];
            if (t == 0) b0 = B_reg[0][0]; else if (t == 1) b0 = B_reg[1][0];
            if (t == 1) b1 = B_reg[0][1]; else if (t == 2) b1 = B_reg[1][1];
        end
    end

    // ---- control FSM + operand register writes ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE; t <= 0; done <= 0; arr_clr <= 0;
        end else begin
            arr_clr <= 1'b0;
            case (state)
                IDLE: begin
                    if (we) begin
                        case (off)
                            8'h00: A_reg[0][0] <= wbyte;
                            8'h04: A_reg[0][1] <= wbyte;
                            8'h08: A_reg[1][0] <= wbyte;
                            8'h0C: A_reg[1][1] <= wbyte;
                            8'h10: B_reg[0][0] <= wbyte;
                            8'h14: B_reg[0][1] <= wbyte;
                            8'h18: B_reg[1][0] <= wbyte;
                            8'h1C: B_reg[1][1] <= wbyte;
                            8'h20: if (wd0) begin state <= CLR; arr_clr <= 1'b1; done <= 1'b0; t <= 0; end
                            default: ;
                        endcase
                    end
                end
                CLR:  begin state <= RUN; t <= 0; end
                RUN:  begin
                    t <= t + 1'b1;
                    if (t >= 6) begin state <= DONE; done <= 1'b1; end
                end
                DONE: begin
                    done <= 1'b1;
                    if (we && off == 8'h20 && wd0) begin state <= CLR; arr_clr <= 1'b1; done <= 1'b0; t <= 0; end
                end
            endcase
        end
    end

    // ---- read mux (combinational) ----
    always_comb begin
        case (off)
            8'h24: rdata = {31'b0, done};
            8'h30: rdata = c00;
            8'h34: rdata = c01;
            8'h38: rdata = c10;
            8'h3C: rdata = c11;
            default: rdata = 32'h0;
        endcase
    end
endmodule

`default_nettype wire
