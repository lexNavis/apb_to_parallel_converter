module apb_slave (
	// Clock signal
	input logic 			clk,
	// Resets the registers
	input logic 			rst_n,
	// Shows, if master is going
	// to perform transaction
	input logic 			psel,
	// Signal of getting ready for
	// transaction
	input logic 			penable,
	// 1 for write operation
	// 0 for reading
	input logic 			pwrite,
	// Shows if MEM of the device is full
	input logic 			busy_i,
	
	input logic [15:0] 		fsm_wdata_i,
	// Bus address line
	input logic [7:0] 		paddr,
	// Bus write data line
	input logic [15:0] 		pwdata,
	// Bus read data line
	output logic [15:0] 	prdata,
	// Slave ready for recieving/sending data
	output logic 			pready,
	// Signal for end of data sequence
	output logic 			start_req,
	// Signal for data validness
	output logic 			data_written_o,
	// Type of read/write command
	output logic [1:0] 		cmd_out,
	// Transfer address to the device
	output logic [7:0]		addr_out,
	// Transfer data to the device
	output logic [15:0] 	data_out,
	// Error with dealing with transaction
	output logic 			pslverr,
	output logic 			apb_rdata_pop
);
	// Inner register for storing address
	logic [7:0]		ADDR_REG;
	// Inner register for storing data
	logic [15:0]	DATA_REG;
	// Inner register for storing command
	logic [1:0]		CMD_REG;
	// Inner register for storing status
	logic			STATUS_REG;
	// Inner register for checking data sequence
	logic			CTRL_REG;

	// Read pop pulse generator
	// Detects the end of a read from DATA_REG.
	// apb_rdata_pop is asserted for one cycle after
	// apb_rdata_valid falls (read complete).
	logic apb_rdata_valid;
	logic apb_rdata_valid_r;

	always_ff @(posedge clk or negedge rst_n) begin
		if (!rst_n)
			apb_rdata_valid_r <= 1'b0;
		else
			apb_rdata_valid_r <= apb_rdata_valid;
	end

	assign apb_rdata_pop = apb_rdata_valid && !apb_rdata_valid_r;
	
	// Write logic: on a valid APB write, store the data into the addressed register.
	// STATUS_REG is updated from the external busy signal.
	always_ff@(posedge clk or negedge rst_n) begin
		// If Reset drop all registers
		if (!rst_n) begin
			ADDR_REG <= 8'b0;
			DATA_REG <= 16'b0;
			CMD_REG <= 2'b0;
			STATUS_REG <= 1'b0;
			CTRL_REG <= 1'b0;
		end else begin
			// When master and slave are ready for write transaction
			if (psel && penable && pwrite && pready &&!pslverr) begin
				case(paddr)
					8'h04: CTRL_REG <= pwdata[0];
					8'h08: ADDR_REG <= pwdata[7:0];
					8'h0C: CMD_REG <= pwdata[1:0];
					8'h10: DATA_REG <= pwdata[15:0];
				endcase
			end
			STATUS_REG <= busy_i;
		end
	end
	// Read response: returns the value of the addressed register.
	// For DATA_REG, the value comes from the FSM (fsm_wdata_i).	
	always_comb begin
		// If it is a read operation, slave simply puts data on prdata bus
		if(!pwrite) begin
			case(paddr)
				8'h00: prdata = {15'b0, STATUS_REG};
				8'h08: prdata = {8'b0, ADDR_REG};
				8'h0C: prdata = {14'b0, CMD_REG};
				8'h10: prdata = fsm_wdata_i;
				default: prdata = 16'b0;
			endcase
		end
		else
		// Otherwise, it is not used;
			prdata = 16'b0;
	end
	
	// Error detection: PSLVERR is raised on:
	// write to STATUS_REG (read-only)
	// read from CTRL_REG (write-only)
	// access to invalid address	
	always_comb begin
		// If transaction is active
		if (psel && penable) begin
			// We cannot write in status register (because we do not know the state of converter)
			if ((pwrite && paddr == 8'h00) ||
			// And we cannot read the control register (we do not need to)
				(!pwrite && paddr == 8'h04) ||
			// Or we try to read/write from invalid address
				(paddr != 8'h00 && paddr != 8'h04 && paddr != 8'h08 && paddr != 8'h0C && paddr != 8'h10)
			) begin
			// This causes slave error
				pslverr = 1;
			end
			else
				pslverr = 0;
		end
		// If not active, then its ok
		else begin
			pslverr = 0;
		end
	end
	
	// Slave is always ready when selected and enabled.
	// data_written_o pulses on a write to DATA_REG.
	// apb_rdata_valid is high during a read from DATA_REG (used for pop detection).
	always_comb begin
		pready = psel & penable;
		data_written_o = (psel && penable && pwrite && paddr == 8'h10);
		apb_rdata_valid = !pwrite && penable && psel && (paddr == 8'h10);
	end	
	
	// These signals are continuously driven from internal registers.
	// They provide the FSM with the current command, address, data, and start request.
	always_comb begin
		cmd_out = CMD_REG;
		start_req = CTRL_REG;
		addr_out = ADDR_REG;
		data_out = DATA_REG;
	end

endmodule
