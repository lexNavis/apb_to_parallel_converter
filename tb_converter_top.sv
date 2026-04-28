`timescale 1ns / 1ps
`include "transaction.sv"
`include "scoreboard.sv"
`include "drv_int.sv"
`include "drv_ext.sv"
`include "agent_ext.sv"
`include "test_class.sv"

module tb_converter_top;

    // --- Сигналы для подключения DUT ---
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

    logic        ext_ready;
    logic        ext_ack;
    logic [7:0]  ext_rdata;
    logic [7:0]  ext_addr;
    logic [1:0]  ext_cmd;
    logic [7:0]  ext_data;

    // --- Интерфейсы ---
    apb_if      apb_vif();
    parallel_if par_vif();

    // --- Подключение DUT ---
    converter_top dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .psel         (psel),
        .penable      (penable),
        .pwrite       (pwrite),
        .paddr        (paddr),
        .pwdata       (pwdata),
        .prdata       (prdata),
        .pready       (pready),
        .pslverr      (pslverr),
        .ext_ready_i  (ext_ready),
        .ext_ack_i    (ext_ack),
        .ext_rdata_i  (ext_rdata),
        .ext_addr_o   (ext_addr),
        .ext_cmd_o    (ext_cmd),
        .ext_data_o   (ext_data)
    );

    // ====================================================================
    // Правильное направление привязки интерфейсов
    // Входы DUT получают значения ОТ драйвера (из интерфейса)
    // Выходы DUT передаются В интерфейс (для чтения драйвером/монитором)
    // ====================================================================

    // --- APB: драйвер управляет psel, penable, pwrite, paddr, pwdata ---
    assign psel    = apb_vif.psel;
    assign penable = apb_vif.penable;
    assign pwrite  = apb_vif.pwrite;
    assign paddr   = apb_vif.paddr;
    assign pwdata  = apb_vif.pwdata;

    // --- APB: DUT возвращает prdata, pready, pslverr ---
    assign apb_vif.prdata  = prdata;
    assign apb_vif.pready  = pready;
    assign apb_vif.pslverr = pslverr;

    // --- APB: clk и rst_n (генерируются в тестбенче) ---
    assign apb_vif.clk   = clk;
    assign apb_vif.rst_n = rst_n;

    // --- Параллельный интерфейс: драйвер управляет ext_ready, ext_ack, ext_rdata ---
    assign ext_ready = par_vif.ext_ready;
    assign ext_ack   = par_vif.ext_ack;
    assign ext_rdata = par_vif.ext_rdata;

    // --- Параллельный интерфейс: DUT возвращает ext_addr, ext_cmd, ext_data ---
    assign par_vif.ext_addr  = ext_addr;
    assign par_vif.ext_cmd   = ext_cmd;
    assign par_vif.ext_wdata = ext_data;

    // --- Параллельный интерфейс: clk ---
    assign par_vif.clk = clk;
	 
	assign par_vif.ext_done = dut.u_parallel_master.done_o;

    // --- Тактовый генератор ---
    always #5 clk = ~clk;

    // --- Объекты верификации ---
    mailbox #(trans_t) agent_mbx;
    scoreboard         sb;
    drv_int            apb_drv;
    drv_ext            ext_drv;
    agent_ext          agent;

    test_write         wr_test;
    test_read          rd_test;
    test_stream_write  st_wr;
    test_stream_read   st_rd;

    // --- Основной тест ---
    initial begin
        // Создание объектов
        agent_mbx  = new();
        sb         = new();
        apb_drv    = new();
        ext_drv    = new();
        agent      = new(sb);
        wr_test    = new(apb_drv, sb);
        rd_test    = new(apb_drv, sb);
        st_wr      = new(apb_drv, sb);
        st_rd      = new(apb_drv, sb);

        // Связывание классов
        apb_drv.vif = apb_vif;
        ext_drv.vif = par_vif;
        ext_drv.mbx = agent_mbx;
        agent.mbx   = agent_mbx;

        // Сброс
        clk   = 0;
        rst_n = 0;
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("[%0t] --- Starting verification ---", $time);

        // Запуск фоновых процессов
        fork
            agent.run();
        join_none
        fork
            ext_drv.run();
        join_none

        // Запуск тестов
        wr_test.run_test();
        rd_test.run_test();
        st_wr.run_test();
        st_rd.run_test();

        // Отчёт скорборда
        sb.report();

        #200;
        $display("[TB_TOP] All tests finished.");
        $finish;
    end

endmodule