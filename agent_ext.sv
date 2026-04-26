class agent_ext;
	logic [15:0] mem [0:31];
	mailbox mbx;
	
	function void write(
		input logic [4:0] addr,
		input logic [15:0] wdata
	);
		mem[addr] = wdata;
		mem[31] = fibonacci_sum(wdata);
	endfunction
	
	function logic [15:0] read(
		input logic [4:0] addr
	);
		return mem[addr];
	endfunction
	
	function logic [15:0] fibonacci_sum(
		 input logic [15:0] n
	);
		 logic [15:0] res;
		 logic [15:0] F1, F2, tmp;
		 int i;

		 if (n == 0) begin
			  $display("N should be >= 1, but is %0d.", n);
			  return 16'b0;
		 end
		 else if (n == 1) begin
			  return 16'b1;
		 end
		 else begin
			  F1  = 16'b1;
			  F2  = 16'b1; 
			  res = 16'b2; 
			  for (i = 3; i <= n; i++) begin
					tmp = F1 + F2;
					F1  = F2;
					F2  = tmp;
					res = res + F2;
			  end
			  return res;
		 end
	endfunction
	
	task run();
		forever begin
			trans_t trans = new();
			mbx.get(trans);
			if (trans.is_write)
				write(trans.addr, trans.data);
			else begin
				trans.data = read(trans.addr);
				mbx.put(trans);
			end	
		end
	endtask

endclass 