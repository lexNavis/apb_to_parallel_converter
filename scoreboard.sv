class scoreboard;
    int total, passed, failed;

    function new();
        total = 0;
        passed = 0;
        failed = 0;
    endfunction
	 
	 function automatic logic [15:0] fibonacci_sum(input logic [15:0] n);
    logic [15:0] res, F1, F2, tmp;
    if (n == 0) return 16'b0;
    if (n == 1) return 16'b1;
    F1 = 16'b1;
    F2 = 16'b1;
    res = 16'd2;
    for (int i = 3; i <= n; i++) begin
        tmp = F1 + F2;
        F1 = F2;
        F2 = tmp;
        res = res + F2;
    end
    return res;
endfunction

    function void expect_write(logic [15:0] data, logic [15:0] actual);
        total++;
        if (actual === data) begin
            $display("[SCOREBOARD] PASS: Write. Expected 0x%0h, got 0x%0h", data, actual);
            passed++;
        end else begin
            $display("[SCOREBOARD] FAIL: Write. Expected 0x%0h, got 0x%0h", data, actual);
            failed++;
        end
    endfunction

    function void expect_read(logic [15:0] expected, logic [15:0] actual);
        total++;
        if (actual === expected) begin
            $display("[SCOREBOARD] PASS: Read. Expected 0x%0h, got 0x%0h", expected, actual);
            passed++;
        end else begin
            $display("[SCOREBOARD] FAIL: Read. Expected 0x%0h, got 0x%0h", expected, actual);
            failed++;
        end
    endfunction

    function void report();
        $display("[SCOREBOARD] Total: %0d, Passed: %0d, Failed: %0d", total, passed, failed);
    endfunction
	 
	 
	 function void check_fibonacci(logic [15:0] n, logic [15:0] actual);
    logic [15:0] expected;
    expected = fibonacci_sum(n);
    total++;
    if (actual === expected) begin
        $display("[SCOREBOARD] PASS: Fibonacci sum for N=%0d. Expected 0x%0h, got 0x%0h", n, expected, actual);
        passed++;
    end else begin
        $display("[SCOREBOARD] FAIL: Fibonacci sum for N=%0d. Expected 0x%0h, got 0x%0h", n, expected, actual);
        failed++;
    end
endfunction
endclass