`timescale 1ns / 1ps
`include "transaction.sv"
`include "scoreboard.sv"
`include "drv_int.sv"
`include "drv_ext.sv"
`include "agent_ext.sv"
`include "test_class.sv"

// ============================================================
// Top-level testbench for the APB-to-Parallel converter.
// Instantiates DUT, interfaces, drivers, agent, scoreboard,
// and runs all verification tests.
// ============================================================
module tb_converter_top;

    // System signals
    logic        clk;
    logic        rst_n;

    // APB signals
    logic        psel;
    logic        penable;
    logic        pwrite;
    logic [7:0]  paddr;
    logic [15:0] pwdata;
    logic [15:0] prdata;
    logic        pready;
    logic        pslverr;

    // External parallel bus signals
    logic        ext_ready;
    logic        ext_ack;
    logic [7:0]  ext_rdata;
    logic [7:0]  ext_addr;
    logic [1:0]  ext_cmd;
    logic [7:0]  ext_data;
	logic        ext_stream_o;       // <-- добавить
	logic        ext_word_done_o;    // <-- добавить

    // Virtual interfaces
    apb_if      apb_vif();
    parallel_if par_vif();

    // DUT instance
	converter_top dut (
		.clk              (clk),
		.rst_n            (rst_n),
		.psel             (psel),
		.penable          (penable),
		.pwrite           (pwrite),
		.paddr            (paddr),
		.pwdata           (pwdata),
		.prdata           (prdata),
		.pready           (pready),
		.pslverr          (pslverr),
		.ext_ready_i      (ext_ready),
		.ext_ack_i        (ext_ack),
		.ext_rdata_i      (ext_rdata),
		.ext_addr_o       (ext_addr),
		.ext_cmd_o        (ext_cmd),
		.ext_data_o       (ext_data),
		.ext_stream_o     (ext_stream_o),      // <-- добавить
		.ext_word_done_o  (ext_word_done_o)    // <-- добавить
	);

    // ============================================
    // APB signal routing: driver controls inputs, DUT returns outputs
    // ============================================
    assign psel    = apb_vif.psel;
    assign penable = apb_vif.penable;
    assign pwrite  = apb_vif.pwrite;
    assign paddr   = apb_vif.paddr;
    assign pwdata  = apb_vif.pwdata;

    assign apb_vif.prdata  = prdata;
    assign apb_vif.pready  = pready;
    assign apb_vif.pslverr = pslverr;

    assign apb_vif.clk   = clk;
    assign apb_vif.rst_n = rst_n;

    // ============================================
    // External bus signal routing
    // ============================================
    assign ext_ready = par_vif.ext_ready;
    assign ext_ack   = par_vif.ext_ack;
    assign ext_rdata = par_vif.ext_rdata;

    assign par_vif.ext_addr  = ext_addr;
    assign par_vif.ext_cmd   = ext_cmd;
    assign par_vif.ext_wdata = ext_data;

    assign par_vif.clk = clk;
    assign par_vif.ext_done = dut.u_parallel_master.done_o;
	assign par_vif.ext_stream    = ext_stream_o;
	assign par_vif.ext_word_done = ext_word_done_o;

    // Clock generator (period = 10 ns)
    always #5 clk = ~clk;

    // ============================================
    // Mailboxes for inter-component communication
    // ============================================
    mailbox #(trans_t) drv_ext_mbx;      // driver → agent
    mailbox #(trans_t) test_class_mbx;   // agent → test classes

    // ============================================
    // Verification components
    // ============================================
    scoreboard         sb;
    drv_int            apb_drv;
    drv_ext            ext_drv;
    agent_ext          agent;

    // Test objects
    test_write              wr_test;
    test_read               rd_test;
    test_stream_write       st_wr;
    test_stream_read        st_rd;
    test_pslverr            pslverr_test;
    test_write_cycle        wr_cycle;
    test_stream_write_cycle st_wr_cycle;
    test_read_cycle         rd_cycle;
    test_stream_read_cycle  st_rd_cycle;

    // Test parameters
    test_params_t        wr_p, rd_p;
    stream_test_params_t st_wr_p, st_rd_p;

    // ============================================
    // Main test sequence
    // ============================================
    initial begin
        // Create mailboxes and components
        drv_ext_mbx    = new();
        test_class_mbx = new();
        sb             = new();
        apb_drv        = new();
        ext_drv        = new();
        agent          = new(drv_ext_mbx, test_class_mbx);

        // Connect interfaces
        apb_drv.vif = apb_vif;
        ext_drv.vif = par_vif;
        ext_drv.mbx = drv_ext_mbx;

        // Reset
        clk   = 0;
        rst_n = 0;
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("[%0t] --- Starting verification ---", $time);

        // Start background processes
        fork agent.run();      join_none
        fork ext_drv.run();    join_none

        // ============================================
        // Run tests
        // ============================================

        // Basic Write
        wr_p.addr = 5'h10; wr_p.data = 16'hABCD; wr_p.cmd = 2'b01;
        wr_test = new(apb_drv, sb, test_class_mbx, wr_p);
        flush_mailbox(test_class_mbx);
        wr_test.run_test();

        // Basic Read
        wr_p.addr = 5'h10; wr_p.data = 16'hCAFE; wr_p.cmd = 2'b01;
        rd_p.addr = 5'h10; rd_p.data = 16'hCAFE; rd_p.cmd = 2'b00;
        rd_test = new(apb_drv, sb, test_class_mbx, wr_p, rd_p);
        flush_mailbox(test_class_mbx);
        rd_test.run_test();

        // Stream Write
        st_wr_p.addr = 5'h10;
        st_wr_p.data = '{16'h1122, 16'h3344, 16'h5566, 16'h7788};
        st_wr_p.cmd = 2'b11;
        st_wr = new(apb_drv, sb, test_class_mbx, st_wr_p);
        flush_mailbox(test_class_mbx);
        st_wr.run_test();

        // Stream Read
        st_rd_p.addr = 5'h10;
        st_rd_p.data = '{16'h1122, 16'h3344, 16'h5566, 16'h7788};
        st_rd_p.cmd = 2'b10;
        st_rd = new(apb_drv, sb, test_class_mbx, st_rd_p);
        flush_mailbox(test_class_mbx);
        st_rd.run_test();

        // PSLVERR
        pslverr_test = new(apb_drv, sb, test_class_mbx);
        flush_mailbox(test_class_mbx);
        pslverr_test.run_test();

        // Write Cycle
        wr_p.addr = 5'h10; wr_p.data = 16'h0005; wr_p.cmd = 2'b01;
        wr_cycle = new(apb_drv, sb, test_class_mbx, wr_p);
        flush_mailbox(test_class_mbx);
        wr_cycle.run_test();

        // Stream Write Cycle
        st_wr_p.addr = 5'h10;
        st_wr_p.data = '{16'h0001, 16'h0002, 16'h0003, 16'h0004};
        st_wr_p.cmd = 2'b11;
        st_wr_cycle = new(apb_drv, sb, test_class_mbx, st_wr_p);
        flush_mailbox(test_class_mbx);
        st_wr_cycle.run_test();

        // Read Cycle
        wr_p.addr = 5'h10; wr_p.data = 16'h0005; wr_p.cmd = 2'b01;
        rd_p.addr = 5'h10; rd_p.data = 16'h0005; rd_p.cmd = 2'b00;
        rd_cycle = new(apb_drv, sb, test_class_mbx, wr_p, rd_p);
        flush_mailbox(test_class_mbx);
        rd_cycle.run_test();

        // Stream Read Cycle
        st_wr_p.addr = 5'h10;
        st_wr_p.data = '{16'h0001, 16'h0002, 16'h0003, 16'h0004};
        st_wr_p.cmd = 2'b11;
        st_rd_p.addr = 5'h10;
        st_rd_p.data = '{16'h0001, 16'h0002, 16'h0003, 16'h0004};
        st_rd_p.cmd = 2'b10;
        st_rd_cycle = new(apb_drv, sb, test_class_mbx, st_wr_p, st_rd_p);
        flush_mailbox(test_class_mbx);
        st_rd_cycle.run_test();

        // Final report
        sb.report();

        #200;
        $display("[TB_TOP] All tests finished.");
        $finish;
    end

    // ============================================
    // Flush all pending messages from a mailbox
    // ============================================
    task flush_mailbox(mailbox #(trans_t) mbx);
        trans_t dummy;
        while (mbx.num() > 0)
            mbx.get(dummy);
    endtask

endmodule
