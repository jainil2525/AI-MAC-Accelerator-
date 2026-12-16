// Decodes an RV32I instruction into datapath and pipeline controls.
module rv32i_control (
    input  wire [31:0] instr,
    output reg         reg_write,
    output reg         mem_read,
    output reg         mem_write,
    output reg         mem_to_reg,
    output reg         alu_src,
    output reg         branch,
    output reg         jump,
    output reg         jalr,
    output reg         illegal,
    output reg  [3:0]  alu_op,
    output reg  [2:0]  load_funct3,
    output reg  [2:0]  store_funct3,
    output reg  [1:0]  wb_sel
);
    localparam A_ADD    = 4'd0;
    localparam A_SUB    = 4'd1;
    localparam A_SLL    = 4'd2;
    localparam A_SLT    = 4'd3;
    localparam A_SLTU   = 4'd4;
    localparam A_XOR    = 4'd5;
    localparam A_SRL    = 4'd6;
    localparam A_SRA    = 4'd7;
    localparam A_OR     = 4'd8;
    localparam A_AND    = 4'd9;
    localparam A_COPY_B = 4'd10;

    wire [6:0] opcode = instr[6:0];
    wire [2:0] funct3 = instr[14:12];
    wire [6:0] funct7 = instr[31:25];

    always @* begin
        reg_write     = 1'b0;
        mem_read      = 1'b0;
        mem_write     = 1'b0;
        mem_to_reg    = 1'b0;
        alu_src       = 1'b0;
        branch        = 1'b0;
        jump          = 1'b0;
        jalr          = 1'b0;
        illegal       = 1'b0;
        alu_op        = A_ADD;
        load_funct3   = funct3;
        store_funct3  = funct3;
        wb_sel        = 2'b00;

        case (opcode)
            7'b0110011: begin // OP
                reg_write = 1'b1;
                case (funct3)
                    3'b000: begin
                        if (funct7 == 7'b0000000)
                            alu_op = A_ADD;
                        else if (funct7 == 7'b0100000)
                            alu_op = A_SUB;
                        else
                            illegal = 1'b1;
                    end
                    3'b001: begin alu_op = A_SLL;  if (funct7 != 0) illegal = 1'b1; end
                    3'b010: begin alu_op = A_SLT;  if (funct7 != 0) illegal = 1'b1; end
                    3'b011: begin alu_op = A_SLTU; if (funct7 != 0) illegal = 1'b1; end
                    3'b100: begin alu_op = A_XOR;  if (funct7 != 0) illegal = 1'b1; end
                    3'b101: begin
                        if (funct7 == 7'b0000000)
                            alu_op = A_SRL;
                        else if (funct7 == 7'b0100000)
                            alu_op = A_SRA;
                        else
                            illegal = 1'b1;
                    end
                    3'b110: begin alu_op = A_OR;   if (funct7 != 0) illegal = 1'b1; end
                    3'b111: begin alu_op = A_AND;  if (funct7 != 0) illegal = 1'b1; end
                    default: illegal = 1'b1;
                endcase
            end

            7'b0010011: begin // OP-IMM
                reg_write = 1'b1;
                alu_src   = 1'b1;
                case (funct3)
                    3'b000: alu_op = A_ADD;
                    3'b010: alu_op = A_SLT;
                    3'b011: alu_op = A_SLTU;
                    3'b100: alu_op = A_XOR;
                    3'b110: alu_op = A_OR;
                    3'b111: alu_op = A_AND;
                    3'b001: begin alu_op = A_SLL; if (funct7 != 0) illegal = 1'b1; end
                    3'b101: begin
                        if (funct7 == 7'b0000000)
                            alu_op = A_SRL;
                        else if (funct7 == 7'b0100000)
                            alu_op = A_SRA;
                        else
                            illegal = 1'b1;
                    end
                    default: illegal = 1'b1;
                endcase
            end

            7'b0000011: begin // LOAD
                reg_write  = 1'b1;
                mem_read   = 1'b1;
                mem_to_reg = 1'b1;
                alu_src    = 1'b1;
                case (funct3)
                    3'b000, 3'b001, 3'b010, 3'b100, 3'b101: ;
                    default: illegal = 1'b1;
                endcase
            end

            7'b0100011: begin // STORE
                mem_write = 1'b1;
                alu_src   = 1'b1;
                case (funct3)
                    3'b000, 3'b001, 3'b010: ;
                    default: illegal = 1'b1;
                endcase
            end

            7'b1100011: begin // BRANCH
                branch = 1'b1;
                case (funct3)
                    3'b000, 3'b001, 3'b100, 3'b101, 3'b110, 3'b111: ;
                    default: illegal = 1'b1;
                endcase
            end

            7'b1101111: begin // JAL
                reg_write = 1'b1;
                jump      = 1'b1;
                wb_sel    = 2'b10;
            end

            7'b1100111: begin // JALR
                reg_write = 1'b1;
                jump      = 1'b1;
                jalr      = 1'b1;
                alu_src   = 1'b1;
                wb_sel    = 2'b10;
                if (funct3 != 3'b000)
                    illegal = 1'b1;
            end

            7'b0110111: begin // LUI
                reg_write = 1'b1;
                alu_src   = 1'b1;
                alu_op    = A_COPY_B;
            end

            7'b0010111: begin // AUIPC
                reg_write = 1'b1;
                alu_src   = 1'b1;
                wb_sel    = 2'b01;
            end

            7'b0001111: begin // FENCE/FENCE.I no-op for this uncached interface
                if (funct3 > 3'b001)
                    illegal = 1'b1;
            end

            default: illegal = 1'b1;
        endcase

        if (illegal) begin
            reg_write = 1'b0;
            mem_read  = 1'b0;
            mem_write = 1'b0;
            branch    = 1'b0;
            jump      = 1'b0;
        end
    end
endmodule

