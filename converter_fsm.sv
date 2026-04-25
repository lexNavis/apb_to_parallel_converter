module converter_fsm (
	input logic clk,
	input logic rst_n,
	
	// From/To apb_slave
	input logic [7:0] apb_addr_i,
	input logic [15:0] apb_wdata_i,
	input logic [1:0] apb_cmd_i,
	input logic apb_start_req,
	input logic apb_data_written_o,
	
	output logic apb_busy_o,
	
	// Parallel_master
	output logic parallel_req_o,
	output logic [7:0] parallel_addr_o,
	output logic parallel_wr_o,
	output logic [15:0] parallel_wdata_o,
	output logic [15:0] readback_data,
	
	input logic parallel_done_i,
	input logic [15:0] parallel_rdata_i,
	
	// Converter_ram
	// Address bus (4 cells -> 2 bits)
   output logic [1:0] ram_addr,
   // Write data bus (16 bits word)
   output logic [15:0] ram_wdata,
   // Write enable signal (1 = write, 0 = read)
   output logic ram_wr_en,
   // Read data bus (16 bits word)
   input logic [15:0] ram_rdata
	
);
	typedef enum logic [3:0] {
    IDLE,
    LOAD_STREAM,        // приём потоковых данных в ОЗУ (до START)
    EXEC_WRITE,         // обычная запись (1 слово)
    EXEC_READ,          // обычное чтение (1 слово)
    EXEC_STREAM_WRITE,  // потоковая запись (4 слова из ОЗУ)
    EXEC_STREAM_READ,   // потоковое чтение (4 слова в ОЗУ)
	 STREAM_NEXT_WRITE,
	 STREAM_NEXT_READ,
    DONE
	} state_t;
	
	state_t state;
	
	logic [7:0]		addr_reg;
	logic [15:0]	data_reg;
	logic [1:0] 	cmd_reg;
	logic [1:0]  	word_cnt;
	
	always_ff@(posedge clk or negedge rst_n) begin
		if (!rst_n) begin
			state <= IDLE;
			addr_reg <= 8'b0;
			data_reg <= 16'b0;
			cmd_reg <= 2'b0;
			word_cnt <= 2'b0;
		end
		else begin
			case(state)
				IDLE: begin
					// Значения по умолчанию
					apb_busy_o      <= 1'b0;
					parallel_req_o  <= 1'b0;
					parallel_wr_o   <= 1'b0;
					parallel_addr_o <= 8'h00;
					parallel_wdata_o<= 16'h0000;
					ram_wr_en       <= 1'b0;
					ram_addr        <= 2'b00;
					ram_wdata       <= 16'h0000;
					
					if (apb_data_written_o)
						state <= LOAD_STREAM;
					else if (apb_start_req) begin
						case (apb_cmd_i)
						  2'b00: state <= EXEC_READ;
						  2'b01: state <= EXEC_WRITE;
						  2'b10: state <= EXEC_STREAM_READ;
						  2'b11: state <= EXEC_STREAM_WRITE;
						  default: state <= IDLE;
						endcase
					end
				end
				LOAD_STREAM: begin
					ram_addr <= word_cnt;
					ram_wdata <= apb_wdata_i;
					ram_wr_en <= 1'b1;
					word_cnt <= word_cnt + 1'b1;
					state <= IDLE;
				end
				EXEC_WRITE: begin
					apb_busy_o <= 1;
					if (!parallel_done_i) parallel_req_o <= 1;
					parallel_wr_o <= 1;
					parallel_addr_o <= apb_addr_i;
					parallel_wdata_o <= apb_wdata_i;
					
					if (parallel_done_i) begin
						parallel_req_o <= 0;
						state <= DONE;
					end
				end
				EXEC_READ: begin
					apb_busy_o <= 1;
					parallel_req_o <= 1;
					parallel_wr_o <= 0;
					parallel_addr_o <= apb_addr_i;
					if (parallel_done_i) begin
						parallel_req_o <= 0;
						data_reg <= parallel_rdata_i;
						state <= DONE;
					end
				end
				EXEC_STREAM_WRITE: begin
					 apb_busy_o <= 1'b1;
					 ram_addr   <= word_cnt;
					 ram_wr_en  <= 1'b0;

					if (parallel_done_i) begin
						 parallel_req_o <= 1'b0;
						 state <= STREAM_NEXT_WRITE;
					end else if (!parallel_req_o) begin
						 // Мастер ещё не запущен — запускаем
						 parallel_req_o   <= 1'b1;
						 parallel_wr_o    <= 1'b1;
						 parallel_addr_o  <= apb_addr_i + word_cnt;
						 parallel_wdata_o <= ram_rdata;
					end
				end
				
				EXEC_STREAM_READ: begin
					 apb_busy_o <= 1'b1;
					 ram_addr   <= word_cnt;
					 ram_wr_en  <= 1'b0;

					 if (parallel_done_i) begin
						  parallel_req_o <= 1'b0;
						  ram_wdata <= parallel_rdata_i;
						  ram_wr_en <= 1'b1;
						  state <= STREAM_NEXT_READ;
					 end else if (!parallel_req_o) begin
						  parallel_req_o  <= 1'b1;
						  parallel_wr_o   <= 1'b0;
						  parallel_addr_o <= apb_addr_i + word_cnt;
					 end
				end

				STREAM_NEXT_WRITE: begin
					 parallel_req_o <= 1'b0;
					 if (!parallel_done_i) begin
						  if (word_cnt == 2'd3) begin
								state <= DONE;
						  end else begin
								apb_busy_o <= 1'b1;
								ram_wr_en  <= 1'b0;
								ram_addr   <= word_cnt + 1'b1;
								word_cnt   <= word_cnt + 1'b1;
								state      <= EXEC_STREAM_WRITE;
						  end
					 end
				end
				
				STREAM_NEXT_READ: begin
					 parallel_req_o <= 1'b0;
					 if (!parallel_done_i) begin
						  if (word_cnt == 2'd3) begin
								state <= DONE;
						  end else begin
								apb_busy_o <= 1'b1;
								ram_wr_en  <= 1'b0;
								ram_addr   <= word_cnt + 1'b1;
								word_cnt   <= word_cnt + 1'b1;
								state      <= EXEC_STREAM_READ;
						  end
					 end
				end
				DONE: begin
					 apb_busy_o <= 1'b0;
					 word_cnt   <= 2'b0;
					 parallel_req_o <= 0;
					 state      <= IDLE;
				end				
		endcase
		end
	end
	
	always_comb begin
		readback_data = data_reg;
	end
	
	

endmodule