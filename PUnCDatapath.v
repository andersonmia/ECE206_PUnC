//==============================================================================
// Datapath for PUnC LC3 Processor
//==============================================================================

`include "Defines.v"

module PUnCDatapath(
	// External Inputs
	input  wire        clk,            // Clock
	input  wire        rst,            // Reset

	// DEBUG Signals
	input  wire [15:0] mem_debug_addr,
	input  wire [2:0]  rf_debug_addr,
	output wire [15:0] mem_debug_data,
	output wire [15:0] rf_debug_data,
	output wire [15:0] pc_debug_data,

	// Add more ports here

	//================PC control signals
	input wire	pc_we,
	input wire [1:0] pc_sel,
	input wire offset_sel,

	//===============IR control signals
	input wire ir_we,

	//===============MEM control signals

	// 00: PC, 01: PC+offset, 10: ALU result, 11: PTR
	input wire [1:0] mem_addr_sel, //picks address sent to mem
	input wire mem_we,

	//===============RF control signals

	input wire rf_we,

	// Selects which register address goes to RF's second read port.
	// 0 = IR[2:0]  (2nd src reg for ADD/AND)
	// 1 = IR[11:9] (register containing data for stores)
	input wire rf_raddr1_sel,

	// RF write-address MUX
	// 0 = IR[11:9] (normal dest reg)
	// 1 = 3'b111  (R7, used by JSR/JSRR)
	input wire rf_waddr_sel,

	//RF write-data MUX (what data to write)
	// 00 = ALU result; 
	// 01 = Memory read data (mem_r_data_0)
	// 10 = PC (return addr for JSR/JSRR)
	// 11 = PC + offset (LEA)
	input wire [1:0] rf_data_sel,

	//===============ALU control signals
	
	// ALU B (input) MUX:
	// 00 = RF second read value (rf_data_1)
	// 01 = sign-extended 5-bit immediate
	// 10 = sign-extended 6-bit offset
	//11 for passing through r_data_0
	input wire [1:0] alu_b_sel,
	input wire [1:0] alu_sel, // Selects which operation the ALU performs

	//================CONDITION CODES
	input wire cc_we,

	//===============BRANCH STATUS
	// 1 if the BR instruction's requested NZP condition matches.
	output wire take_br, // Sent to the controller to decide whether to update the PC.

	//===============PTR REGISTER
	// 1 = save Memory read data into PTR at the next clock edge.
	// 0 = keep the previous PTR value.
	input wire ptr_we,

	// INPUTS TO CONTROLLER
	output wire [3:0] opcode,
	output wire ir_5,
	output wire ir_11,
);

	// Local Registers
	reg  [15:0] pc; //pc output Q
	reg  [15:0] ir;

	// Declare other local wires and registers here

	//PC datapath signals
	wire [15:0] pc_plus_one;
	wire [15:0] pc_plus_offset;
	wire [15:0] pc_next; //pc input D
	wire [15:0] sext9;
	wire [15:0] sext11;
	wire [15:0] offset;
	wire [15:0] rf_r_data_0; // Register File first read output to PC MUX

	//IR datapath signals
	wire [15:0] mem_r_data_0;

	
	// MEM datapath signals
	wire [15:0] mem_addr; //Output of Memory Address MUX (16-bit address).
	wire [15:0] alu_result; //memory address for LDR and STR.

	// RF datapath signals
	wire [2:0] rf_raddr1; // 3-bit addr selected by RF r_addr1 2x1 MUX.
	wire [15:0] rf_r_data_1; // 16-bit data read from the selected reg (later goes to ALU or mem's write data port)
	wire [2:0] rf_waddr; //3-bit RF write addr
	wire [15:0] rf_w_data; //RF write-data MUX output of what to write into selected reg

	//NZP (CONDITION CODES) datapath signals (3 reg all connected to cc_we)
	reg n;
	reg z;
	reg p;

	//PTR datapath signals
	reg [15:0] ptr; //register for indirect memory access (LDI and STI).



	// Instruction information sent to the controller
	// Instruction information sent to the controller
	assign opcode = ir[15:12];
	assign ir_5   = ir[5];
	assign ir_11  = ir[11];
	// Assign PC debug net
	assign pc_debug_data = pc;


	//----------------------------------------------------------------------
	// Memory Module
	//----------------------------------------------------------------------

	// 1024-entry 16-bit memory (connect other ports)
	Memory mem(
		.clk      (clk),
		.rst      (rst),
		.r_addr_0 (mem_addr), // Address to read from Memory
		.r_addr_1 (mem_debug_addr),
		.w_addr   (mem_addr), // Address to write to Memory
		.w_data   (rf_r_data_1),
		.w_en     (mem_we),
		.r_data_0 (mem_r_data_0), 
		.r_data_1 (mem_debug_data)
	);

	//----------------------------------------------------------------------
	// Register File Module
	//----------------------------------------------------------------------

	// 8-entry 16-bit register file (connect other ports)
	RegisterFile rfile(
		.clk      (clk),
		.rst      (rst),
		.r_addr_0 (ir[8:6]), // 3-bit addr: selects which reg to read
		.r_addr_1 (rf_raddr1), // Selects the 2nd reg to read
		.r_addr_2 (rf_debug_addr),
		.w_addr   (rf_waddr), // 3-bit addr of reg to write
		.w_data   (rf_w_data), //16-bit data to write
		.w_en     (rf_we), //showe we write?
		.r_data_0 (rf_r_data_0), // 16-bit value read from the selected RF reg. Used as possible next PC value for JMP, JSRR, RET.
		.r_data_1 (rf_r_data_1),
		.r_data_2 (rf_debug_data)
	);

	//----------------------------------------------------------------------
	// Add all other datapath logic here
	//----------------------------------------------------------------------

	//----------------------------------------------------------------------
	// PROGRAM COUNTER (PC)
	//----------------------------------------------------------------------

	//incrementer
	assign pc_plus_one = pc + 16'd1; //add 16-bit binary rep of 1 in decimal

	//sign extenders (The PC is 16 bits, but offsets can be shorter)

	// 9-bit offset: used by BR, LD, LDI, LEA, ST, and STI.
	// Sign-extend IR[8:0] to 16 bits by repeating its MSB sign
	// bit IR[8] seven times (16 - 9 = 7).
	assign sext9 = {{7{ir[8]}}, ir[8:0]}; //concantenate

	// 11-bit offset: used by JSR (Jump to Subroutine).
	// Sign-extend IR[10:0] to 16 bits by repeating its sign
	// bit IR[10] five times (16 - 11 = 5).
	assign sext11 = {{5{ir[10]}}, ir[10:0]};

	// Offset MUX
	// offset_sel = 0 for 9-bit offset and 1 for 11-bit offset
	//if  offset_sel == 0 use sext9 else use sext11
	assign offset = offset_sel ? sext11 : sext9;

	// PC + offset adder
	//LC-3 offsets are with respect to the already-incremented PC
	assign pc_plus_offset = pc + offset;

	// PC input MUX
	assign pc_next =
    (pc_sel == 2'b00) ? pc_plus_one :
    (pc_sel == 2'b01) ? pc_plus_offset :
    (pc_sel == 2'b10) ? rf_r_data_0 :
                        pc;
	
	//PC Register
	always @(posedge clk ) begin
		if (rst) begin
			pc <= 16'd0; //at next clock edge start at 0		
		end 
		else if (pc_we) begin
			pc <= pc_next;
			
		end
	end

	//==============================================================
	// INSTRUCTION REGISTER (IR)
	//==============================================================

	// The IR stores the current 16-bit instruction.
	// Its D input comes from Memory's read-data output.
	//
	// During FETCH, the controller sets ir_we = 1.
	// At the next rising clock edge, IR stores the instruction.
	//
	// During DECODE and EXECUTE, ir_we = 0 so IR holds its value.

	always @(posedge clk) begin
		if (rst)
			ir <= 16'd0;
		else if (ir_we)
			ir <= mem_r_data_0;
	end

	//==============================================================
	// MEMORY ADDRESS MUX
	//==============================================================


	// 00: PC -> FETCH instruction from memory
	// 01: PC + offset -> PC-relative loads/stores (LD, ST, LDI, STI)
	// 10: ALU result -> Base+offset addressing (LDR, STR)
	// 11: PTR -> Second memory access for LDI and STI
	//
	assign mem_addr =
		(mem_addr_sel == 2'b00) ? pc :
		(mem_addr_sel == 2'b01) ? pc_plus_offset :
		(mem_addr_sel == 2'b10) ? alu_result :
								ptr;
	
	//==============================================================
	// REGISTER FILE
	//==============================================================

	//RF r_addr_1 MUX

	// The first read port always gets its address from IR[8:6].
	// The second read port can select between two register addresses.
	// rf_raddr1_sel = 0: select IR[2:0] (src 2 for ADD/AND)
	// rf_raddr1_sel = 1: select IR[11:9] (src reg for ST/STI/STR)
	assign rf_raddr1 = rf_raddr1_sel ? ir[11:9] : ir[2:0];

	//RF w_addr MUX

	// Most instructions write their result to the dest reg IR[11:9]
	//But JSR and JSRR save the return addr (incremented PC) into R7
	// rf_waddr_sel = 0: choose IR[11:9] (Dest Reg)
	// rf_waddr_sel = 1: choose 3'b111 (R7)
	assign rf_waddr = rf_waddr_sel ? 3'b111 : ir[11:9];

	//RF Write_Data MUX (16-bit value to be written in reg)

	// 00: ALU result   -> ADD, AND, NOT
	// 01: Memory data  -> LD, LDI, LDR
	// 10: PC           -> JSR, JSRR (save return address in R7)
	// 11: PC + offset  -> LEA
	assign rf_w_data =
		(rf_data_sel == 2'b00) ? alu_result :
		(rf_data_sel == 2'b01) ? mem_r_data_0 :
		(rf_data_sel == 2'b10) ? pc :
								pc_plus_offset;

	//==============================================================
	// ALU
	//==============================================================

	// Sign-extended immediate values from instruction.
	wire [15:0] sext5;
	wire [15:0] sext6;

	// Output of ALU B MUX (ALU's 2nd operand).
	wire [15:0] alu_b;

	//alu_result already declared under mem datapath signals 

	//sign-extenders

	// 5-bit immediate for ADD/AND immediate instructions
	// Repeat IR[4] 11 times (16 - 5 = 11) to preserve the sign.
	assign sext5 = {{11{ir[4]}}, ir[4:0]};

	// 6-bit offset: used by LDR and STR for base+offset addresses.
	// Repeat IR[5] 10 times (16 - 6 = 10) to preserve the sign.
	assign sext6 = {{10{ir[5]}}, ir[5:0]};

	//ALU B (input) MUX

	// Chooses the ALU's 2nd operand.
	// 00 = value from RF 2nd read port (ADD/AND register mode)
	// 01 = SEXT5 (ADD/AND immediate)
	// 10 = SEXT6 (LDR/STR address calculation)
	// 11 = outputs 0
	assign alu_b =
		(alu_b_sel == 2'b00) ? rf_r_data_1 :
		(alu_b_sel == 2'b01) ? sext5 :
		(alu_b_sel == 2'b10) ? sext6 :
							16'd0;

	//ALU result

	// Input A = rf_r_data_0 (first register value).
	// Input B = alu_b (selected by ALU B MUX).
	// alu_sel with corresponding operation
	// 00 = A + B
	// 01 = A & B (bitwise AND)
	// 10 = ~A    (bitwise NOT of A)
	// 11 = outputs 0
	assign alu_result =
		(alu_sel == 2'b00) ? (rf_r_data_0 + alu_b) :
		(alu_sel == 2'b01) ? (rf_r_data_0 & alu_b) :
		(alu_sel == 2'b10) ? (~rf_r_data_0) :
							16'd0;

	//==============================================================
	// CONDITION CODES (N, Z, P)
	//==============================================================

	// Calculate the new condition codes
	wire n_next = rf_w_data[15]; //if the MSB is 1 set n flag
	wire z_next = (rf_w_data == 16'd0); //set z flag if value is 0
	wire p_next = !rf_w_data[15] && (rf_w_data != 16'd0);// set p flag if MSB is 0 for a nnz value

	// All three registers share the SAME write enable cc_we
	always @(posedge clk) begin
		//reset makes them all 0
		if (rst) begin
			n <= 1'b0;
			z <= 1'b0;
			p <= 1'b0;
		end
		else if (cc_we) begin
			n <= n_next;
			z <= z_next;
			p <= p_next;
		end
	end

	//==============================================================
	// BRANCH LOGIC
	//==============================================================

	// BR instructions specify the conditions to check using:
	// IR[11] = check Negative (N)
	// IR[10] = check Zero (Z)
	// IR[9]  = check Positive (P)
	//
	// A branch is taken if ANY requested condition matches
	// the corresponding stored condition-code flag.
	//
	// take_br = 1: branch condition satisfied
	// take_br = 0: branch condition not satisfied

	assign take_br =
		(ir[11] & n) |  // N requested AND is N true
		(ir[10] & z) |  // Z requested AND is Z true
		(ir[9]  & p);   // P requested AND is P true

	//==============================================================
	// POINTER REGISTER (PTR)
	//==============================================================

	// PTR stores the address obtained from the first memory access during LDI and STI.
	// D input: mem_r_data_0
	// Q output: ptr, connected to MEM MUX input 11 i.e 3
	// ptr_we = 1: store Memory read data at the rising clock edge
	// ptr_we = 0: hold the current pointer

	always @(posedge clk) begin
		if (rst)
			ptr <= 16'd0;
		else if (ptr_we)
			ptr <= mem_r_data_0;
	end
endmodule
