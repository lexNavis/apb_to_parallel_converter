//============================================================
// Agent - external device model
// - 32-word memory, Fibonacci sum calculator
// - Communicates with driver (drv_ext_mbx) and test classes (test_class_mbx)
//============================================================
class agent_ext;
	// Agent memory consists of two parts:
	// first half for input data,
	// second half for output data.
	// Since we have Fibonacci sum as output,
	// we use only 0..15 for input and 31 for output.
    logic [15:0] mem [0:31];
	// Mailbox used for communication with external driver.
	// Agent receives the command from driver and sends
	// relevant data back (read operation)
    mailbox #(trans_t) drv_ext_mbx;   
	// Mailbox used for communication with test_class objects.
	// Agent sends actual written/read data to test_class, so
	// test_class object can compare expected and actual data 
	// in scoreboard.
    mailbox #(trans_t) test_class_mbx;
	
	// Connecting class with driver and test_class via external mailbox
	function new(mailbox #(trans_t) drv_ext_mbx, mailbox #(trans_t) test_class_mbx);
		this.drv_ext_mbx = drv_ext_mbx;
		this.test_class_mbx = test_class_mbx;
	endfunction

    // Write operation:
	// Save input data in memory via <addr> address
	// Calculate fibonacci sum using <wdata> value
	// Save the sum in 31 cell of local mem
	// Create transaction for test_class
    task write(input logic [4:0] addr, input logic [15:0] wdata);
        trans_t t;
        mem[addr] = wdata;
        mem[31] = fibonacci_sum(wdata);
        t = new();
        t.wr_en = 1'b1;
        t.addr = addr;
        t.data = wdata;
        t.fib_sum = mem[31];
		// Send written input/output data to test_class
        test_class_mbx.put(t);
    endtask

    // Read operation:
	// Create transaction for test_class
	// Save read input data via <addr> address in transaction
	// Save the sum in transaction
    task read(input logic [4:0] addr, output logic [15:0] data);
        trans_t t;
        data = mem[addr];
        t = new();
        t.wr_en = 1'b0;
        t.addr = addr;
        t.data = data;
        t.fib_sum = mem[31];
        test_class_mbx.put(t);
    endtask

    // Fibonacci sum: sum of first n Fibonacci numbers
    function logic [15:0] fibonacci_sum(input logic [15:0] n);
        logic [15:0] res, F1, F2, tmp;
        int i;
		// Return constant result for N = 0, 1, 2
        if (n == 0) begin
            $display("N should be >= 1, but is %0d.", n);
            return 16'b0;
        end else if (n == 1) begin
            return 16'b1;
        end else begin
			// First two fibonacci numbers are constant
			// and shouldn't be counted in a loop
            F1  = 16'b1;
            F2  = 16'b1;
            res = 16'd2;
            for (i = 3; i <= n; i++) begin
			// |------<-----<--------|
			// V---F1->--F2->--tmp->-A
                tmp = F1 + F2;
                F1  = F2;
                F2  = tmp;
                res = res + F2;
            end
            return res;
        end
    endfunction

    // Main loop: receive transactions from driver, process write/read
    task run();
        forever begin
            trans_t trans;
            drv_ext_mbx.get(trans);
            if (trans.wr_en)
                write(trans.addr, trans.data);
            else begin
                read(trans.addr, trans.data);
                drv_ext_mbx.put(trans);
            end
        end
    endtask
endclass