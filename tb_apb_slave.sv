`timescale 1ns / 1ps

module tb_apb_slave;

    // --- Сигналы тестбенча ---
    logic clk;
    logic rst_n;
    logic psel;
    logic penable;
    logic pwrite;
    logic busy_from_ctrl;
    logic [7:0] paddr;
    logic [15:0] pwdata;
    logic [15:0] prdata;
    logic pready;
    logic start_req;
    logic pslverr;

    // --- Подключение тестируемого модуля (DUT) ---
    apb_slave dut (
        .clk            (clk),
        .rst_n          (rst_n),
        .psel           (psel),
        .penable        (penable),
        .pwrite         (pwrite),
        .busy_from_ctrl (busy_from_ctrl),
        .paddr          (paddr),
        .pwdata         (pwdata),
        .prdata         (prdata),
        .pready         (pready),
        .start_req      (start_req),
        .pslverr        (pslverr)
    );

    // --- Генератор тактового сигнала (период 10 нс) ---
    always #5 clk = ~clk;

    // --- Задачи для APB транзакций ---
    
    // Задача для записи
    task apb_write(input [7:0] addr, input [15:0] data);
        $display("[%0t] APB WRITE: addr=0x%0h, data=0x%0h", $time, addr, data);
        
        // Setup Phase
        @(posedge clk);
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = 1'b1;
        paddr   = addr;
        pwdata  = data;
        
        // Access Phase
        @(posedge clk);
        penable = 1'b1;
        
        // Ждём, пока слейв не поднимет pready
        @(posedge clk);
        while (!pready) begin
            @(posedge clk);
        end
        
        // Завершение транзакции
        psel    = 1'b0;
        penable = 1'b0;
        
        $display("[%0t] APB WRITE completed. pslverr=%0b", $time, pslverr);
    endtask

    // Задача для чтения
    task apb_read(input [7:0] addr, output [15:0] data);
        $display("[%0t] APB READ : addr=0x%0h", $time, addr);
        
        // Setup Phase
        @(posedge clk);
        psel    = 1'b1;
        penable = 1'b0;
        pwrite  = 1'b0;
        paddr   = addr;
        
        // Access Phase
        @(posedge clk);
        penable = 1'b1;
        
        // Ждём, пока слейв не поднимет pready
        @(posedge clk);
        while (!pready) begin
            @(posedge clk);
        end
        
        // Защёлкиваем прочитанные данные
        data = prdata;
        
        // Завершение транзакции
        psel    = 1'b0;
        penable = 1'b0;
        
        $display("[%0t] APB READ completed. data=0x%0h, pslverr=%0b", $time, data, pslverr);
    endtask

    // --- Основной тест ---
    initial begin
			logic [15:0] read_data;
        // Инициализация сигналов
        clk = 1'b0;
        rst_n = 1'b0;
        psel = 1'b0;
        penable = 1'b0;
        pwrite = 1'b0;
        busy_from_ctrl = 1'b0;
        paddr = 8'h00;
        pwdata = 16'h0000;
        
        // Сброс
        $display("[%0t] --- Reset Start ---", $time);
        repeat(5) @(posedge clk);
        rst_n = 1'b1;
        $display("[%0t] --- Reset Released ---", $time);
        repeat(2) @(posedge clk);

        // --- Тест 1: Запись и чтение регистров ---
        $display("\n[%0t] --- Test 1: Write/Read Registers ---", $time);
        
        apb_write(8'h08, 16'h00AB);  // ADDR_REG = 0xAB
        apb_write(8'h0C, 16'h0003);  // CMD_REG  = 0x3 (потоковая запись)
        apb_write(8'h10, 16'h1234);  // DATA_REG = 0x1234
        
        // Проверка start_req (пока CTRL_REG = 0, должен быть 0)
        if (start_req != 1'b0)
            $error("start_req should be 0, but is %0b", start_req);
        else
            $display("[%0t] start_req check PASS (is 0)", $time);
            
        // Чтение и проверка
        apb_read(8'h08, read_data);
        if (read_data[7:0] != 8'hAB) $error("ADDR_REG read mismatch! Expected 0xAB, got 0x%0h", read_data[7:0]);
        else $display("[%0t] ADDR_REG check PASS", $time);
        
        apb_read(8'h0C, read_data);
        if (read_data[1:0] != 2'b11) $error("CMD_REG read mismatch! Expected 0x3, got 0x%0h", read_data[1:0]);
        else $display("[%0t] CMD_REG check PASS", $time);
        
        apb_read(8'h10, read_data);
        if (read_data != 16'h1234) $error("DATA_REG read mismatch! Expected 0x1234, got 0x%0h", read_data);
        else $display("[%0t] DATA_REG check PASS", $time);

        // --- Тест 2: Проверка CTRL_REG и start_req ---
        $display("\n[%0t] --- Test 2: CTRL_REG and start_req ---", $time);
        
        apb_write(8'h04, 16'h0001);  // Записываем 1 в CTRL_REG
        
        // Ждём немного, чтобы сигналы устаканились
        @(posedge clk);
        @(posedge clk);
        
        if (start_req != 1'b1)
            $error("start_req should be 1 after writing CTRL_REG, but is %0b", start_req);
        else
            $display("[%0t] start_req check PASS (is 1)", $time);

        // --- Тест 3: Проверка ошибок доступа ---
        $display("\n[%0t] --- Test 3: Access Errors ---", $time);
        
        // Пытаемся записать в STATUS_REG (0x00) - это read-only
        apb_write(8'h00, 16'h0001);
        if (pslverr != 1'b1) $error("pslverr should be 1 when writing to STATUS_REG");
        else $display("[%0t] STATUS_REG write protection PASS", $time);
        
        // Пытаемся прочитать CTRL_REG (0x04) - это write-only
        apb_read(8'h04, read_data);
        if (pslverr != 1'b1) $error("pslverr should be 1 when reading from CTRL_REG");
        else $display("[%0t] CTRL_REG read protection PASS", $time);
        
        // Обращение по несуществующему адресу (0x14)
        apb_read(8'h14, read_data);
        if (pslverr != 1'b1) $error("pslverr should be 1 for invalid address");
        else $display("[%0t] Invalid address protection PASS", $time);

        // --- Тест 4: Проверка busy_from_ctrl ---
        $display("\n[%0t] --- Test 4: busy_from_ctrl ---", $time);
        
        busy_from_ctrl = 1'b1;
        @(posedge clk);
        apb_read(8'h00, read_data);
        if (read_data[0] != 1'b1) $error("STATUS_REG should be 1 when busy_from_ctrl=1");
        else $display("[%0t] busy_from_ctrl = 1 check PASS", $time);
        
        busy_from_ctrl = 1'b0;
        @(posedge clk);
        apb_read(8'h00, read_data);
        if (read_data[0] != 1'b0) $error("STATUS_REG should be 0 when busy_from_ctrl=0");
        else $display("[%0t] busy_from_ctrl = 0 check PASS", $time);

        // --- Завершение симуляции ---
        $display("\n[%0t] --- All tests completed ---", $time);
        #50;
        $finish;
    end

endmodule