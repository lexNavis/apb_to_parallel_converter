interface parallel_if;
    logic        clk;
    logic        ext_ready;
    logic        ext_ack;
    logic [7:0]  ext_rdata;
    logic [7:0]  ext_addr;
    logic [1:0]  ext_cmd;
    logic [7:0]  ext_wdata;
    logic        ext_done;
    logic        ext_word_done;
    logic        ext_stream;
endinterface

class drv_ext;
    localparam int EXT_TICK_DELAY = 10;
    virtual parallel_if vif;
    mailbox #(trans_t) mbx;
    trans_t trans;
    
    // ============================================
    // ADDR phase — общий для всех операций
    // ============================================
	task handle_addr();
		if (trans == null) trans = new();
		vif.ext_ready = 1;
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		trans.addr = vif.ext_addr[4:0];
		vif.ext_ready = 0;
	endtask
    
    // ============================================
    // SINGLE READ — одиночное чтение
    // ============================================
	task handle_read();
		trans_t t;
		t = new();
		t.wr_en = 0;
		t.addr = trans.addr;
		
		mbx.put(t);
		mbx.get(t);
		
		// HIGH byte
		vif.ext_ready = 0;
		vif.ext_rdata = t.data[15:8];
		//$display("[%0t] DRV: sending HIGH byte = 0x%0h", $time, t.data[15:8]);
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_ready = 1;
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_ready = 0;
		
		// разрыв между байтами
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		
		// LOW byte
		vif.ext_rdata = t.data[7:0];
		//$display("[%0t] DRV: sending LOW byte = 0x%0h", $time, t.data[7:0]);
		repeat(2) @(posedge vif.clk);
		vif.ext_ready = 1;
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_ready = 0;
		
		// Ждём word_done
		while(!vif.ext_word_done) @(posedge vif.clk);
		
		vif.ext_ack = 1;
		repeat(EXT_TICK_DELAY) @(posedge vif.clk);
		vif.ext_ack = 0;
		
		while(!vif.ext_done) @(posedge vif.clk);
	endtask
    
    // ============================================
    // SINGLE WRITE — одиночная запись
    // ============================================
    task handle_write();
        trans_t t;
        t = new();
        t.wr_en = 1;
        t.addr = trans.addr;
        
        t.data[15:8] = vif.ext_wdata;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        t.data[7:0] = vif.ext_wdata;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        
        mbx.put(t);
        
        vif.ext_ack = 1;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        while(!vif.ext_done) @(posedge vif.clk);
        @(posedge vif.clk);
        vif.ext_ack = 0;
    endtask

	// ============================================
	// STREAM WRITE — потоковая запись (4 слова)
	// ============================================
	task handle_stream_write();
		int word_cnt;
		trans_t t;
		logic [7:0] high_byte;
		
		for (word_cnt = 0; word_cnt < 4; word_cnt++) begin
			while (vif.ext_cmd != 2'b11) @(posedge vif.clk);
			
			// Ждём пока мастер выставит данные
			vif.ext_ready = 1;
			
			// HIGH byte
			while (!vif.ext_ready) @(posedge vif.clk);
			high_byte = vif.ext_wdata;
			//$display("[%0t] STREAM_WRITE word %0d: HIGH byte = 0x%0h", $time, word_cnt, high_byte);
			
			// Ждём word_done
			while(!vif.ext_word_done) @(posedge vif.clk);
			
			t = new();
			t.wr_en = 1;
			t.addr = vif.ext_addr[4:0];
			t.data = {high_byte, vif.ext_wdata};
			///$display("[%0t] STREAM_WRITE word %0d: full data=0x%0h (addr=0x%0h)", $time, word_cnt, t.data, t.addr);
			
			mbx.put(t);
			
			vif.ext_ack = 1;
			repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			vif.ext_ack = 0;
			
			vif.ext_ready = 0;
		end
	endtask
    
	 // ============================================
	// STREAM READ — потоковое чтение (4 слова)
	// ============================================
	task handle_stream_read();
		int word_cnt;
		trans_t t;
		
		for (word_cnt = 0; word_cnt < 4; word_cnt++) begin
			while (vif.ext_cmd != 2'b10) @(posedge vif.clk);
			
			t = new();
			t.wr_en = 0;
			t.addr = vif.ext_addr[4:0];
			
			mbx.put(t);
			mbx.get(t);
			//$display("[%0t] DRV: stream_read word %0d, addr=0x%0h, data=0x%0h", $time, word_cnt, t.addr, t.data);
			
			// HIGH byte
			vif.ext_ready = 0;
			vif.ext_rdata = t.data[15:8];
			//$display("[%0t] DRV: sending HIGH byte = 0x%0h", $time, t.data[15:8]);
			repeat(2) @(posedge vif.clk);
			vif.ext_ready = 1;
			repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			vif.ext_ready = 0;
			
			// гарантированный разрыв между байтами
			repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			
			// LOW byte
			vif.ext_rdata = t.data[7:0];
			//$display("[%0t] DRV: sending LOW byte = 0x%0h", $time, t.data[7:0]);
			repeat(2) @(posedge vif.clk);
			vif.ext_ready = 1;
			repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			vif.ext_ready = 0;
			
			// Ждём word_done
			//$display("[%0t] DRV: waiting for word_done", $time);
			while(!vif.ext_word_done) @(posedge vif.clk);
			//$display("[%0t] DRV: got word_done, sending ack", $time);
			
			vif.ext_ack = 1;
			repeat(EXT_TICK_DELAY) @(posedge vif.clk);
			vif.ext_ack = 0;
		end
	endtask    
// ============================================
    // MAIN RUN LOOP
    // ============================================
    task run();
        forever begin
            // Ждём начала транзакции
            while (vif.ext_cmd == 2'b00) @(posedge vif.clk);
            
            // === ADDR phase ===
            handle_addr();
            
            // Ждём перехода в DATA phase
            while (vif.ext_cmd == 2'b01) @(posedge vif.clk);
            
            // === DATA phase ===
            if (vif.ext_stream) begin
                // Потоковая операция
                case (vif.ext_cmd)
                    2'b10 : handle_stream_read();
                    2'b11 : handle_stream_write();
                endcase
            end else begin
                // Одиночная операция
                case (vif.ext_cmd)
                    2'b10 : handle_read();
                    2'b11 : handle_write();
                endcase
                // Ждём возврата в IDLE
                while (vif.ext_cmd != 2'b00) @(posedge vif.clk);
                vif.ext_ready = 0;
                vif.ext_ack = 0;
            end
        end
    endtask
endclass