// =============================================================================
// rv32i_core.sv  —  5-stage pipelined RV32I core (Harvard, external memories)
// (from the riscv-rv32i-pipeline project; reused here as the SoC's CPU)
// =============================================================================
`default_nettype none

module rv32i_core (
    input  wire        clk,
    input  wire        rst_n,
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    output wire        dmem_we,
    input  wire [31:0] dmem_rdata
);
    localparam [6:0] OP_LUI=7'b0110111, OP_AUIPC=7'b0010111, OP_JAL=7'b1101111,
                     OP_JALR=7'b1100111, OP_BR=7'b1100011, OP_LOAD=7'b0000011,
                     OP_STORE=7'b0100011, OP_IMM=7'b0010011, OP_REG=7'b0110011;
    localparam [3:0] A_ADD=0, A_SUB=1, A_SLL=2, A_SLT=3, A_SLTU=4,
                     A_XOR=5, A_SRL=6, A_SRA=7, A_OR=8, A_AND=9;
    localparam [31:0] NOP = 32'h00000013;

    function automatic [31:0] alu_f(input [3:0] c, input [31:0] x, input [31:0] y);
        case (c)
            A_ADD : alu_f = x + y;
            A_SUB : alu_f = x - y;
            A_SLL : alu_f = x << y[4:0];
            A_SLT : alu_f = ($signed(x) <  $signed(y)) ? 32'd1 : 32'd0;
            A_SLTU: alu_f = (x < y) ? 32'd1 : 32'd0;
            A_XOR : alu_f = x ^ y;
            A_SRL : alu_f = x >> y[4:0];
            A_SRA : alu_f = $signed(x) >>> y[4:0];
            A_OR  : alu_f = x | y;
            A_AND : alu_f = x & y;
            default: alu_f = 32'd0;
        endcase
    endfunction

    logic [31:0] regfile [0:31];
    integer ri; initial for (ri=0; ri<32; ri=ri+1) regfile[ri]=32'd0;

    logic        wb_reg_write; logic [4:0] wb_rd; logic [31:0] wb_value;

    // ---- IF ----
    logic [31:0] pc, pc_next;
    wire  [31:0] pc_plus4 = pc + 32'd4;
    logic        take_branch; logic [31:0] branch_target; logic stall;
    assign imem_addr = pc;
    always_comb begin
        if (take_branch) pc_next = branch_target;
        else if (stall)  pc_next = pc;
        else             pc_next = pc_plus4;
    end
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) pc <= 0; else pc <= pc_next;

    logic [31:0] id_pc, id_instr;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)           begin id_pc<=0; id_instr<=NOP; end
        else if (take_branch) begin id_pc<=0; id_instr<=NOP; end
        else if (stall)       begin id_pc<=id_pc; id_instr<=id_instr; end
        else                  begin id_pc<=pc; id_instr<=imem_rdata; end
    end

    // ---- ID ----
    wire [6:0] opcode = id_instr[6:0];
    wire [4:0] rd     = id_instr[11:7];
    wire [2:0] funct3 = id_instr[14:12];
    wire [4:0] rs1    = id_instr[19:15];
    wire [4:0] rs2    = id_instr[24:20];
    wire       f7b5   = id_instr[30];

    wire [31:0] rs1_data = (rs1==0)?32'd0:(wb_reg_write && wb_rd==rs1)?wb_value:regfile[rs1];
    wire [31:0] rs2_data = (rs2==0)?32'd0:(wb_reg_write && wb_rd==rs2)?wb_value:regfile[rs2];

    wire [31:0] imm_i = {{20{id_instr[31]}}, id_instr[31:20]};
    wire [31:0] imm_s = {{20{id_instr[31]}}, id_instr[31:25], id_instr[11:7]};
    wire [31:0] imm_b = {{19{id_instr[31]}}, id_instr[31], id_instr[7], id_instr[30:25], id_instr[11:8], 1'b0};
    wire [31:0] imm_u = {id_instr[31:12], 12'h000};
    wire [31:0] imm_j = {{11{id_instr[31]}}, id_instr[31], id_instr[19:12], id_instr[20], id_instr[30:21], 1'b0};
    logic [31:0] imm;
    always_comb begin
        case (opcode)
            OP_IMM, OP_LOAD, OP_JALR: imm = imm_i;
            OP_STORE:                 imm = imm_s;
            OP_BR:                    imm = imm_b;
            OP_LUI, OP_AUIPC:         imm = imm_u;
            OP_JAL:                   imm = imm_j;
            default:                  imm = 32'h0;
        endcase
    end

    logic c_reg_write, c_mem_read, c_mem_write, c_mem_to_reg, c_alu_src,
          c_branch, c_jump, c_jalr, c_lui, c_auipc;
    logic [3:0] c_alu;
    function automatic [3:0] alu_decode(input [2:0] f3, input sub_ok, input f30);
        case (f3)
            3'b000: alu_decode = (sub_ok && f30) ? A_SUB : A_ADD;
            3'b001: alu_decode = A_SLL;
            3'b010: alu_decode = A_SLT;
            3'b011: alu_decode = A_SLTU;
            3'b100: alu_decode = A_XOR;
            3'b101: alu_decode = f30 ? A_SRA : A_SRL;
            3'b110: alu_decode = A_OR;
            3'b111: alu_decode = A_AND;
            default: alu_decode = A_ADD;
        endcase
    endfunction
    always_comb begin
        c_reg_write=0; c_mem_read=0; c_mem_write=0; c_mem_to_reg=0; c_alu_src=0;
        c_branch=0; c_jump=0; c_jalr=0; c_lui=0; c_auipc=0; c_alu=A_ADD;
        case (opcode)
            OP_IMM  : begin c_reg_write=1; c_alu_src=1; c_alu=alu_decode(funct3,1'b0,f7b5); end
            OP_REG  : begin c_reg_write=1;              c_alu=alu_decode(funct3,1'b1,f7b5); end
            OP_LOAD : begin c_reg_write=1; c_alu_src=1; c_mem_read=1; c_mem_to_reg=1; end
            OP_STORE: begin c_alu_src=1; c_mem_write=1; end
            OP_BR   : begin c_branch=1; end
            OP_JAL  : begin c_reg_write=1; c_jump=1; end
            OP_JALR : begin c_reg_write=1; c_jump=1; c_jalr=1; c_alu_src=1; end
            OP_LUI  : begin c_reg_write=1; c_lui=1; end
            OP_AUIPC: begin c_reg_write=1; c_auipc=1; end
            default : ;
        endcase
    end

    // ---- ID/EX ----
    logic [31:0] ex_pc, ex_rs1v, ex_rs2v, ex_imm;
    logic [4:0]  ex_rd, ex_rs1, ex_rs2;
    logic [2:0]  ex_funct3; logic [3:0] ex_alu;
    logic ex_reg_write, ex_mem_read, ex_mem_write, ex_mem_to_reg, ex_alu_src,
          ex_branch, ex_jump, ex_jalr, ex_lui, ex_auipc;
    wire bubble = stall | take_branch;
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n || bubble) begin
            ex_reg_write<=0; ex_mem_read<=0; ex_mem_write<=0; ex_mem_to_reg<=0;
            ex_alu_src<=0; ex_branch<=0; ex_jump<=0; ex_jalr<=0; ex_lui<=0; ex_auipc<=0;
            ex_rd<=0; ex_rs1<=0; ex_rs2<=0; ex_alu<=A_ADD; ex_funct3<=0;
            ex_pc<=0; ex_rs1v<=0; ex_rs2v<=0; ex_imm<=0;
        end else begin
            ex_pc<=id_pc; ex_rs1v<=rs1_data; ex_rs2v<=rs2_data; ex_imm<=imm;
            ex_rd<=rd; ex_rs1<=rs1; ex_rs2<=rs2; ex_funct3<=funct3; ex_alu<=c_alu;
            ex_reg_write<=c_reg_write; ex_mem_read<=c_mem_read; ex_mem_write<=c_mem_write;
            ex_mem_to_reg<=c_mem_to_reg; ex_alu_src<=c_alu_src; ex_branch<=c_branch;
            ex_jump<=c_jump; ex_jalr<=c_jalr; ex_lui<=c_lui; ex_auipc<=c_auipc;
        end
    end

    // ---- EX/MEM (declared early for forwarding) ----
    logic [31:0] m_wbval, m_rs2v, m_addr; logic [4:0] m_rd;
    logic m_reg_write, m_mem_read, m_mem_write, m_mem_to_reg;

    // ---- EX ----
    logic [31:0] fwd_rs1, fwd_rs2;
    always_comb begin
        if (m_reg_write && m_rd!=0 && m_rd==ex_rs1)         fwd_rs1 = m_wbval;
        else if (wb_reg_write && wb_rd!=0 && wb_rd==ex_rs1) fwd_rs1 = wb_value;
        else                                                fwd_rs1 = ex_rs1v;
        if (m_reg_write && m_rd!=0 && m_rd==ex_rs2)         fwd_rs2 = m_wbval;
        else if (wb_reg_write && wb_rd!=0 && wb_rd==ex_rs2) fwd_rs2 = wb_value;
        else                                                fwd_rs2 = ex_rs2v;
    end
    wire [31:0] alu_a = fwd_rs1;
    wire [31:0] alu_b = ex_alu_src ? ex_imm : fwd_rs2;
    wire [31:0] alu_y = alu_f(ex_alu, alu_a, alu_b);
    logic cond;
    always_comb begin
        case (ex_funct3)
            3'b000: cond = (fwd_rs1 == fwd_rs2);
            3'b001: cond = (fwd_rs1 != fwd_rs2);
            3'b100: cond = ($signed(fwd_rs1) <  $signed(fwd_rs2));
            3'b101: cond = ($signed(fwd_rs1) >= $signed(fwd_rs2));
            3'b110: cond = (fwd_rs1 <  fwd_rs2);
            3'b111: cond = (fwd_rs1 >= fwd_rs2);
            default: cond = 1'b0;
        endcase
    end
    assign take_branch   = (ex_branch & cond) | ex_jump;
    assign branch_target = ex_jalr ? ((fwd_rs1 + ex_imm) & ~32'h1) : (ex_pc + ex_imm);
    logic [31:0] wbval_ex;
    always_comb begin
        if      (ex_lui)   wbval_ex = ex_imm;
        else if (ex_auipc) wbval_ex = ex_pc + ex_imm;
        else if (ex_jump)  wbval_ex = ex_pc + 32'd4;
        else               wbval_ex = alu_y;
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_reg_write<=0; m_mem_read<=0; m_mem_write<=0; m_mem_to_reg<=0;
            m_wbval<=0; m_rs2v<=0; m_addr<=0; m_rd<=0;
        end else begin
            m_wbval<=wbval_ex; m_rs2v<=fwd_rs2; m_addr<=alu_y; m_rd<=ex_rd;
            m_reg_write<=ex_reg_write; m_mem_read<=ex_mem_read;
            m_mem_write<=ex_mem_write; m_mem_to_reg<=ex_mem_to_reg;
        end
    end

    // ---- MEM ----
    assign dmem_addr  = m_addr;
    assign dmem_wdata = m_rs2v;
    assign dmem_we    = m_mem_write;
    wire [31:0] mem_result = m_mem_to_reg ? dmem_rdata : m_wbval;

    // ---- MEM/WB ----
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin wb_reg_write<=0; wb_rd<=0; wb_value<=0; end
        else begin wb_reg_write<=m_reg_write; wb_rd<=m_rd; wb_value<=mem_result; end
    end
    always_ff @(posedge clk)
        if (wb_reg_write && wb_rd!=0) regfile[wb_rd] <= wb_value;

    assign stall = ex_mem_read && (ex_rd!=0) && ((ex_rd==rs1) || (ex_rd==rs2));
endmodule

`default_nettype wire
