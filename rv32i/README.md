# Five-stage RV32I pipeline (Verilog)

The design is split into one Verilog-2001 module per file. The pipeline stages are IF, ID, EX, MEM, and WB. The program counter resets to address zero. The design is single issue and in order.

## Included modules

- [rv32i_5stage.v](rv32i_5stage.v) â€” **`rv32i_5stage`**: pipeline registers, register file, immediate generation, branch/jump resolution, memory ports, and trap reporting.
- [rv32i_control.v](rv32i_control.v) â€” **`rv32i_control`**: opcode/funct decoding to register-write, memory, branch, jump, writeback, and ALU controls. Unsupported encodings are marked illegal.
- [rv32i_alu.v](rv32i_alu.v) â€” **`rv32i_alu`**: 32-bit integer arithmetic, comparisons, shifts, and logic.
- [rv32i_hazard.v](rv32i_hazard.v) â€” **`rv32i_hazard`**: detects load-use dependencies and requests a one-cycle stall.
- [rv32i_forward.v](rv32i_forward.v) â€” **`rv32i_forward`**: selects the newest matching EX/MEM or MEM/WB register result for EX operands.

Compile all five source files together, or list them in this order: `rv32i_alu.v`, `rv32i_control.v`, `rv32i_hazard.v`, `rv32i_forward.v`, `rv32i_5stage.v`. Instantiate `rv32i_5stage` as the top-level core.

## Instruction coverage

The implemented unprivileged integer instructions are LUI, AUIPC, JAL, JALR, BEQ/BNE/BLT/BGE/BLTU/BGEU, LB/LH/LW/LBU/LHU, SB/SH/SW, and the RV32I register and immediate arithmetic/logic/shift instructions. FENCE and FENCE.I are accepted as no-ops because the exposed memory interface has no cache or reorder buffer. The implementation has no compressed instructions, CSRs, privilege modes, interrupt handling, or exception-vector redirect. Illegal instructions pulse `trap_valid` with `trap_cause=2` and their PC on `trap_pc`; execution is not automatically redirected or halted. ECALL/EBREAK and privileged instructions are not implemented and decode as illegal.

## Memory interface

The instruction port is a combinational-read port: drive `imem_rdata` with the 32-bit instruction at byte address `imem_addr`. The data port uses `dmem_valid`, `dmem_write`, `dmem_addr`, and `dmem_funct3`. Provide `dmem_rdata` combinationally for loads in MEM. Stores present the unshifted source register value on `dmem_wdata`; the memory must use address low bits and funct3 to select byte/halfword lanes and write enables. Loads are extended by the core using address low bits and funct3. This simple interface assumes one-cycle, combinational reads and accepts writes on the active clock edge; there is no ready/wait-state handshake. The system around the core must ensure accesses are appropriately aligned; misaligned load/store exceptions are not generated.

## Pipeline behavior

- Branches and jumps are resolved in EX. The sequential path is the default prediction, so a taken transfer redirects the fetch PC and squashes the two younger instructions.
- A load followed immediately by an instruction using its destination stalls IF/ID for one cycle and injects an EX bubble.
- EX forwarding prioritizes EX/MEM, then MEM/WB. Register x0 is fixed to zero.
- JAL/JALR write PC+4. JALR clears target bit zero. AUIPC adds its immediate to the instruction PC.

## Integration notes

Connect a clock and active-high synchronous `reset`. Put the boot program at instruction address zero or change the reset PC initialization. A minimal instruction memory can be a word array indexed by `imem_addr[...:2]`; a data memory should honor byte enables derived from `dmem_funct3` and `dmem_addr[1:0]`. This core deliberately exposes the memory behavior instead of embedding a particular FPGA or ASIC RAM primitive.


