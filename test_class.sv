
virtual class ABC_TEST;
    protected drv_int driver;
	 protected scoreboard sb;
	 
	 function new(drv_int driver, scoreboard sb);
		this.driver = driver;
		this.sb = sb;
	 endfunction
	 
	 pure virtual task run_test();
	 
endclass

class test_write extends ABC_TEST;
	function new(drv_int driver, scoreboard sb);
		super.new(driver, sb);
	endfunction
	 
	task run_test();
		 logic [15:0] status;

		 driver.read(8'h00, status);
		 if (status[0] != 0) $error("FAIL: STATUS not 0");
		 
		 driver.write(8'h08, 16'h10);
		 driver.write(8'h0C, 16'h1);
		 driver.write(8'h10, 16'hABCD);
		 $display("[TEST_WRITE] Sending write: addr=0x55, data=0xABCD");
		 driver.write(8'h04, 16'h1); 
		 driver.write(8'h04, 16'h0);

		 do
			  driver.read(8'h00, status);
		 while (status[0] != 0);
	endtask
endclass

class test_read extends ABC_TEST;
    function new(drv_int driver, scoreboard sb);
        super.new(driver, sb);
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data;

        // ----------- Сначала запись -----------
        // Проверка статуса
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before write");

        // Запись данных
        driver.write(8'h08, 16'h10);   // ADDR
        driver.write(8'h0C, 16'h1);    // CMD (WRITE)
        driver.write(8'h10, 16'hCAFE); // DATA
		  
        driver.write(8'h04, 16'h1);    // START
        driver.write(8'h04, 16'h0);    // START off

        // Ожидание завершения записи
        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        // ----------- Теперь чтение -----------
        // Проверка статуса
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before read");

        // Команда на чтение
        driver.write(8'h08, 16'h10);   // ADDR (тот же адрес)
        driver.write(8'h0C, 16'h0);    // CMD (READ)
        driver.write(8'h04, 16'h1);    // START
        driver.write(8'h04, 16'h0);    // START off

        // Ожидание завершения чтения
        do
            driver.read(8'h00, status);
        while (status[0] != 0);

			driver.read(8'h10, read_data);
			sb.expect_read(16'hCAFE, read_data);
    endtask
endclass

class test_stream_write extends ABC_TEST;
    function new(drv_int driver, scoreboard sb);
        super.new(driver, sb);
    endfunction

    task run_test();
        logic [15:0] status;

        // Проверка статуса
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        // Загрузка 4 слов в ОЗУ
        driver.write(8'h08, 16'h10);     // ADDR = 0x10
        driver.write(8'h0C, 16'h3);      // CMD = 3 (STREAM WRITE)
        driver.write(8'h10, 16'h1111);   // Word 0
        driver.write(8'h10, 16'h2222);   // Word 1
        driver.write(8'h10, 16'h3333);   // Word 2
        driver.write(8'h10, 16'h4444);   // Word 3

        // Старт
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        // Ожидание
        do
            driver.read(8'h00, status);
        while (status[0] != 0);
    endtask
endclass

class test_stream_read extends ABC_TEST;
		// ЗАГЛУШКА НА ВРЕМЯ
		logic [15:0] expected_values [0:3] = '{16'h1111, 16'h2222, 16'h3333, 16'h4444};
    function new(drv_int driver, scoreboard sb);
        super.new(driver, sb);
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data [0:3];  // массив для 4 прочитанных слов

        // Проверка статуса
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        // Адрес и команда
        driver.write(8'h08, 16'h10);    // ADDR = 0x10
        driver.write(8'h0C, 16'h2);     // CMD = 2 (STREAM READ)

        // Старт
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        // Ожидание завершения
        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        // Читаем 4 слова из DATA_REG
		  for (int i = 0; i < 4; i++) begin
				driver.read(8'h10, read_data[i]);
				sb.expect_read(expected_values[i], read_data[i]);
		  end
    endtask
endclass
