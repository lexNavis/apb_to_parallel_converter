// ============================================================
// Test parameter structures
// ============================================================

// Parameters for single-operation tests (write/read)
typedef struct {
    logic [4:0]  addr;      // external address
    logic [15:0] data;      // data to write / expected to read
    logic [1:0]  cmd;       // operation code (00 = read, 01 = write)
} test_params_t;

// Parameters for stream-operation tests (4 words)
typedef struct {
    logic [4:0]  addr;      // base external address
    logic [15:0] data [0:3]; // array of 4 data words
    logic [1:0]  cmd;       // operation code (10 = stream read, 11 = stream write)
} stream_test_params_t;

// ============================================================
// Abstract base class for all tests.
// Provides driver, scoreboard, and agent mailbox access.
// ============================================================
virtual class ABC_TEST;
    protected drv_int driver;
    protected scoreboard sb;
    protected mailbox #(trans_t) test_class_mbx;  // mailbox from agent to test class

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx);
        this.driver = driver;
        this.sb = sb;
        this.test_class_mbx = test_class_mbx;
    endfunction

    pure virtual task run_test();
endclass

// ============================================================
// Basic Write — writes one word and checks agent memory + Fib
// ============================================================
class test_write extends ABC_TEST;
    test_params_t params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;     // value read from STATUS_REG
        trans_t t;               // transaction received from agent

        $display("\n========================================");
        $display("  TEST: Basic Write");
        $display("========================================");

        // Announce expected transaction
        sb.expect_transaction("WRITE", params.addr, params.data);

        // Step 1: Check that device is idle
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        // Step 2: Configure operation — address, command, data
        driver.write(8'h08, {3'b0, params.addr});  // ADDR_REG
        driver.write(8'h0C, {14'b0, params.cmd});   // CMD_REG
        driver.write(8'h10, params.data);            // DATA_REG

        // Step 3: Start operation
        driver.write(8'h04, 16'h1);   // CTRL_REG = START
        driver.write(8'h04, 16'h0);   // CTRL_REG = 0

        // Step 4: Wait for completion
        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        // Step 5: Get actual result from agent and verify
        test_class_mbx.get(t);
        sb.expect_write(t.addr, params.data, t.data);
        sb.check_fibonacci(t.addr, params.data, t.fib_sum);
    endtask
endclass

// ============================================================
// Basic Read — writes one word, then reads it back
// ============================================================
class test_read extends ABC_TEST;
    test_params_t wr_params;    // write parameters
    test_params_t rd_params;    // read parameters

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx,
                 test_params_t wr_params, test_params_t rd_params);
        super.new(driver, sb, test_class_mbx);
        this.wr_params = wr_params;
        this.rd_params = rd_params;
    endfunction

    task run_test();
        logic [15:0] status;           // STATUS_REG value
        logic [15:0] read_data;        // data read back from DATA_REG
        trans_t t;                     // transaction from agent (after write)

        $display("\n========================================");
        $display("  TEST: Basic Read (Write + Read)");
        $display("========================================");

        // --------------- Write phase ---------------
        sb.expect_transaction("WRITE", wr_params.addr, wr_params.data);
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before write");

        driver.write(8'h08, {3'b0, wr_params.addr});
        driver.write(8'h0C, {14'b0, wr_params.cmd});
        driver.write(8'h10, wr_params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, wr_params.data, t.data);
        sb.check_fibonacci(t.addr, wr_params.data, t.fib_sum);

        // --------------- Read phase ---------------
        sb.expect_transaction("READ", rd_params.addr, rd_params.data);
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before read");

        driver.write(8'h08, {3'b0, rd_params.addr});
        driver.write(8'h0C, {14'b0, rd_params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        driver.read(8'h10, read_data);
        sb.expect_read(rd_params.addr, rd_params.data, read_data);
    endtask
endclass

// ============================================================
// Stream Write — writes 4 words, checks agent memory + Fib
// ============================================================
class test_stream_write extends ABC_TEST;
    stream_test_params_t params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, stream_test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;     // STATUS_REG value
        trans_t t;               // transaction from agent

        $display("\n========================================");
        $display("  TEST: Stream Write (4 words)");
        $display("========================================");

        // Check idle
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        // Configure stream write
        driver.write(8'h08, {3'b0, params.addr});   // ADDR_REG
        driver.write(8'h0C, {14'b0, params.cmd});    // CMD_REG = STREAM_WRITE

        // Load 4 words into RAM via DATA_REG
        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_WRITE", params.addr, params.data[i]);
            driver.write(8'h10, params.data[i]);
        end

        // Start
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        // Wait for completion
        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        // Verify each word via agent mailbox
        for (int i = 0; i < 4; i++) begin
            test_class_mbx.get(t);
            sb.expect_write(t.addr, params.data[i], t.data);
            sb.check_fibonacci(t.addr, params.data[i], t.fib_sum);
        end
    endtask
endclass

// ============================================================
// Stream Read — writes 4 words first, then reads them back
// ============================================================
class test_stream_read extends ABC_TEST;
    stream_test_params_t params;

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, stream_test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;           // STATUS_REG value
        logic [15:0] read_data [0:3];  // array for 4 read-back words

        $display("\n========================================");
        $display("  TEST: Stream Read (4 words)");
        $display("========================================");

        // Check idle
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        // Configure stream read
        driver.write(8'h08, {3'b0, params.addr});   // ADDR_REG
        driver.write(8'h0C, {14'b0, params.cmd});    // CMD_REG = STREAM_READ

        // Start
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        // Wait for completion
        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        // Read 4 words from DATA_REG and compare with expected values
        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_READ", params.addr, params.data[i]);
            driver.read(8'h10, read_data[i]);
            sb.expect_read(params.addr, params.data[i], read_data[i]);
        end
    endtask
endclass

// ============================================================
// PSLVERR — checks that illegal APB accesses are blocked
// ============================================================
class test_pslverr extends ABC_TEST;
    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx);
        super.new(driver, sb, test_class_mbx);
    endfunction

    task run_test();
        logic [15:0] dummy;  // unused read-back value

        $display("\n========================================");
        $display("  TEST: PSLVERR (Error Protection)");
        $display("========================================");

        // Attempt write to STATUS_REG (read-only)
        driver.write(8'h00, 16'h0001);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: write to STATUS_REG blocked");
        else
            sb.fail("PSLVERR: write to STATUS_REG should be blocked");

        // Attempt read from CTRL_REG (write-only)
        driver.read(8'h04, dummy);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: read from CTRL_REG blocked");
        else
            sb.fail("PSLVERR: read from CTRL_REG should be blocked");

        // Attempt read from invalid address
        driver.read(8'h14, dummy);
        if (driver.vif.pslverr == 1'b1)
            sb.pass("PSLVERR: invalid address blocked");
        else
            sb.fail("PSLVERR: invalid address should be blocked");
    endtask
endclass

// ============================================================
// Write Cycle — write one word, then read Fib sum from 0x1F
// ============================================================
class test_write_cycle extends ABC_TEST;
    test_params_t params;
    logic [15:0] expected_fib;   // expected Fibonacci sum (from agent)

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;           // STATUS_REG value
        logic [15:0] fib_readback;     // value read from 0x1F
        trans_t t;                     // transaction from agent

        $display("\n========================================");
        $display("  TEST: Write Cycle (Write + Read Fib)");
        $display("========================================");

        // --------------- Write ---------------
        sb.expect_transaction("WRITE", params.addr, params.data);
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before write");

        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});
        driver.write(8'h10, params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, params.data, t.data);
        sb.check_fibonacci(t.addr, params.data, t.fib_sum);
        expected_fib = t.fib_sum;

        // --------------- Read Fibonacci sum from 0x1F ---------------
        $display("[TEST] Reading Fibonacci sum from 0x1F...");
        sb.expect_transaction("READ", 5'h1F, expected_fib);

        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before fib read");

        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib, fib_readback);
    endtask
endclass

// ============================================================
// Stream Write Cycle — stream write 4 words, then read Fib sum
// ============================================================
class test_stream_write_cycle extends ABC_TEST;
    stream_test_params_t params;
    logic [15:0] expected_fib [0:3];  // Fib sums for each word

    function new(drv_int driver, scoreboard sb, mailbox #(trans_t) test_class_mbx, stream_test_params_t params);
        super.new(driver, sb, test_class_mbx);
        this.params = params;
    endfunction

    task run_test();
        logic [15:0] status;           // STATUS_REG value
        logic [15:0] fib_readback;     // value read from 0x1F
        trans_t t;                     // transaction from agent

        $display("\n========================================");
        $display("  TEST: Stream Write Cycle (Write + Read Fib)");
        $display("========================================");

        // --------------- Stream Write ---------------
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        driver.write(8'h08, {3'b0, params.addr});
        driver.write(8'h0C, {14'b0, params.cmd});

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_WRITE", params.addr, params.data[i]);
            driver.write(8'h10, params.data[i]);
        end

        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            test_class_mbx.get(t);
            sb.expect_write(t.addr, params.data[i], t.data);
            sb.check_fibonacci(t.addr, params.data[i], t.fib_sum);
            expected_fib[i] = t.fib_sum;
        end

        // --------------- Read Fibonacci sum from 0x1F ---------------
        $display("[TEST] Reading Fibonacci sum from 0x1F...");
        sb.expect_transaction("READ", 5'h1F, expected_fib[3]);

        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before fib read");

        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib[3], fib_readback);
    endtask
endclass

// ============================================================
// Read Cycle — write, then read data + read Fib sum from 0x1F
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
        logic [15:0] status;           // STATUS_REG value
        logic [15:0] read_data;        // data read back from DATA_REG
        logic [15:0] fib_readback;     // value read from 0x1F
        logic [15:0] expected_fib;     // expected Fibonacci sum
        trans_t t;                     // transaction from agent

        $display("\n========================================");
        $display("  TEST: Read Cycle (Write + Read + Read Fib)");
        $display("========================================");

        // --------------- Write ---------------
        sb.expect_transaction("WRITE", wr_params.addr, wr_params.data);
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before write");

        driver.write(8'h08, {3'b0, wr_params.addr});
        driver.write(8'h0C, {14'b0, wr_params.cmd});
        driver.write(8'h10, wr_params.data);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        test_class_mbx.get(t);
        sb.expect_write(t.addr, wr_params.data, t.data);
        sb.check_fibonacci(t.addr, wr_params.data, t.fib_sum);
        expected_fib = t.fib_sum;

        // --------------- Read data ---------------
        sb.expect_transaction("READ", rd_params.addr, rd_params.data);
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before read");

        driver.write(8'h08, {3'b0, rd_params.addr});
        driver.write(8'h0C, {14'b0, rd_params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        driver.read(8'h10, read_data);
        sb.expect_read(rd_params.addr, rd_params.data, read_data);

        // --------------- Read Fibonacci sum from 0x1F ---------------
        $display("[TEST] Reading Fibonacci sum from 0x1F...");
        sb.expect_transaction("READ", 5'h1F, expected_fib);

        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before fib read");

        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib, fib_readback);
    endtask
endclass

// ============================================================
// Stream Read Cycle — stream write, stream read, read Fib sum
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
        logic [15:0] status;           // STATUS_REG value
        logic [15:0] read_data [0:3];  // array for 4 read-back words
        logic [15:0] fib_readback;     // value read from 0x1F
        logic [15:0] expected_fib;     // expected Fibonacci sum
        trans_t t;                     // transaction from agent

        $display("\n========================================");
        $display("  TEST: Stream Read Cycle (Write + Read + Read Fib)");
        $display("========================================");

        // --------------- Stream Write ---------------
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0");

        driver.write(8'h08, {3'b0, wr_params.addr});
        driver.write(8'h0C, {14'b0, wr_params.cmd});

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_WRITE", wr_params.addr, wr_params.data[i]);
            driver.write(8'h10, wr_params.data[i]);
        end

        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            test_class_mbx.get(t);
            sb.expect_write(t.addr, wr_params.data[i], t.data);
            sb.check_fibonacci(t.addr, wr_params.data[i], t.fib_sum);
            expected_fib = t.fib_sum;
        end

        // --------------- Stream Read ---------------
        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before stream read");

        driver.write(8'h08, {3'b0, rd_params.addr});
        driver.write(8'h0C, {14'b0, rd_params.cmd});
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        for (int i = 0; i < 4; i++) begin
            sb.expect_transaction("STREAM_READ", rd_params.addr, rd_params.data[i]);
            driver.read(8'h10, read_data[i]);
            sb.expect_read(rd_params.addr, rd_params.data[i], read_data[i]);
        end

        // --------------- Read Fibonacci sum from 0x1F ---------------
        $display("[TEST] Reading Fibonacci sum from 0x1F...");
        sb.expect_transaction("READ", 5'h1F, expected_fib);

        driver.read(8'h00, status);
        if (status[0] != 0) $error("FAIL: STATUS not 0 before fib read");

        driver.write(8'h08, 8'h1F);
        driver.write(8'h0C, 16'h0);
        driver.write(8'h04, 16'h1);
        driver.write(8'h04, 16'h0);

        do
            driver.read(8'h00, status);
        while (status[0] != 0);

        driver.read(8'h10, fib_readback);
        sb.expect_read(5'h1F, expected_fib, fib_readback);
    endtask
endclass
