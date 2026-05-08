// ============================================================
// Test parameter structures
// ============================================================

typedef struct {
    logic [4:0]  addr;
    logic [15:0] data;
    logic [1:0]  cmd;
} test_params_t;

typedef struct {
    logic [4:0]  addr;
    logic [15:0] data [0:3];
    logic [1:0]  cmd;
} stream_test_params_t;

// ============================================================
// Abstract base class for all tests
// ============================================================
virtual class ABC_TEST;
    protected drv_int driver;
    protected scoreboard sb;
    protected mailbox #(trans_t) test_class_mbx;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx);
        this.driver = driver;
        this.sb = sb;
        this.test_class_mbx = test_class_mbx;
    endfunction

    pure virtual task run_test();
endclass

// ============================================================
// Basic Write
// ============================================================
class test_write extends ABC_TEST;
    test_params_t params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;
        trans_t t;

        sb.expect_transaction("WRITE", params.addr, params.data);

        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});
        driver.write(8'h10, params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, params.data, t.data);
        sb.check_fibonacci(t.addr, params.data, t.fib_sum);
    endtask
endclass

// ============================================================
// Basic Read
// ============================================================
class test_read extends ABC_TEST;
    test_params_t wr_params;
    test_params_t rd_params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx,
                 test_params_t wr_params, test_params_t rd_params);
        super.new(driver, sb, test_class_mbx);
        this.wr_params = wr_params;
        this.rd_params = rd_params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data;
        trans_t t;

        // Write phase
        sb.expect_transaction("WRITE", wr_params.addr, wr_params.data);
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, wr_params.addr});
        driver.write(8'h0C, {14'b0, wr_params.cmd});
        driver.write(8'h10, wr_params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, wr_params.data, t.data);
        sb.check_fibonacci(t.addr, wr_params.data, t.fib_sum);

        // Read phase
        sb.expect_transaction("READ", rd_params.addr, rd_params.data);
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, rd_params.addr});
        driver.write(8'h0C, {14'b0, rd_params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        driver.read(8'h10, read_data);
        sb.expect_read(rd_params.addr, rd_params.data, read_data);
    endtask
endclass

// ============================================================
// Stream Write
// ============================================================
class test_stream_write extends ABC_TEST;
    stream_test_params_t params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, stream_test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;
        trans_t t;

        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_WRITE", params.addr, params.data[i]);
            driver.write(8'h10, params.data[i]);
        end

        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            test_class_mbx.get(t);
            sb.expect_write(t.addr, params.data[i], t.data);
            sb.check_fibonacci(t.addr, params.data[i], t.fib_sum);
        end
    endtask
endclass

// ============================================================
// Stream Read
// ============================================================
class test_stream_read extends ABC_TEST;
    stream_test_params_t params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, stream_test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data [0:3];

        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_READ", params.addr, params.data[i]);
            driver.read(8'h10, read_data[i]);
            sb.expect_read(params.addr, params.data[i], read_data[i]);
        end
    endtask
endclass

// ============================================================
// PSLVERR
// ============================================================
class test_pslverr extends ABC_TEST;
    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx);
        super.new(driver, sb, test_class_mbx);
    endfunction

    task run_test();
        logic [15:0] dummy;

        // Test 1: Write to STATUS_REG (read-only)
        driver.write(8'h00, 16'h0001);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: write to STATUS_REG blocked");
        else
            sb.fail("PSLVERR: write to STATUS_REG should be blocked");

        // Test 2: Read from CTRL_REG (write-only)
        driver.read(8'h04, dummy);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: read from CTRL_REG blocked");
        else
            sb.fail("PSLVERR: read from CTRL_REG should be blocked");

        // Test 3: Read from invalid address
        driver.read(8'h14, dummy);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: invalid address blocked");
        else
            sb.fail("PSLVERR: invalid address should be blocked");
			
		// Test 4: Write to unmapped APB address (0x14)
		driver.write(8'h14, 16'hdead);
		if (driver.vif.pslverr == 1'b1)
			sb.pass("PSLVERR: unmapped APB write blocked");
		else
			sb.fail("PSLVERR: unmapped APB write should be blocked");
    endtask
endclass

// ============================================================
// Write Cycle
// ============================================================
class test_write_cycle extends ABC_TEST;
    test_params_t params;
    logic [15:0] expected_fib;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] fib_readback;
        trans_t t;

        // Write
        sb.expect_transaction("WRITE", params.addr, params.data);
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});
        driver.write(8'h10, params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, params.data, t.data);
        sb.check_fibonacci(t.addr, params.data, t.fib_sum);
        expected_fib = t.fib_sum;

        // Read Fib sum
        sb.expect_transaction("READ", 5'h1F, expected_fib);
        driver.read(8'h00, status);
        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib, fib_readback);
    endtask
endclass

// ============================================================
// Stream Write Cycle
// ============================================================
class test_stream_write_cycle extends ABC_TEST;
    stream_test_params_t params;
    logic [15:0] expected_fib [0:3];

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, stream_test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] fib_readback;
        trans_t t;

        // Stream Write
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_WRITE", params.addr, params.data[i]);
            driver.write(8'h10, params.data[i]);
        end

        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            test_class_mbx.get(t);
            sb.expect_write(t.addr, params.data[i], t.data);
            sb.check_fibonacci(t.addr, params.data[i], t.fib_sum);
            expected_fib[i] = t.fib_sum;
        end

        // Read Fib sum
        sb.expect_transaction("READ", 5'h1F, expected_fib[3]);
        driver.read(8'h00, status);
        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib[3], fib_readback);
    endtask
endclass

// ============================================================
// Read Cycle
// ============================================================
class test_read_cycle extends ABC_TEST;
    test_params_t wr_params;
    test_params_t rd_params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx,
                 test_params_t wr_params, test_params_t rd_params);
        super.new(driver, sb, test_class_mbx);
        this.wr_params = wr_params;
        this.rd_params = rd_params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data;
        logic [15:0] fib_readback;
        logic [15:0] expected_fib;
        trans_t t;

        // Write
        sb.expect_transaction("WRITE", wr_params.addr, wr_params.data);
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, wr_params.addr});
        driver.write(8'h0C, {14'b0, wr_params.cmd});
        driver.write(8'h10, wr_params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, wr_params.data, t.data);
        sb.check_fibonacci(t.addr, wr_params.data, t.fib_sum);
        expected_fib = t.fib_sum;

        // Read data
        sb.expect_transaction("READ", rd_params.addr, rd_params.data);
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, rd_params.addr});
        driver.write(8'h0C, {14'b0, rd_params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        driver.read(8'h10, read_data);
        sb.expect_read(rd_params.addr, rd_params.data, read_data);

        // Read Fib sum
        sb.expect_transaction("READ", 5'h1F, expected_fib);
        driver.read(8'h00, status);
        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib, fib_readback);
    endtask
endclass

// ============================================================
// Stream Read Cycle
// ============================================================
class test_stream_read_cycle extends ABC_TEST;
    stream_test_params_t wr_params;
    stream_test_params_t rd_params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx,
                 stream_test_params_t wr_params, stream_test_params_t rd_params);
        super.new(driver, sb, test_class_mbx);
        this.wr_params = wr_params;
        this.rd_params = rd_params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data [0:3];
        logic [15:0] fib_readback;
        logic [15:0] expected_fib;
        trans_t t;

        // Stream Write
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, wr_params.addr});
        driver.write(8'h0C, {14'b0, wr_params.cmd});

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_WRITE", wr_params.addr, wr_params.data[i]);
            driver.write(8'h10, wr_params.data[i]);
        end

        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            test_class_mbx.get(t);
            sb.expect_write(t.addr, wr_params.data[i], t.data);
            sb.check_fibonacci(t.addr, wr_params.data[i], t.fib_sum);
            expected_fib = t.fib_sum;
        end

        // Stream Read
        driver.read(8'h00, status);
        driver.write(8'h08, {3'b0, rd_params.addr});
        driver.write(8'h0C, {14'b0, rd_params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_READ", rd_params.addr, rd_params.data[i]);
            driver.read(8'h10, read_data[i]);
            sb.expect_read(rd_params.addr, rd_params.data[i], read_data[i]);
        end

        // Read Fib sum
        sb.expect_transaction("READ", 5'h1F, expected_fib);
        driver.read(8'h00, status);
        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do begin
            driver.read(8'h00, status);
        end while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib, fib_readback);
    endtask
endclass