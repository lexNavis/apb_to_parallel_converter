interface apb_if;
	 // Стандартные APB
	 logic        clk;
	 logic        rst_n;
	 logic        psel;
	 logic        penable;
	 logic        pwrite;
	 logic [7:0]  paddr;
	 logic [15:0] pwdata;
	 logic [15:0] prdata;
	 logic        pready;
	 logic        pslverr;
		
	 // Extra signals, which are not used directly in
	 // the driver, but are useful for debugging
	 logic        busy_from_ctrl;
	 logic [15:0] req_data;
	 logic        start_req;
	 logic        data_written_o;
	 logic [1:0]  cmd_out;
	 logic [7:0]  addr_out;
	 logic [15:0] data_out;
endinterface

class drv_int;
	virtual apb_if vif;
	
	task write(
		input [7:0] addr,
		input [15:0] data
	);
		@(posedge vif.clk);
		// Stage 1 Prepare the bus contents by master
		// Master selects the target device by placing 1 on psel bus of the device.
		// Master sets 1 on pwrite for write operation then prepares address and data info.
		// penable is low, because data will be stable only in next posedge clk
		vif.psel = 1; vif.penable = 0; vif.pwrite = 1; vif.paddr = addr; vif.pwdata = data;
		// Stage 2 Verifying data and waiting for slave to end the operation
		@(posedge vif.clk);
		// Master verifies the data is valid and ready for operation
		vif.penable = 1;
		// Waiting when slave is ready to accept data
		while (!vif.pready)
			@(posedge vif.clk);
		// After the operation was perfomed, reset the psel and penable signals
		vif.psel = 0; vif.penable = 0;
		if (vif.pslverr)
			$display("[DRV_INT] WRITE_WARNING: pslverr=1 for addr=0x%0h", addr);
	endtask
	task read(
		input [7:0] addr,
		output [15:0] data
	);
		@(posedge vif.clk);
		// Stage 1 Prepare the bus contents by master
		// Master selects the target device by placing 1 on psel bus of the device.
		// Master sets 0 on pwrite for read operation then prepares address info.
		// penable is low, because data will be stable only in next posedge clk
		vif.psel = 1; vif.penable = 0; vif.pwrite = 0; vif.paddr = addr;
		// Stage 2 Verifying data and waiting for slave to end the operation
		@(posedge vif.clk);
		// Master verifies the data is valid and ready for operation
		vif.penable = 1;
		// Waiting when slave is ready to accept data
		while (!vif.pready)
			@(posedge vif.clk);
		data = vif.prdata;
		@(posedge vif.clk);
		// After the operation was perfomed, reset the psel and penable signals
		vif.psel = 0; vif.penable = 0;
		if (vif.pslverr)
			$display("[DRV_INT] READ_WARNING: pslverr=1 for addr=0x%0h", addr);
	endtask	
endclass 