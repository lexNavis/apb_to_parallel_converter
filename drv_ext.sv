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
    mailbox #(trans_t) mbx;
    trans_t trans;
    
	task handle_addr();
		 //$display("[EXT] ADDR phase started at %0t", $time);
		 if (trans == null) trans = new();
		 vif.ext_ready = 1;
		 trans.addr = vif.ext_addr[4:0];
	endtask
    task handle_read();
		//$display("[EXT] %s started at %0t", "READ", $time);
        trans.wr_en = 0;
        mbx.put(trans);
        mbx.get(trans);
        //$display("[DRV_EXT] Read got data: 0x%0h", trans.data);
        vif.ext_rdata = trans.data[15:8];
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        vif.ext_rdata = trans.data[7:0];
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		  //$display("[EXT] ACK=1 at %0t, waiting for done (currently %0b)...", $time, vif.ext_done);
        vif.ext_ack = 1;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			while(!vif.ext_done) @(posedge vif.clk);
			@(posedge vif.clk);  // подождать ещё такт после done
			vif.ext_ack = 0;
    endtask;
    
    task handle_write();
			//$display("[EXT] %s started at %0t", "WRITE", $time);
        trans.wr_en = 1;
        trans.data[15:8] = vif.ext_wdata;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        trans.data[7:0] = vif.ext_wdata;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        //$display("[DRV_EXT] Write trans: addr=%0d, data=0x%0h", trans.addr, trans.data);
        mbx.put(trans);
        vif.ext_ack = 1;
		  //$display("[EXT] ACK=1 at %0t, waiting for done (currently %0b)...", $time, vif.ext_done);
		  repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			while(!vif.ext_done) @(posedge vif.clk);
			@(posedge vif.clk);  // подождать ещё такт после done
			vif.ext_ack = 0;
    endtask
    
	task run();
		 //$display("[DRV_EXT] run started");
		 trans = new();
		 forever begin
			  // Ждём начала транзакции
			  while (vif.ext_cmd == 2'b00) @(posedge vif.clk);
			  
			  // === ADDR phase ===
			  handle_addr();
			  
			  // Ждём перехода в DATA phase
			  while (vif.ext_cmd == 2'b01) @(posedge vif.clk);
			  vif.ext_ready = 0;
			  
			  // === DATA phase ===
			  case (vif.ext_cmd)
					2'b10 : handle_read();
					2'b11 : handle_write();
			  endcase
			  
			  // === Ждём возврата в IDLE ===
			  while (vif.ext_cmd != 2'b00) @(posedge vif.clk);
			  vif.ext_ready = 0;
			  vif.ext_ack = 0;
		 end
	endtask
endclass
