// ============================================================
// Scoreboard — verification result collector.
//
// Receives expected and actual transaction data from test
// classes and agent, compares them, counts pass/fail.
// Prints detailed log of each check and final summary.
// ============================================================
class scoreboard;
    int total, passed, failed;

    function new();
        total = 0; passed = 0; failed = 0;
    endfunction

    // ============================================
    // Generic pass/fail — updates counters and prints message
    // ============================================
    function void pass(string test_name);
        total++; passed++;
        $display("[SCOREBOARD] PASS: %s", test_name);
    endfunction

    function void fail(string test_name);
        total++; failed++;
        $display("[SCOREBOARD] FAIL: %s", test_name);
    endfunction

    // ============================================
    // Log expected transaction before its execution.
    // Helps to track what the test is about to do.
    // ============================================
    function void expect_transaction(string op, logic [4:0] addr, logic [15:0] data);
        $display("[SCOREBOARD] Expecting: %s addr=0x%0h, data=0x%0h", op, addr, data);
    endfunction

    // ============================================
    // Write check: compare data sent by processor
    // with data actually stored in agent memory.
    // ============================================
    function void expect_write(logic [4:0] addr, logic [15:0] data, logic [15:0] actual);
        string msg;
        msg = $sformatf("Write addr=0x%0h. Expected 0x%0h, got 0x%0h", addr, data, actual);
        if (actual === data) pass(msg); else fail(msg);
    endfunction

    // ============================================
    // Read check: compare data expected by processor
    // with data actually returned by agent.
    // ============================================
    function void expect_read(logic [4:0] addr, logic [15:0] expected, logic [15:0] actual);
        string msg;
        msg = $sformatf("Read addr=0x%0h. Expected 0x%0h, got 0x%0h", addr, expected, actual);
        if (actual === expected) pass(msg); else fail(msg);
    endfunction

    // ============================================
    // Fibonacci sum check: compute expected sum
    // for given N, compare with actual value from agent.
    // ============================================
    function void check_fibonacci(logic [4:0] addr, logic [15:0] n, logic [15:0] actual);
        string msg;
        logic [15:0] expected;
        expected = fibonacci_sum(n);
        msg = $sformatf("Fib  addr=0x%0h N=%0d. Expected 0x%0h, got 0x%0h", addr, n, expected, actual);
        if (actual === expected) pass(msg); else fail(msg);
    endfunction

    // ============================================
    // Fibonacci sum calculator:
    // sum of first n numbers in Fibonacci sequence.
    // Fib: 1, 1, 2, 3, 5, 8, 13, ...
    // For n=1 returns 1, n=2 returns 2, n=3 returns 4, etc.
    // ============================================
    function automatic logic [15:0] fibonacci_sum(input logic [15:0] n);
        logic [15:0] res, F1, F2, tmp;
        if (n == 0) return 16'b0;
        if (n == 1) return 16'b1;
        F1 = 16'b1; F2 = 16'b1; res = 16'd2;
        for (int i = 3; i <= n; i++) begin
            tmp = F1 + F2; F1 = F2; F2 = tmp; res = res + F2;
        end
        return res;
    endfunction

    // ============================================
    // Print final report with total/passed/failed
    // ============================================
    function void report();
        $display("[SCOREBOARD] Total: %0d, Passed: %0d, Failed: %0d", total, passed, failed);
        if (failed == 0)
            $display("[SCOREBOARD] ALL TESTS PASSED");
        else
            $display("[SCOREBOARD] %0d TEST(S) FAILED", failed);
    endfunction
endclass
