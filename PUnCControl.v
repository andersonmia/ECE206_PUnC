//==============================================================================
// Control Unit for PUnC LC3 Processor
//==============================================================================

`include "Defines.v"

module PUnCControl(
	// External Inputs
	input  wire        clk,            // Clock
	input  wire        rst,            // Reset
	
	// Memory Controls 
    output reg        mem_we,         // Write data to Memory
	output reg  [1:0] mem_addr_sel,   // 00=PC, 01=PC+offset, 10=ALU, 11=PTR

	// Register File Controls
    output reg        rf_we,          // Write data to Register File
    output reg        rf_raddr1_sel,  // 0=IR[2:0], 1=IR[11:9]
    output reg        rf_waddr_sel,   // 0=IR[11:9], 1=R7
    output reg  [1:0] rf_data_sel,    // 00=ALU, 01=Memory, 10=PC, 11=PC+offset

	// Instruction Register Controls
    output reg        ir_we,          // Load new instruction into IR
	input  wire [3:0] opcode,   // IR[15:12]: identifies the instruction
    input  wire       ir_5,     // IR[5]: 0=register, 1=immediate for ADD/AND
    input  wire       ir_11,    // IR[11]: 1=JSR, 0=JSRR
    input  wire       take_br,  // Branch-condition result from the datapath

	// Program Counter Controls
    output reg        pc_we,          // Update PC at the rising clock edge
    output reg  [1:0] pc_sel,         // 00=PC+1, 01=PC+offset, 10=RF data 0

	// Add more ports here   

    // More Control signals going TO the datapath
    output reg        offset_sel,     // 0=SEXT9, 1=SEXT11
    output reg  [1:0] alu_b_sel,      // 00=RF data 1, 01=SEXT5, 10=SEXT6
    output reg  [1:0] alu_sel,        // 00=ADD, 01=AND, 10=NOT A
    output reg        cc_we,          // Update N, Z, P registers
    output reg        ptr_we          // Load pointer register from Memory
);


	// FSM States
	// Add your FSM State values as localparams here
	// localparam STATE_FETCH     = X'd0;

	//   FETCH:    IR <- Memory[PC]            (PC does not change)
	//   DECODE:   PC <- PC + 1                (PC now points to next instruction)
	//   EXECUTE:  Carry out the instruction (using the incremented PC)
	//   EXECUTE2: Second memory access for LDI and STI only
	//   HALT:     Stop until reset; all write enables remain 0
	localparam [2:0]
	STATE_FETCH    = 3'd0,
	STATE_DECODE   = 3'd1,
	STATE_EXECUTE  = 3'd2,
	STATE_EXECUTE2 = 3'd3,
	STATE_HALT     = 3'd4;

	// State, Next State
	// reg [X:0] state, next_state;
	reg [2:0] state, next_state;

	// LC-3 instruction opcodes (IR[15:12]).
    localparam [3:0]
        OP_BR   = 4'b0000,
        OP_ADD  = 4'b0001,
        OP_LD   = 4'b0010,
        OP_ST   = 4'b0011,
        OP_JSR  = 4'b0100,  // JSR or JSRR, selected by ir_11
        OP_AND  = 4'b0101,
        OP_LDR  = 4'b0110,
        OP_STR  = 4'b0111,
        OP_NOT  = 4'b1001,
        OP_LDI  = 4'b1010,
        OP_STI  = 4'b1011,
        OP_JMP  = 4'b1100,  // JMP or RET
        OP_LEA  = 4'b1110,
        OP_HALT = 4'b1111;

	// Output Combinational Logic
	always @( * ) begin
		// Set default values for outputs here (prevents implicit latching)
		mem_we        = 1'b0;
        mem_addr_sel  = 2'b00;
        rf_we         = 1'b0;
        rf_raddr1_sel = 1'b0;
        rf_waddr_sel  = 1'b0;
        rf_data_sel   = 2'b00;
        ir_we         = 1'b0;
        pc_we         = 1'b0;
        pc_sel        = 2'b00;
        offset_sel    = 1'b0;
        alu_b_sel     = 2'b00;
        alu_sel       = 2'b00;
        cc_we         = 1'b0;
        ptr_we        = 1'b0;

		// Add your output logic here
		//case (state)
		//	STATE_FETCH: begin
		//
		//	end
		//endcase
		case (state)
			// FETCH: read Memory[PC] and load it into IR.
			// Do NOT increment PC yet; that happens in DECODE.
			STATE_FETCH: begin
				mem_addr_sel = 2'b00;  // Memory address = PC
				ir_we        = 1'b1;   // IR <- Memory[PC]
			end

			// DECODE: increment PC before executing the instruction.
			// Hence any PC-relative offset uses the ALREADY-incremented PC.
			STATE_DECODE: begin
				pc_sel = 2'b00;        // Select PC + 1
				pc_we  = 1'b1;         // PC <- PC + 1
			end

			// EXECUTE: opcode decides which datapath controls are enabled.
			STATE_EXECUTE: begin
				case (opcode)
					OP_ADD: begin
						// ADD DR, SR1, SR2 OR ADD DR, SR1, imm5
						alu_sel       = 2'b00;                    // A+B
						alu_b_sel     = ir_5 ? 2'b01 : 2'b00;     // Imm5 or RF port 1
						rf_raddr1_sel = 1'b0;                     // SR2 = IR[2:0]
						rf_data_sel   = 2'b00;                    // Write ALU result
						rf_we         = 1'b1;                     // Save into DR
						cc_we         = 1'b1;                     // Update N/Z/P
					end

					OP_AND: begin
						// AND DR, SR1, SR2 OR AND DR, SR1, imm5
						alu_sel       = 2'b01;                    // Bitwise AND
						alu_b_sel     = ir_5 ? 2'b01 : 2'b00;     // Imm5 or RF port 1
						rf_raddr1_sel = 1'b0;                     // SR2 = IR[2:0]
						rf_data_sel   = 2'b00;                    // Write ALU result
						rf_we         = 1'b1;
						cc_we         = 1'b1;
					end

					OP_NOT: begin
						// NOT DR, SR1: RF[DR] <- ~RF[SR1]
						alu_sel      = 2'b10;    // NOT A; ALU B is ignored
						rf_data_sel  = 2'b00;    // Write ALU result
						rf_we        = 1'b1;
						cc_we        = 1'b1;
					end

					OP_BR: begin
						// BRn, BRz, BRp, or any combination of N/Z/P.
						// take_br is calculated in the datapath from IR and NZP.
						offset_sel = 1'b0;       // Branch uses sign-extended 9-bit offset
						pc_sel     = 2'b01;      // Candidate new PC = PC + offset
						pc_we      = take_br;    // Do not change PC if branch is false
					end

					OP_JMP: begin
						// JMP BaseR. RET is just JMP R7.
						// RF read port 0 gets its address directly from IR[8:6].
						pc_sel = 2'b10;          // PC <- RF.r_data_0
						pc_we  = 1'b1;
					end

					OP_JSR: begin
						// JSR/JSRR: save the return address and jump.
						// During DECODE, PC was incremented already.
						// Both the PC update and R7 write happen on this clock edge.
						rf_waddr_sel = 1'b1;     // Destination = R7
						rf_data_sel  = 2'b10;    // Write current PC (return address)
						rf_we        = 1'b1;
						pc_we        = 1'b1;
						if (ir_11) begin
							// JSR: jump relative to the incremented PC.
							offset_sel = 1'b1;  // Select sign-extended offset11
							pc_sel     = 2'b01; // PC <- PC + offset11
						end
						else begin
							// JSRR: jump to address held in BaseR.
							pc_sel = 2'b10;     // PC <- RF.r_data_0
						end
					end

					OP_LD: begin
						// LD DR, PCoffset9: RF[DR] <- Memory[PC + offset9]
						offset_sel   = 1'b0;
						mem_addr_sel = 2'b01;    // Read Memory at PC+offset
						rf_data_sel  = 2'b01;    // Write Memory read data into RF
						rf_we        = 1'b1;
						cc_we        = 1'b1;
					end

					OP_LDI: begin
						// LDI, first Execute cycle:
						// PTR <- Memory[PC + offset9]
						// The address stored in PTR will be used in EXECUTE2.
						offset_sel   = 1'b0;
						mem_addr_sel = 2'b01;
						ptr_we       = 1'b1;
					end

					OP_LDR: begin
						// LDR DR, BaseR, offset6:
						// RF[DR] <- Memory[RF[BaseR] + offset6]
						alu_sel      = 2'b00;    // Add to calculate memory address
						alu_b_sel    = 2'b10;    // ALU B = SEXT6
						mem_addr_sel = 2'b10;    // Memory address = ALU result
						rf_data_sel  = 2'b01;    // RF write data = Memory read data
						rf_we        = 1'b1;
						cc_we        = 1'b1;
					end

					OP_LEA: begin
						// LEA DR, PCoffset9: RF[DR] <- PC + offset9
						// LEA computes an address; it does NOT read Memory.
						offset_sel  = 1'b0;
						rf_data_sel = 2'b11;     // RF write data = PC + offset
						rf_we       = 1'b1;
						cc_we       = 1'b1;
					end

					OP_ST: begin
						// ST SR, PCoffset9: Memory[PC + offset9] <- RF[SR]
						offset_sel    = 1'b0;
						mem_addr_sel  = 2'b01;   // Write address = PC+offset
						rf_raddr1_sel = 1'b1;    // Read store source at IR[11:9]
						mem_we        = 1'b1;    // Write RF.r_data_1 to Memory
					end

					OP_STI: begin
						// STI, first Execute cycle:
						// PTR <- Memory[PC + offset9]
						offset_sel   = 1'b0;
						mem_addr_sel = 2'b01;
						ptr_we       = 1'b1;
					end

					OP_STR: begin
						// STR SR, BaseR, offset6:
						// Memory[RF[BaseR] + offset6] <- RF[SR]
						alu_sel       = 2'b00;   // ADD for effective address
						alu_b_sel     = 2'b10;   // Use offset6
						mem_addr_sel  = 2'b10;   // Write address = ALU result
						rf_raddr1_sel = 1'b1;    // Store source = IR[11:9]
						mem_we        = 1'b1;
					end

					OP_HALT: begin
						// Do not write or change PC here.
						// Next-state logic moves into STATE_HALT.
					end

					default: begin
						// Unsupported opcode: keep all writes disabled.
					end
				endcase
			end

			// EXECUTE2: second Memory access for LDI and STI.
			STATE_EXECUTE2: begin
				case (opcode)
					OP_LDI: begin
						// RF[DR] <- Memory[PTR]
						mem_addr_sel = 2'b11;     // Address is saved PTR
						rf_data_sel  = 2'b01;     // Data comes from Memory
						rf_we        = 1'b1;
						cc_we        = 1'b1;
					end

					OP_STI: begin
						// Memory[PTR] <- RF[IR[11:9]]
						mem_addr_sel  = 2'b11;    // Address is saved PTR
						rf_raddr1_sel = 1'b1;     // Read the store-source register
						mem_we        = 1'b1;
					end

					default: begin
						// Safe defaults: no write.
					end
				endcase
			end

			STATE_HALT: begin
				// All write enables remain zero, so nothing changes.
				// We stay here until rst=1 at a rising clock edge.
			end

			default: begin
				// Safe defaults already assigned above.
			end
		endcase
	end

	// Next State Combinational Logic
	always @( * ) begin
		// Set default value for next state here
		next_state = state; // Default: stay in current state

		// Add your next-state logic here
		//case (state)
		//	STATE_FETCH: begin
		//
		//	end
		//endcase
		case (state)
            STATE_FETCH: begin
                next_state = STATE_DECODE;
            end

            STATE_DECODE: begin
                next_state = STATE_EXECUTE;
            end

            STATE_EXECUTE: begin
                if (opcode == OP_LDI || opcode == OP_STI)
                    next_state = STATE_EXECUTE2; // Needs another Memory access
                else if (opcode == OP_HALT)
                    next_state = STATE_HALT;     // Stop executing
                else
                    next_state = STATE_FETCH;    // Next instruction
            end

            STATE_EXECUTE2: begin
                next_state = STATE_FETCH;        // LDI/STI finished
            end

            STATE_HALT: begin
                next_state = STATE_HALT;         // Stay halted until reset
            end

            default: begin
                next_state = STATE_FETCH;        // Recover to FETCH
            end
        endcase
	end

	// State Update Sequential Logic
	always @(posedge clk) begin
		if (rst) begin
			// Add your initial state here
			state <= STATE_FETCH; // Begin fetching after reset
		end
		else begin
			// Add your next state here
			state <= next_state; // Move to the state selected above
		end
	end

endmodule
