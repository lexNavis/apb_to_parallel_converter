interface parallel_if;
    logic        clk;
    logic        ext_ready;       						// ready strobe (byte-level for read, transaction-level for write)
    logic        ext_ack;         						// acknowledgement from slave
    logic [7:0]  ext_rdata;       						// read data from slave to master
    logic [7:0]  ext_addr;        						// address bus (8-bit)
    logic [1:0]  ext_cmd;         						// command: 00=IDLE, 01=ADDR, 10=READ, 11=WRITE
    logic [7:0]  ext_wdata;      						// write data from master to slave
    logic        ext_done;        						// transaction done flag from master
    logic        ext_word_done;   						// word done flag from master (stream mode)
    logic        ext_stream;      						// stream mode indicator
endinterface

class drv_ext;
    localparam int EXT_TICK_DELAY = 10;   				// delay to bridge slow master clock domain
	localparam int STABLE_DELAY = 2;					// litte delay to stabilize data
    virtual parallel_if vif;
    mailbox #(trans_t) mbx;
    trans_t trans;

    // ============================================
    // ADDR phase — capture address from master
    // ============================================
    task handle_addr();
        if (trans == null) trans = new();
        vif.ext_ready = 1;                              // signal readiness
        trans.addr = vif.ext_addr[4:0];                 // latch address
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);      // hold ready for slow master
    endtask

    // ============================================
    // SINGLE READ — send one word to master
    // ============================================
    task handle_read();
        trans_t t;
        t = new();
        t.wr_en = 0;
        t.addr = trans.addr;

        mbx.put(t);                                     // request data from scoreboard
        mbx.get(t);                                     // get expected data

        // HIGH byte
        vif.ext_ready = 0;
        vif.ext_rdata = t.data[15:8];                   // place high byte on bus
        repeat(STABLE_DELAY) @(posedge vif.clk);        // setup time
        vif.ext_ready = 1;                              // strobe: data valid
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);      // hold for slow master
        vif.ext_ready = 0;

        // Gap between bytes — ensures master resets ready_seen flag
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);

        // LOW byte
        vif.ext_rdata = t.data[7:0];                    // place low byte on bus
        repeat(STABLE_DELAY) @(posedge vif.clk);       	// setup time
        vif.ext_ready = 1;                              // strobe: data valid
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        vif.ext_ready = 0;

        // Wait for word completion handshake from master
        while(!vif.ext_word_done) @(posedge vif.clk);

        // Acknowledge word
        vif.ext_ack = 1;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        while(!vif.ext_done) @(posedge vif.clk);        // wait for transaction done
        vif.ext_ack = 0;
    endtask

    // ============================================
    // SINGLE WRITE — receive one word from master
    // ============================================
    task handle_write();
        trans_t t;
        t = new();
        t.wr_en = 1;
        t.addr = trans.addr;

        // Capture bytes sequentially
        t.data[15:8] = vif.ext_wdata;                   // high byte
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        t.data[7:0] = vif.ext_wdata;                    // low byte
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);

        mbx.put(t);                                     // send to scoreboard via agent

        // Acknowledge and wait for transaction completion
        vif.ext_ack = 1;
        repeat(EXT_TICK_DELAY) @(posedge vif.clk);
        while(!vif.ext_done) @(posedge vif.clk);
        @(posedge vif.clk);
        vif.ext_ack = 0;
    endtask

    // ============================================
    // STREAM WRITE — receive 4 words from master
    // ============================================
    task handle_stream_write();
        int word_cnt;
        trans_t t;
        logic [7:0] high_byte;

        for (word_cnt = 0; word_cnt < 4; word_cnt++) begin
            while (vif.ext_cmd != 2'b11) @(posedge vif.clk);	// wait for write command

            vif.ext_ready = 1;                           		// signal readiness

            // Capture high byte
            high_byte = vif.ext_wdata;

            // Wait for word_done before capturing low byte
            while(!vif.ext_word_done) @(posedge vif.clk);

            t = new();
            t.wr_en = 1;
            t.addr = vif.ext_addr[4:0];
            t.data = {high_byte, vif.ext_wdata};         		// assemble full word
            mbx.put(t);

            // Acknowledge word
            vif.ext_ack = 1;
            repeat(EXT_TICK_DELAY) @(posedge vif.clk);
            vif.ext_ack = 0;

            vif.ext_ready = 0;
        end
    endtask

    // ============================================
    // STREAM READ — send 4 words to master
    // ============================================
    task handle_stream_read();
        int word_cnt;
        trans_t t;

        for (word_cnt = 0; word_cnt < 4; word_cnt++) begin
            while (vif.ext_cmd != 2'b10) @(posedge vif.clk);  // wait for read command

            t = new();
            t.wr_en = 0;
            t.addr = vif.ext_addr[4:0];

            mbx.put(t);                                 	// request data from scoreboard
            mbx.get(t);                                 	// get expected data

            // HIGH byte with ready strobe
            vif.ext_ready = 0;
            vif.ext_rdata = t.data[15:8];
            repeat(STABLE_DELAY) @(posedge vif.clk);    	// setup time
            vif.ext_ready = 1;
            repeat(EXT_TICK_DELAY) @(posedge vif.clk);  	// hold for slow master
            vif.ext_ready = 0;

            // Gap between bytes — guarantees master resets ready_seen
            repeat(EXT_TICK_DELAY) @(posedge vif.clk);

            // LOW byte with ready strobe
            vif.ext_rdata = t.data[7:0];
            repeat(STABLE_DELAY) @(posedge vif.clk);   		// setup time
            vif.ext_ready = 1;
            repeat(EXT_TICK_DELAY) @(posedge vif.clk);
            vif.ext_ready = 0;

            // Wait for word completion
            while(!vif.ext_word_done) @(posedge vif.clk);

            // Acknowledge word
            vif.ext_ack = 1;
            repeat(EXT_TICK_DELAY) @(posedge vif.clk);
            vif.ext_ack = 0;
        end
    endtask

    // ============================================
    // MAIN RUN LOOP — dispatches to handlers based on cmd and stream flag
    // ============================================
    task run();
        forever begin
            while (vif.ext_cmd == 2'b00) @(posedge vif.clk);   // wait for transaction start

            handle_addr();                                     // capture address

            while (vif.ext_cmd == 2'b01) @(posedge vif.clk);   // wait for data phase

            if (vif.ext_stream) begin                          // stream transaction
                case (vif.ext_cmd)
                    2'b10 : handle_stream_read();
                    2'b11 : handle_stream_write();
                endcase
            end else begin                                     // single transaction
                case (vif.ext_cmd)
                    2'b10 : handle_read();
                    2'b11 : handle_write();
                endcase
                while (vif.ext_cmd != 2'b00) @(posedge vif.clk); // wait for IDLE
                vif.ext_ready = 0;
                vif.ext_ack = 0;
            end
        end
    endtask
endclass