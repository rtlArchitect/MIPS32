module MIPS32_pipeline #(
    parameter
    // instruction types
    RR_ALU = 3'b000,
    RM_ALU = 3'b001,
    LOAD = 3'b010,
    STORE = 3'b011,
    BRANCH = 3'b100,
    HALT = 3'b101,
    // ALU operations (opcode)
    SUB=6'b000001,
    AND=6'b000010,
    ADD=6'b000000,
    OR=6'b000011,
    SLT=6'b000100,
    MUL=6'b000101,
    HLT=6'b111111,
    LW=6'b001000,
    SW=6'b001001,
    ADDI=6'b001010,
    SUBI=6'b001011,
    SLTI=6'b001100,
    BEQZ=6'b001110,
    BNEQZ=6'b001101
    )(
    input clk1, clk2 // two phase clock - to prevenct race conditions
);
    reg [31:0] Reg [31:0]; // Register bank - 32x32
    reg [31:0] Mem [1023:0]; // Memory (equivalent to RAM) 1Kbx32bits

    reg [31:0] PC;
    reg [31:0] IF_ID_NPC, IF_ID_IR;
    reg [31:0] ID_EX_IR, ID_EX_NPC, ID_EX_A, ID_EX_B, ID_EX_Imm;
    reg [31:0] EX_MEM_IR, EX_MEM_ALUOut, EX_MEM_B; reg EX_MEM_condn;
    reg [31:0] MEM_WB_IR, MEM_WB_ALUOut, MEM_WB_LMD;
     
    reg [2:0] ID_EX_type, EX_MEM_type, MEM_WB_type; // instruction type - we get in ID stage 

    reg HALTED; // set after HLT instruction reaches WB stage
    reg BRANCH_TAKEN; // flush stages in the pipeline after branch instruction

    // assign Reg[0][0] = 32'd0; - gives error

    // IF - Instruction fetch stage
    always @(posedge clk1) begin
        if (~HALTED) begin
            // check if branch needs to be taken
            // EX_MEM_condn -> represent branch instruction target reg value is zero or not
            if (((EX_MEM_IR[31:26]==BEQZ) && (EX_MEM_condn==1)) ||
                ((EX_MEM_IR[31:26]==BNEQZ) && (EX_MEM_condn==0))) begin
                BRANCH_TAKEN <= 1'b1; // why both BRANCH_TAKEN = 1 and 0 are triggering at posedge clk1
                PC <= EX_MEM_ALUOut+1;
                IF_ID_NPC <= EX_MEM_ALUOut+1;
                IF_ID_IR <= Mem[EX_MEM_ALUOut];
            end
            else begin
                PC <= PC+1;
                IF_ID_NPC <= PC+1; // why to maintain NPC alag se if PC/NPC are same always
                IF_ID_IR <= Mem[PC];
            end
        end
    end


    // ID - Instruction decode stage
    always @(posedge clk2) begin
        if (~HALTED) begin
            // prefetch Rs/Rt and Rd - source & destination registers
            if (IF_ID_IR[25:21]==5'b00000) ID_EX_A <= 0; // if Rs is R0
            else ID_EX_A <= Reg[IF_ID_IR[25:21]];

            // why fetch rd as well - Q1
            // why this logic if R0 is already 0 - Q2 - continously assigning reg gives error
            if (IF_ID_IR[20:16]==5'b00000) ID_EX_B <= 0; // if Rd is R0
            else ID_EX_B <= Reg[IF_ID_IR[20:16]];

            ID_EX_NPC <= IF_ID_NPC;
            ID_EX_IR <= IF_ID_IR;
            ID_EX_Imm <= {{16{IF_ID_IR[15]}}, IF_ID_IR[15:0]}; // sign extending Immediate

            // identifying instruction type based on opcode = IF_ID_IR[31:26]
            case (IF_ID_IR[31:26])
                ADD,SUB,AND,OR,SLT,MUL:     ID_EX_type <= RR_ALU;
                ADDI,SUBI,SLTI:             ID_EX_type <= RM_ALU;
                BNEQZ,BEQZ:                 ID_EX_type <= BRANCH;
                LW:                         ID_EX_type <= LOAD;
                SW:                         ID_EX_type <= STORE;
                HLT:                        ID_EX_type <= HALT;
                default:                    ID_EX_type <= HALT;
            endcase
        end
    end


    // EX - Execute stage
    always @(posedge clk1) begin
        if (~HALTED) begin
            EX_MEM_IR <= ID_EX_IR;
            EX_MEM_type <= ID_EX_type;
            BRANCH_TAKEN <= 0; // why

            case (ID_EX_type)
                RR_ALU: begin
                    case (ID_EX_IR[31:26])
                        ADD: EX_MEM_ALUOut      <= #2 ID_EX_A + ID_EX_B;
                        SUB: EX_MEM_ALUOut      <= #2 ID_EX_A - ID_EX_B;
                        AND:EX_MEM_ALUOut       <= #2 ID_EX_A & ID_EX_B;
                        OR: EX_MEM_ALUOut       <= #2 ID_EX_A | ID_EX_B;
                        SLT: EX_MEM_ALUOut      <= #2 ID_EX_A < ID_EX_B;
                        MUL: EX_MEM_ALUOut      <= #2 ID_EX_A * ID_EX_B;
                        default: EX_MEM_ALUOut  <= #2 32'hXXXXXXXX;
                    endcase
                end
                RM_ALU: begin
                    case (ID_EX_IR[31:26])
                        ADDI: EX_MEM_ALUOut     <= #2 ID_EX_A + ID_EX_Imm;
                        SUBI: EX_MEM_ALUOut     <= #2 ID_EX_A - ID_EX_Imm;
                        SLTI: EX_MEM_ALUOut     <= #2 ID_EX_A < ID_EX_Imm;
                        default: EX_MEM_ALUOut  <= #2 32'hXXXXXXXX;
                    endcase
                end
                LOAD, STORE: begin
                    EX_MEM_ALUOut               <= #2 ID_EX_A + ID_EX_Imm;
                    EX_MEM_B                    <= #2 ID_EX_B;
                end
                BRANCH: begin
                    EX_MEM_ALUOut               <= #2 ID_EX_NPC + ID_EX_Imm;
                    EX_MEM_condn                <= #2 (ID_EX_A==0); // condn to dictate branching
                end
            endcase
        end
    end


    // MEM - Memory access stage
    always @(posedge clk2) begin
        if (~HALTED) begin
            MEM_WB_type <= EX_MEM_type;
            MEM_WB_IR <= EX_MEM_IR;

            // only load-store mem accesses
            case (EX_MEM_type)
                RR_ALU, RM_ALU: MEM_WB_ALUOut   <= EX_MEM_ALUOut;
                LOAD: MEM_WB_LMD                <= Mem[EX_MEM_ALUOut];
                STORE: begin
                    if (~BRANCH_TAKEN) Mem[EX_MEM_ALUOut] <= EX_MEM_B; // why
                end
            endcase
        end
    end


    // WB - Writeback stage
    always @(posedge clk1) begin
        if (~BRANCH_TAKEN) begin
            case (MEM_WB_type)
                RR_ALU: Reg[MEM_WB_IR[15:11]]   <= #2 MEM_WB_ALUOut;
                RM_ALU: Reg[MEM_WB_IR[20:16]]   <= #2 MEM_WB_ALUOut;
                LOAD: Reg[MEM_WB_IR[20:16]]     <= #2 MEM_WB_LMD;
                HALT: HALTED <= #2 1'b1;
            endcase
        end
    end

endmodule

