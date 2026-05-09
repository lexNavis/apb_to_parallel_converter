`timescale 1ns / 1ps
`include "transaction.sv"
`include "scoreboard.sv"
`include "drv_int.sv"
`include "drv_ext.sv"
`include "agent_ext.sv"
`include "test_class.sv"

module tb_converter_top;

    logic        clk;
    logic        rst_n;

    logic        psel, penable, pwrite;
    logic [7:0]  paddr;
    logic [15:0] pwdata, prdata;
    logic        pready, pslverr;

    logic        ext_ready, ext_ack;
    logic [7:0]  ext_rdata, ext_addr, ext_data;
    logic [1:0]  ext_cmd;
    logic        ext_stream_o, ext_word_done_o, ext_done, ext_tick;

    apb_if      apb_vif();
    parallel_if par_vif();

    converter_top dut (
        .clk             (clk),
        .rst_n           (rst_n),
        .psel            (psel),
        .penable         (penable),
        .pwrite          (pwrite),
        .paddr           (paddr),
        .pwdata          (pwdata),
        .prdata          (prdata),
        .pready          (pready),
        .pslverr         (pslverr),
        .ext_ready_i     (ext_ready),
        .ext_ack_i       (ext_ack),
        .ext_rdata_i     (ext_rdata),
        .ext_addr_o      (ext_addr),
        .ext_cmd_o       (ext_cmd),
        .ext_data_o      (ext_data),
        .ext_stream_o    (ext_stream_o),
        .ext_word_done_o (ext_word_done_o),
        .ext_tick_o      (ext_tick)
    );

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

    assign ext_ready = par_vif.ext_ready;
    assign ext_ack   = par_vif.ext_ack;
    assign ext_rdata = par_vif.ext_rdata;
    assign par_vif.ext_addr  = ext_addr;
    assign par_vif.ext_cmd   = ext_cmd;
    assign par_vif.ext_wdata = ext_data;
    assign par_vif.clk = clk;
    assign ext_done = dut.u_parallel_master.done_o;
    assign par_vif.ext_done      = ext_done;
    assign par_vif.ext_stream    = ext_stream_o;
    assign par_vif.ext_word_done = ext_word_done_o;

    always #5 clk = ~clk;

    mailbox #(trans_t) drv_ext_mbx;
    mailbox #(trans_t) test_class_mbx;

    scoreboard         sb;
    drv_int            apb_drv;
    drv_ext            ext_drv;
    agent_ext          agent;

    test_write              wr_test;
    test_read               rd_test;
    test_stream_write       st_wr;
    test_stream_read        st_rd;
    test_multi_write        mwr_test;
    test_multi_read         mrd_test;
    test_pslverr            pslverr_test;
    test_fib_cycle          fib_test;

    test_params_t        wr_p, rd_p;
    test_params_t        mwr_p [0:3], mrd_wr_p [0:3], mrd_rd_p [0:3];
    stream_test_params_t st_wr_p, st_rd_wr_p, st_rd_rd_p;

    initial begin
        drv_ext_mbx    = new();
        test_class_mbx = new();
        sb             = new();
        apb_drv        = new();
        ext_drv        = new();
        agent          = new(drv_ext_mbx, test_class_mbx);

        apb_drv.vif = apb_vif;
        ext_drv.vif = par_vif;
        ext_drv.mbx = drv_ext_mbx;

        clk   = 0;
        rst_n = 0;
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("[%0t] --- Starting verification ---", $time);

        fork agent.run();      join_none
        fork ext_drv.run();    join_none

        // --------------------------------------------------
        // Basic Write
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Basic Write");
        $display("========================================");
        wr_p.addr = 8'h10; wr_p.data = $urandom; wr_p.cmd = 2'b01;
        wr_test = new(apb_drv, sb, test_class_mbx, wr_p);
        flush_mailbox(test_class_mbx);
        wr_test.run_test();

        // --------------------------------------------------
        // Basic Read
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Basic Read (Write + Read)");
        $display("========================================");
        wr_p.addr = 8'h10; wr_p.data = $urandom; wr_p.cmd = 2'b01;
        rd_p.addr = 8'h10; rd_p.data = wr_p.data; rd_p.cmd = 2'b00;
        rd_test = new(apb_drv, sb, test_class_mbx, wr_p, rd_p);
        flush_mailbox(test_class_mbx);
        rd_test.run_test();

        // --------------------------------------------------
        // Stream Write
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Stream Write (4 words)");
        $display("========================================");
        st_wr_p.addr = 8'h10;
        for (int i = 0; i < 4; i++) st_wr_p.data[i] = $urandom;
        st_wr_p.cmd = 2'b11;
        st_wr = new(apb_drv, sb, test_class_mbx, st_wr_p);
        flush_mailbox(test_class_mbx);
        st_wr.run_test();

        // --------------------------------------------------
        // Stream Read
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Stream Read (4 words)");
        $display("========================================");
        st_wr_p.addr = 8'h10;
        for (int i = 0; i < 4; i++) st_wr_p.data[i] = $urandom;
        st_wr_p.cmd = 2'b11;
        st_wr = new(apb_drv, sb, test_class_mbx, st_wr_p);
        flush_mailbox(test_class_mbx);
        st_wr.run_test();
        st_rd_wr_p = st_wr_p;
        st_rd_rd_p.addr = 8'h10;
        st_rd_rd_p.data = st_wr_p.data;
        st_rd_rd_p.cmd  = 2'b10;
        st_rd = new(apb_drv, sb, test_class_mbx, st_rd_wr_p, st_rd_rd_p);
        flush_mailbox(test_class_mbx);
        st_rd.run_test();

        // --------------------------------------------------
        // Multi Write — 4 single writes
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Multi Write (4 single writes)");
        $display("========================================");
        for (int i = 0; i < 4; i++) begin
            mwr_p[i].addr = 8'h10 + i;
            mwr_p[i].data = $urandom;
            mwr_p[i].cmd  = 2'b01;
        end
        mwr_test = new(apb_drv, sb, test_class_mbx, mwr_p);
        flush_mailbox(test_class_mbx);
        mwr_test.run_test();

        // --------------------------------------------------
        // Multi Read — 4 single reads
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Multi Read (4 single reads)");
        $display("========================================");
        for (int i = 0; i < 4; i++) begin
            mrd_wr_p[i].addr = 8'h10 + i;
            mrd_wr_p[i].data = $urandom;
            mrd_wr_p[i].cmd  = 2'b01;
            mrd_rd_p[i].addr = 8'h10 + i;
            mrd_rd_p[i].data = mrd_wr_p[i].data;
            mrd_rd_p[i].cmd  = 2'b00;
        end
        mrd_test = new(apb_drv, sb, test_class_mbx, mrd_wr_p, mrd_rd_p);
        flush_mailbox(test_class_mbx);
        mrd_test.run_test();

        // --------------------------------------------------
        // PSLVERR
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: PSLVERR (Error Protection)");
        $display("========================================");
        pslverr_test = new(apb_drv, sb, test_class_mbx);
        flush_mailbox(test_class_mbx);
        pslverr_test.run_test();

        // --------------------------------------------------
        // Fib Cycle — write N, read M via APB
        // --------------------------------------------------
        $display("\n========================================");
        $display("  TEST: Fib Cycle (Write + Read Fib)");
        $display("========================================");
		wr_p.addr = 8'h10; wr_p.data = 16'h5;   wr_p.cmd = 2'b01;   // запись N=5
		rd_p.addr = 8'h1F; rd_p.data = 16'hc;   rd_p.cmd = 2'b00;   // чтение Fib-суммы из 0x1F
        fib_test = new(apb_drv, sb, test_class_mbx, wr_p, rd_p);
        flush_mailbox(test_class_mbx);
        fib_test.run_test();

        sb.report();
        #200;
        $display("[TB_TOP] All tests finished.");
        $finish;
    end

    task flush_mailbox(mailbox #(trans_t) mbx);
        trans_t dummy;
        while (mbx.num() > 0) mbx.get(dummy);
    endtask

endmodule
