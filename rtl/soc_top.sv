// =============================================================================
// soc_top.sv  —  the SoC: RV32I CPU + boot ROM (firmware) + RAM + NPU accelerator
// -----------------------------------------------------------------------------
// The CPU's data bus is address-decoded: addresses with bit[31]=1 go to the
// memory-mapped NPU (base 0x8000_0000); everything else is RAM. The firmware in
// the boot ROM drives the whole show.
// =============================================================================
`default_nettype none

// -------- boot ROM: holds the assembled firmware (see firmware/firmware.s) --------
module imem (input wire [31:0] addr, output wire [31:0] rdata);
    logic [31:0] mem [0:255];
    integer i;
    initial begin
        for (i=0;i<256;i=i+1) mem[i] = 32'h00000013; // NOP fill
        mem[ 0]=32'h800000b7; mem[ 1]=32'h00100113; mem[ 2]=32'h0020a023;
        mem[ 3]=32'h00200113; mem[ 4]=32'h0020a223; mem[ 5]=32'h00300113;
        mem[ 6]=32'h0020a423; mem[ 7]=32'h00400113; mem[ 8]=32'h0020a623;
        mem[ 9]=32'h00500113; mem[10]=32'h0020a823; mem[11]=32'h00600113;
        mem[12]=32'h0020aa23; mem[13]=32'h00700113; mem[14]=32'h0020ac23;
        mem[15]=32'h00800113; mem[16]=32'h0020ae23; mem[17]=32'h00100113;
        mem[18]=32'h0220a023; mem[19]=32'h0240a183; mem[20]=32'hfe018ee3;
        mem[21]=32'h0300a203; mem[22]=32'h00402023; mem[23]=32'h0340a203;
        mem[24]=32'h00402223; mem[25]=32'h0380a203; mem[26]=32'h00402423;
        mem[27]=32'h03c0a203; mem[28]=32'h00402623; mem[29]=32'h0000006f;
    end
    assign rdata = mem[addr[9:2]];
endmodule

// -------- data RAM (async read, sync write) --------
module dmem (input wire clk, input wire [31:0] addr, input wire [31:0] wdata,
             input wire we, output wire [31:0] rdata);
    logic [31:0] mem [0:255];
    integer i; initial for (i=0;i<256;i=i+1) mem[i]=32'd0;
    assign rdata = mem[addr[9:2]];
    always_ff @(posedge clk) if (we) mem[addr[9:2]] <= wdata;
endmodule

// -------- top --------
module soc_top (input wire clk, input wire rst_n);
    wire [31:0] imem_addr, imem_rdata, dmem_addr, dmem_wdata, dmem_rdata;
    wire        dmem_we;
    wire [31:0] ram_rdata, npu_rdata;

    rv32i_core u_core (.clk, .rst_n, .imem_addr, .imem_rdata,
                       .dmem_addr, .dmem_wdata, .dmem_we, .dmem_rdata);
    imem u_imem (.addr(imem_addr), .rdata(imem_rdata));

    // address decode: bit[31] selects the NPU, else RAM
    wire is_npu  = dmem_addr[31];
    wire ram_we  = dmem_we & ~is_npu;
    wire npu_we  = dmem_we &  is_npu;

    dmem u_ram (.clk, .addr(dmem_addr), .wdata(dmem_wdata), .we(ram_we), .rdata(ram_rdata));
    npu_periph u_npu (.clk, .rst_n, .addr(dmem_addr), .wdata(dmem_wdata),
                      .we(npu_we), .rdata(npu_rdata));

    assign dmem_rdata = is_npu ? npu_rdata : ram_rdata;
endmodule

`default_nettype wire
