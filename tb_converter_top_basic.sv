`timescale 1ns / 1ps

module tb_converter_top_basic;

    // --- Сигналы DUT ---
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

    logic [15:0] read_data;

    // --- Сигналы для отладки ---
    logic        apb_busy;
    logic        parallel_done;
    logic        parallel_req;
    logic        apb_start_req_debug;

    // --- DUT ---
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

    // --- Тактовый генератор ---
    always #5 clk = ~clk;

    // --- Привязка внутренних сигналов к отладке ---
    assign apb_start_req_debug = dut.u_converter_fsm.apb_start_req;

    always_comb begin
        apb_busy      = dut.u_converter_fsm.apb_busy_o;
        parallel_done = dut.u_parallel_master.done_o;
        parallel_req  = dut.u_parallel_master.req_i;
    end

    // --- Модель внешнего устройства (Slave) ---
    logic [3:0] ack_hold_counter;
    logic       ack_hold_active;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ext_ready <= 1'b0;
            ext_ack   <= 1'b0;
            ext_rdata <= 8'h00;
            ack_hold_counter <= 4'd0;
            ack_hold_active   <= 1'b0;
        end else begin
            // Готовность
            ext_ready <= (ext_cmd != 2'b00);

            // Данные для чтения
            if (ext_cmd == 2'b10) begin
                ext_rdata <= 8'hCD;
            end else begin
                ext_rdata <= 8'h00;
            end

            // Удержание ack после завершения транзакции
            if (ext_cmd == 2'b00 && (dut.u_parallel_master.state == 3'd2 || dut.u_parallel_master.state == 3'd3)) begin
                ack_hold_active <= 1'b1;
                ack_hold_counter <= 4'd0;
            end

            if (ack_hold_active) begin
                ext_ack <= 1'b1;
                ack_hold_counter <= ack_hold_counter + 1'b1;
                if (ack_hold_counter == 4'd15) begin
                    ack_hold_active <= 1'b0;
                end
            end else begin
                ext_ack <= 1'b0;
            end
        end
    end

    // --- Отладка (вывод всех ключевых сигналов) ---
    always_ff @(posedge clk) begin
        if (dut.u_parallel_master.state != 3'd0 || dut.u_converter_fsm.state != 3'd0) begin
            $display("[%0t] DBG: FSM_ST=%0d PM_ST=%0d busy=%0b pm_done=%0b pm_req=%0b ext_cmd=%0b ext_rdy=%0b ext_ack=%0b byte=%0d start=%0b",
                $time,
                dut.u_converter_fsm.state,
                dut.u_parallel_master.state,
                apb_busy,
                parallel_done,
                parallel_req,
                ext_cmd,
                ext_ready,
                ext_ack,
                dut.u_parallel_master.byte_cnt,
                apb_start_req_debug
            );
        end
    end

    // --- APB задачи ---
    task apb_write(input [7:0] addr, input [15:0] data);
        @(posedge clk);
        psel = 1; penable = 0; pwrite = 1; paddr = addr; pwdata = data;
        @(posedge clk);
        penable = 1;
        @(posedge clk);
        while (!pready) @(posedge clk);
        psel = 0; penable = 0;
        $display("[%0t] APB WR: addr=%0h data=%0h err=%0b", $time, addr, data, pslverr);
    endtask

    task apb_read(input [7:0] addr, output [15:0] data);
        @(posedge clk);
        psel = 1; penable = 0; pwrite = 0; paddr = addr;
        @(posedge clk);
        penable = 1;
        @(posedge clk);
        while (!pready) @(posedge clk);
        data = prdata;
        psel = 0; penable = 0;
        $display("[%0t] APB RD: addr=%0h data=%0h err=%0b", $time, addr, data, pslverr);
    endtask

    // --- Основной тест ---
    initial begin
        clk = 0; rst_n = 0;
        psel = 0; penable = 0; pwrite = 0; paddr = 0; pwdata = 0;

        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        $display("[%0t] --- Test: Basic Write ---", $time);

        // 1. Проверка статуса
        apb_read(8'h00, read_data);
        if (read_data[0] != 0) $error("FAIL: STATUS not 0 after reset");

        // 2. Настройка операции
        apb_write(8'h08, 16'h55);   // ADDR
        apb_write(8'h0C, 16'h1);    // CMD (WRITE)
        apb_write(8'h10, 16'hABCD); // DATA

        // 3. Запуск (однократный импульс START)
        $display("[%0t] Sending START pulse...", $time);
        apb_write(8'h04, 16'h1);    // CTRL_REG = 1 (START)
        // Чтобы избежать залипания START, сразу сбрасываем CTRL_REG в 0
        apb_write(8'h04, 16'h0);    // CTRL_REG = 0

        // 4. Ожидание завершения
        $display("[%0t] Waiting for BUSY...", $time);
        do apb_read(8'h00, read_data); while (read_data[0] != 1);
        $display("[%0t] BUSY=1", $time);

        $display("[%0t] Waiting for DONE...", $time);
        do apb_read(8'h00, read_data); while (read_data[0] != 0);
        $display("[%0t] BUSY=0. SUCCESS!", $time);

        #200;
        $finish;
    end

    // --- Монитор внешней шины ---
    logic [1:0] prev_ext_cmd;
    always_ff @(posedge clk) begin
        if (ext_cmd != prev_ext_cmd) begin
            $display("[%0t] EXT_CMD: %b -> %b", $time, prev_ext_cmd, ext_cmd);
            prev_ext_cmd <= ext_cmd;
        end
        if (ext_cmd == 2'b11 && ext_ready) $display("[%0t] EXT_WR: addr=%0h data=%0h", $time, ext_addr, ext_data);
    end

endmodule