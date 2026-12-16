// RV32I integer arithmetic and logic unit.
module rv32i_alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  op,
    output reg  [31:0] y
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

    always @* begin
        case (op)
            A_ADD:    y = a + b;
            A_SUB:    y = a - b;
            A_SLL:    y = a << b[4:0];
            A_SLT:    y = ($signed(a) < $signed(b)) ? 32'd1 : 32'd0;
            A_SLTU:   y = (a < b) ? 32'd1 : 32'd0;
            A_XOR:    y = a ^ b;
            A_SRL:    y = a >> b[4:0];
            A_SRA:    y = $signed(a) >>> b[4:0];
            A_OR:     y = a | b;
            A_AND:    y = a & b;
            A_COPY_B: y = b;
            default:  y = 32'd0;
        endcase
    end
endmodule

