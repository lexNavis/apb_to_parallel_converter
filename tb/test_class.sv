// ============================================================
// Test parameter structures
// ============================================================
typedef struct {
    logic [7:0]  addr;
    logic [15:0] data;
    logic [1:0]  cmd;
} test_params_t;

typedef struct {
    logic [7:0]  addr;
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
// Basic Write — single word write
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
// Basic Read — write then read back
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
// Stream Write — 4 words in one transaction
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
// Stream Read — write then stream read back
// ============================================================
class test_stream_read extends ABC_TEST;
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
        trans_t t;

        // Stream write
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
        end

        // Stream read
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
    endtask
endclass

// ============================================================
// Multi Write — 4 single writes back-to-back
// ============================================================
class test_multi_write extends ABC_TEST;
    test_params_t params [0:3];

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx,
                 test_params_t params [0:3]);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;
        trans_t t;

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("WRITE", params[i].addr, params[i].data);

            driver.read(8'h00, status);
            driver.write(8'h08, {3'b0, params[i].addr});
            driver.write(8'h0C, {14'b0, params[i].cmd});
            driver.write(8'h10, params[i].data);
            driver.write(8'h04, 16'h1);
            driver.write(8'h04, 16'h0);

            do begin
                driver.read(8'h00, status);
            end while (status[0] != 0);

            test_class_mbx.get(t);
            sb.expect_write(t.addr, params[i].data, t.data);
        end
    endtask
endclass

// ============================================================
// Multi Read — 4 single reads back-to-back (after write)
// ============================================================
class test_multi_read extends ABC_TEST;
    test_params_t wr_params [0:3];
    test_params_t rd_params [0:3];

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx,
                 test_params_t wr_params [0:3], test_params_t rd_params [0:3]);
        super.new(driver, sb, test_class_mbx);
        this.wr_params = wr_params;
        this.rd_params = rd_params;
    endfunction

    task run_test();
        logic [15:0] status;
        logic [15:0] read_data;
        trans_t t;

        // Write 4 words
        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("WRITE", wr_params[i].addr, wr_params[i].data);

            driver.read(8'h00, status);
            driver.write(8'h08, {3'b0, wr_params[i].addr});
            driver.write(8'h0C, {14'b0, wr_params[i].cmd});
            driver.write(8'h10, wr_params[i].data);
            driver.write(8'h04, 16'h1);
            driver.write(8'h04, 16'h0);

            do begin
                driver.read(8'h00, status);
            end while (status[0] != 0);

            test_class_mbx.get(t);
            sb.expect_write(t.addr, wr_params[i].data, t.data);
        end

        // Read 4 words
        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("READ", rd_params[i].addr, rd_params[i].data);

            driver.read(8'h00, status);
            driver.write(8'h08, {3'b0, rd_params[i].addr});
            driver.write(8'h0C, {14'b0, rd_params[i].cmd});
            driver.write(8'h04, 16'h1);
            driver.write(8'h04, 16'h0);

            do begin
                driver.read(8'h00, status);
            end while (status[0] != 0);

            driver.read(8'h10, read_data);
            sb.expect_read(rd_params[i].addr, rd_params[i].data, read_data);
        end
    endtask
endclass

// ============================================================
// PSLVERR — error protection tests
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

        // Test 3: Read from unmapped APB address (0x14)
        driver.read(8'h14, dummy);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: unmapped APB read blocked");
        else
            sb.fail("PSLVERR: unmapped APB read should be blocked");

        // Test 4: Write to unmapped APB address (0x14)
        driver.write(8'h14, 16'hdead);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: unmapped APB write blocked");
        else
            sb.fail("PSLVERR: unmapped APB write should be blocked");
    endtask
endclass

// ============================================================
// Fib Cycle — full device cycle: write (sum via agent), read (sum via APB)
// ============================================================
class test_fib_cycle extends ABC_TEST;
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

        // Write N — Fib sum computed and stored, verified via agent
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

        // Read M — Fib sum computed and returned via APB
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
