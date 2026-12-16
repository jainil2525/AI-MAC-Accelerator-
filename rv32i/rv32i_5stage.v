`timescale 1ns/1ps
// Five-stage RV32I pipeline core. See README_rv32i_5stage.md for the interface.

module rv32i_5stage (
    input  wire        clk,
    input  wire        reset,
    output wire [31:0] imem_addr,
    input  wire [31:0] imem_rdata,
    output wire        dmem_valid,
    output wire        dmem_write,
    output wire [2:0]  dmem_funct3,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    input  wire [31:0] dmem_rdata,
    output reg         trap_valid,
    output reg  [31:0] trap_pc,
    output reg  [31:0] trap_cause
);
    reg [31:0] pc;
    assign imem_addr=pc;

    reg [31:0] regs [0:31];
    integer i;
    // IF/ID
    reg [31:0] ifid_pc, ifid_instr;
    // ID/EX
    reg [31:0] idex_pc, idex_a, idex_b, idex_imm, idex_instr;
    reg [4:0]  idex_rs1, idex_rs2, idex_rd;
    reg        idex_reg_write, idex_mem_read, idex_mem_write, idex_mem_to_reg;
    reg        idex_alu_src, idex_branch, idex_jump, idex_jalr, idex_illegal;
    reg [3:0]  idex_alu_op;
    reg [2:0]  idex_load_f3, idex_store_f3;
    reg [1:0]  idex_wb_sel;
    // EX/MEM
    reg [31:0] exmem_pc, exmem_alu, exmem_store_data, exmem_link;
    reg [4:0]  exmem_rd;
    reg        exmem_reg_write, exmem_mem_read, exmem_mem_write, exmem_mem_to_reg;
    reg [2:0]  exmem_load_f3, exmem_store_f3;
    reg [1:0]  exmem_wb_sel;
    // MEM/WB
    reg [31:0] memwb_alu, memwb_load, memwb_link, memwb_pc_plus4;
    reg [4:0]  memwb_rd;
    reg        memwb_reg_write, memwb_mem_to_reg;
    reg [1:0]  memwb_wb_sel;

    wire        c_reg_write, c_mem_read, c_mem_write, c_mem_to_reg;
    wire        c_alu_src, c_branch, c_jump, c_jalr, c_illegal;
    wire [3:0]  c_alu_op;
    wire [2:0]  c_load_f3, c_store_f3;
    wire [1:0]  c_wb_sel;
    rv32i_control decode_unit (
        ifid_instr, c_reg_write, c_mem_read, c_mem_write, c_mem_to_reg,
        c_alu_src, c_branch, c_jump, c_jalr, c_illegal, c_alu_op,
        c_load_f3, c_store_f3, c_wb_sel
    );

    wire [6:0] op=ifid_instr[6:0];
    wire uses_rs1=(op==7'b0110011)||(op==7'b0010011)||(op==7'b0000011)||(op==7'b0100011)||
                  (op==7'b1100011)||(op==7'b1100111);
    wire uses_rs2=(op==7'b0110011)||(op==7'b0100011)||(op==7'b1100011);
    wire stall;
    rv32i_hazard hazard_unit (
        .id_ex_mem_read(idex_mem_read),
        .id_ex_rd(idex_rd),
        .if_id_rs1(ifid_instr[19:15]),
        .if_id_rs2(ifid_instr[24:20]),
        .if_id_uses_rs1(uses_rs1),
        .if_id_uses_rs2(uses_rs2),
        .stall(stall)
    );

    wire [1:0] fwd_a,fwd_b;
    rv32i_forward forwarding_unit (
        .id_ex_rs1(idex_rs1),
        .id_ex_rs2(idex_rs2),
        .ex_mem_rd(exmem_rd),
        .mem_wb_rd(memwb_rd),
        .ex_mem_reg_write(exmem_reg_write),
        .mem_wb_reg_write(memwb_reg_write),
        .forward_a(fwd_a),
        .forward_b(fwd_b)
    );

    wire [31:0] wb_value = (memwb_wb_sel == 2'b10) ? memwb_link :
                           (memwb_wb_sel == 2'b01) ? memwb_alu  :
                           memwb_mem_to_reg        ? memwb_load : memwb_alu;
    wire [31:0] ex_a = (idex_instr[6:0] == 7'b0010111) ? idex_pc :
                       (fwd_a == 2'b10) ? exmem_alu :
                       (fwd_a == 2'b01) ? wb_value  : idex_a;
    wire [31:0] ex_b_raw = (fwd_b == 2'b10) ? exmem_alu :
                           (fwd_b == 2'b01) ? wb_value  : idex_b;
    wire [31:0] ex_b = idex_alu_src ? idex_imm : ex_b_raw;
    wire [31:0] alu_y;
    rv32i_alu alu (
        .a(ex_a),
        .b(ex_b),
        .op(idex_alu_op),
        .y(alu_y)
    );

    reg branch_taken;
    always @* begin
        branch_taken=0;
        case(idex_instr[14:12])
          3'b000: branch_taken=(ex_a==ex_b_raw); 3'b001: branch_taken=(ex_a!=ex_b_raw);
          3'b100: branch_taken=($signed(ex_a)<$signed(ex_b_raw));
          3'b101: branch_taken=($signed(ex_a)>=$signed(ex_b_raw));
          3'b110: branch_taken=(ex_a<ex_b_raw); 3'b111: branch_taken=(ex_a>=ex_b_raw);
          default: branch_taken=0;
        endcase
    end
    wire redirect=(idex_branch && branch_taken) || idex_jump;
    wire [31:0] redirect_target=idex_jalr ? ((ex_a+idex_imm)&32'hffff_fffe) : (idex_pc+idex_imm);
    wire [31:0] id_imm = op==7'b0110111 || op==7'b0010111 ? {ifid_instr[31:12],12'b0} :
        op==7'b0100011 ? {{20{ifid_instr[31]}},ifid_instr[31:25],ifid_instr[11:7]} :
        op==7'b1100011 ? {{19{ifid_instr[31]}},ifid_instr[31],ifid_instr[7],ifid_instr[30:25],ifid_instr[11:8],1'b0} :
        op==7'b1101111 ? {{11{ifid_instr[31]}},ifid_instr[31],ifid_instr[19:12],ifid_instr[20],ifid_instr[30:21],1'b0} :
        {{20{ifid_instr[31]}},ifid_instr[31:20]};

    assign dmem_valid=exmem_mem_read|exmem_mem_write;
    assign dmem_write=exmem_mem_write;
    assign dmem_addr=exmem_alu;
    assign dmem_funct3=exmem_mem_write ? exmem_store_f3 : exmem_load_f3;
    assign dmem_wdata=exmem_store_data;

    function [31:0] load_extend;
      input [31:0] data; input [2:0] f3; input [1:0] addr_lsb;
      reg [7:0] byte_v; reg [15:0] half_v;
      begin
        byte_v=data >> (addr_lsb*8); half_v=data >> (addr_lsb[1]*16);
        case(f3)
          3'b000: load_extend={{24{byte_v[7]}},byte_v}; 3'b100: load_extend={24'b0,byte_v};
          3'b001: load_extend={{16{half_v[15]}},half_v}; 3'b101: load_extend={16'b0,half_v};
          default: load_extend=data;
        endcase
      end
    endfunction

    always @(posedge clk) begin
      if(reset) begin
        pc<=0; ifid_pc<=0; ifid_instr<=32'h00000013;
        idex_pc<=0; idex_a<=0; idex_b<=0; idex_imm<=0; idex_instr<=32'h00000013;
        idex_rs1<=0; idex_rs2<=0; idex_rd<=0; idex_reg_write<=0; idex_mem_read<=0;
        idex_mem_write<=0; idex_mem_to_reg<=0; idex_alu_src<=0; idex_branch<=0;
        idex_jump<=0; idex_jalr<=0; idex_illegal<=0; idex_alu_op<=0; idex_load_f3<=0; idex_store_f3<=0; idex_wb_sel<=0;
        exmem_pc<=0; exmem_alu<=0; exmem_store_data<=0; exmem_link<=0; exmem_rd<=0;
        exmem_reg_write<=0; exmem_mem_read<=0; exmem_mem_write<=0; exmem_mem_to_reg<=0; exmem_load_f3<=0; exmem_store_f3<=0; exmem_wb_sel<=0;
        memwb_alu<=0; memwb_load<=0; memwb_link<=0; memwb_pc_plus4<=0; memwb_rd<=0; memwb_reg_write<=0; memwb_mem_to_reg<=0; memwb_wb_sel<=0;
        trap_valid<=0; trap_pc<=0; trap_cause<=0;
        for(i=0;i<32;i=i+1) regs[i]<=0;
      end else begin
        trap_valid<=0;
        regs[0]<=0;
        if(memwb_reg_write && memwb_rd!=0) regs[memwb_rd]<=wb_value;

        // MEM/WB
        memwb_alu<=exmem_alu; memwb_load<=load_extend(dmem_rdata,exmem_load_f3,exmem_alu[1:0]);
        memwb_link<=exmem_link; memwb_pc_plus4<=exmem_pc+4; memwb_rd<=exmem_rd;
        memwb_reg_write<=exmem_reg_write; memwb_mem_to_reg<=exmem_mem_to_reg; memwb_wb_sel<=exmem_wb_sel;
        // EX/MEM
        exmem_pc<=idex_pc; exmem_alu<=alu_y; exmem_store_data<=ex_b_raw; exmem_link<=idex_pc+4;
        exmem_rd<=idex_rd; exmem_reg_write<=idex_reg_write; exmem_mem_read<=idex_mem_read;
        exmem_mem_write<=idex_mem_write; exmem_mem_to_reg<=idex_mem_to_reg;
        exmem_load_f3<=idex_load_f3; exmem_store_f3<=idex_store_f3; exmem_wb_sel<=idex_wb_sel;

        // EX exception and branch redirect squash younger instructions.
        if(idex_illegal) begin trap_valid<=1; trap_pc<=idex_pc; trap_cause<=2; end
        if(redirect) begin pc<=redirect_target; ifid_instr<=32'h00000013; ifid_pc<=0; end
        else if(!stall) begin pc<=pc+4; ifid_pc<=pc; ifid_instr<=imem_rdata; end

        if(stall || redirect || idex_illegal) begin
          idex_pc<=0; idex_a<=0; idex_b<=0; idex_imm<=0; idex_instr<=32'h00000013;
          idex_rs1<=0; idex_rs2<=0; idex_rd<=0; idex_reg_write<=0; idex_mem_read<=0; idex_mem_write<=0; idex_mem_to_reg<=0;
          idex_alu_src<=0; idex_branch<=0; idex_jump<=0; idex_jalr<=0; idex_illegal<=0; idex_alu_op<=0; idex_load_f3<=0; idex_store_f3<=0; idex_wb_sel<=0;
        end else begin
          idex_pc<=ifid_pc; idex_a<=regs[ifid_instr[19:15]]; idex_b<=regs[ifid_instr[24:20]]; idex_imm<=id_imm; idex_instr<=ifid_instr;
          idex_rs1<=ifid_instr[19:15]; idex_rs2<=ifid_instr[24:20]; idex_rd<=ifid_instr[11:7];
          idex_reg_write<=c_reg_write; idex_mem_read<=c_mem_read; idex_mem_write<=c_mem_write; idex_mem_to_reg<=c_mem_to_reg;
          idex_alu_src<=c_alu_src; idex_branch<=c_branch; idex_jump<=c_jump; idex_jalr<=c_jalr; idex_illegal<=c_illegal;
          idex_alu_op<=c_alu_op; idex_load_f3<=c_load_f3; idex_store_f3<=c_store_f3; idex_wb_sel<=c_wb_sel;
        end
        if(stall) begin pc<=pc; ifid_pc<=ifid_pc; ifid_instr<=ifid_instr; end
      end
    end
endmodule

