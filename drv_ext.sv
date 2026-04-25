interface parallel_if;
	 logic		  clk;
	 logic        ext_ready;
    logic        ext_ack;
    logic [7:0]  ext_rdata;
    logic [7:0]  ext_addr;
    logic [1:0]  ext_cmd;
    logic [7:0]  ext_wdata;
	 logic		  ext_done;
endinterface

class drv_ext;
	localparam int EXT_TICK_DELAY = 10;
	virtual parallel_if vif;
	// Пока агента нет, будем буфер юзать
	logic [15:0] rd_data_buf;
	
	task handle_addr();
		 // Пока пусто, пока агент не появится
		 vif.ext_ready = 1;
	endtask
	
	task handle_read();
		vif.ext_rdata = rd_data_buf[15:8];
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_rdata = rd_data_buf[7:0];
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_ack = 1;
		while(!vif.ext_done) @(posedge vif.clk);
		vif.ext_ack = 0;
	endtask;
	
	task handle_write();
		rd_data_buf[15:8] = vif.ext_wdata;
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		rd_data_buf[7:0] = vif.ext_wdata;
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_ack = 1;
		while(!vif.ext_done) @(posedge vif.clk);
		vif.ext_ack = 0;
	endtask
	
	task run();
		forever begin
			while (vif.ext_cmd == 2'b00) @(posedge vif.clk);
			
			case (vif.ext_cmd)
				2'b01 : handle_addr();
				2'b10 : handle_read();
				2'b11 : handle_write();
			endcase
			
			while (vif.ext_cmd != 2'b00) @(posedge vif.clk);
			vif.ext_ready = 0;
			vif.ext_ack = 0;
		end
	endtask
endclass 