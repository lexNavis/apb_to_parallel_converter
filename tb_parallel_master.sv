`timescale 1ns / 1ps

module tb_parallel_master;

    logic clk;
    logic rst_n;
    logic req_i;
    logic [7:0] addr_i;
    logic wr_i;
    logic [15:0] wdata_i;
    logic ext_ready_i;
    logic ext_ack_i;
    logic [7:0] ext_rdata_i;

    logic busy_o;
    logic done_o;
    logic [15:0] rdata_o;
    logic [7:0] ext_addr_o;
    logic [1:0] ext_cmd_o;
    logic [7:0] ext_data_o;

    // Подключение DUT
    parallel_master dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .req_i        (req_i),
        .addr_i       (addr_i),
        .wr_i         (wr_i),
        .wdata_i      (wdata_i),
        .ext_ready_i  (ext_ready_i),
        .ext_ack_i    (ext_ack_i),
        .ext_rdata_i  (ext_rdata_i),

        .busy_o       (busy_o),
        .done_o       (done_o),
        .rdata_o      (rdata_o),
        .ext_addr_o   (ext_addr_o),
        .ext_cmd_o    (ext_cmd_o),
        .ext_data_o   (ext_data_o)
    );
	 
	 // --- ОТЛАДКА: Мониторинг ext_cmd_o ---
		logic [1:0] prev_ext_cmd;
		always_ff @(posedge clk) begin
			 if (ext_cmd_o != prev_ext_cmd) begin
				  $display("[%0t] MONITOR: ext_cmd_o changed from %0b to %0b", $time, prev_ext_cmd, ext_cmd_o);
				  prev_ext_cmd <= ext_cmd_o;
			 end
		end
		// --- ОТЛАДКА: Шпион за состоянием FSM (без .name) ---
		always_ff @(posedge clk) begin
			 if (dut.state != dut.IDLE || dut.req_i || dut.busy_o) begin
				  // Преобразуем числовое значение state в строку вручную
				  string state_str;
				  case (dut.state)
						3'd0: state_str = "IDLE";
						3'd1: state_str = "ADDR_PHASE";
						3'd2: state_str = "DATA_PHASE";
						3'd3: state_str = "WAIT_ACK";
						default: state_str = "UNKNOWN";
				  endcase
				  
				  $display("[%0t] DEBUG: state=%s, ext_tick=%0b, busy_o=%0b, ext_ready_i=%0b, ext_ack_i=%0b, byte_cnt=%0d", 
							  $time, 
							  state_str, 
							  dut.ext_tick, 
							  dut.busy_o, 
							  ext_ready_i, 
							  ext_ack_i, 
							  dut.byte_cnt);
			 end
		end

    // Тактовый генератор
    always #5 clk = ~clk;
		// --- ПРОСТЕЙШАЯ МОДЕЛЬ СЛЕЙВА (удерживает ack + выдаёт данные для чтения) ---
		logic [7:0] read_byte_cnt; // счётчик байт внутри слейва (для имитации)

		always_ff @(posedge clk or negedge rst_n) begin
			 if (!rst_n) begin
				  ext_ready_i <= 1'b0;
				  ext_ack_i   <= 1'b0;
				  ext_rdata_i <= 8'h00;
				  read_byte_cnt <= 1'b0;
			 end else begin
				  // Готовность: всегда готовы, если команда не IDLE
				  ext_ready_i <= (ext_cmd_o != 2'b00);
				  
				  // Логика для ЧТЕНИЯ: выдаём данные, когда мастер в READ фазе
				  if (ext_cmd_o == 2'b10) begin // READ command
						// Имитируем выдачу двух байт: старший, потом младший
						if (read_byte_cnt == 1'b0) begin
							 ext_rdata_i <= 8'hAB; // старший байт
							 read_byte_cnt <= 1'b1;
						end else begin
							 ext_rdata_i <= 8'hCD; // младший байт
							 read_byte_cnt <= 1'b0;
						end
				  end else begin
						// В других фазах данные не выдаём (или выдаём 0)
						ext_rdata_i <= 8'h00;
						read_byte_cnt <= 1'b0;
				  end
				  
				  // Выставляем и УДЕРЖИВАЕМ ack, пока мастер в WAIT_ACK
				  if (dut.state == dut.WAIT_ACK) begin
						ext_ack_i <= 1'b1;
				  end else begin
						ext_ack_i <= 1'b0;
				  end
			 end
		end

     // --- ТЕСТЫ: ЗАПИСЬ И ЧТЕНИЕ ---
    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        req_i = 1'b0;
        addr_i = 8'h00;
        wr_i = 1'b0;
        wdata_i = 16'h0000;

        // Сброс
        repeat(5) @(posedge clk);
        rst_n = 1'b1;
        repeat(2) @(posedge clk);

        // --- ТЕСТ 1: ЗАПИСЬ ---
        $display("\n[%0t] === Test 1: Simple Write ===", $time);
        
        @(posedge clk);
        addr_i   = 8'hA5;
        wdata_i  = 16'hCAFE;
        wr_i     = 1'b1;
        req_i    = 1'b1;
        
        wait(busy_o == 1'b1);
        @(posedge clk);
        req_i    = 1'b0;
        
        wait(done_o == 1'b1);
        $display("[%0t] SUCCESS! Write completed.", $time);
        @(posedge clk);

        // --- ТЕСТ 2: ЧТЕНИЕ ---
        $display("\n[%0t] === Test 2: Simple Read ===", $time);
        
        // Подготовим данные, которые "вернёт" внешнее устройство
        // В модели слейва для этого будем использовать read_data_counter
        // (убедись, что модель слейва выставляет данные при ext_cmd_o == 2'b10)
        
        @(posedge clk);
        addr_i   = 8'hA5;      // Читаем по тому же адресу
        wr_i     = 1'b0;       // Операция чтения
        req_i    = 1'b1;
        
        wait(busy_o == 1'b1);
        @(posedge clk);
        req_i    = 1'b0;
        
        wait(done_o == 1'b1);
        $display("[%0t] SUCCESS! Read completed. rdata_o = 0x%0h", $time, rdata_o);
        @(posedge clk);
        
        // Завершение
        #200;
        $finish;
    end

endmodule