module converter_fsm (
    input logic clk,
    input logic rst_n,
    
    input logic [7:0] apb_addr_i,
    input logic [15:0] apb_wdata_i,
    input logic [1:0] apb_cmd_i,
    input logic apb_start_req,
    input logic apb_data_written_o,
    input logic apb_rdata_valid,
    input logic apb_rdata_pop,
    
    output logic apb_busy_o,
    
    output logic parallel_req_o,
    output logic [7:0] parallel_addr_o,
    output logic parallel_wr_o,
    output logic [15:0] parallel_wdata_o,
    output logic [15:0] readback_data,
    
    input logic parallel_done_i,
    input logic [15:0] parallel_rdata_i,
    
    output logic [1:0] ram_addr,
    output logic [15:0] ram_wdata,
    output logic ram_wr_en,
    input logic [15:0] ram_rdata
);
	typedef enum logic [3:0] {
		 IDLE,
		 RAM_STREAM_WRITE,
		 RAM_STREAM_READ_ADDR,
		 RAM_STREAM_READ_DATA,
		 EXT_WRITE,
		 EXT_READ,
		 EXT_STREAM_HANDLE,
		 EXT_STREAM_WAIT,
		 DONE
	} state_t;
		 
    state_t state;
	 
    logic [1:0]  word_cnt;
    logic [1:0]  load_cnt;
    logic [1:0]  unload_cnt;
    
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            word_cnt <= 2'b0;
            load_cnt <= 2'b0;
            unload_cnt <= 2'b0;
        end
        else begin
            case(state)
				 IDLE: begin
					  apb_busy_o      <= 1'b0;
					  parallel_req_o  <= 1'b0;
					  parallel_wr_o   <= 1'b0;
					  parallel_addr_o <= 8'h00;
					  parallel_wdata_o<= 16'h0000;
					  ram_wr_en       <= 1'b0;
					  ram_wdata       <= 16'h0000;

					  if (apb_data_written_o)
							state <= RAM_STREAM_WRITE;
					  else if (apb_start_req) begin
							 case (apb_cmd_i)
								  2'b00			:   state <= EXT_READ;
								  2'b01			:   state <= EXT_WRITE;
								  2'b10, 2'b11	:   state <= EXT_STREAM_HANDLE;
								  default: state <= IDLE;
							 endcase
						end
				 end

				 RAM_STREAM_WRITE: begin
					  ram_addr <= load_cnt;
					  ram_wdata <= apb_wdata_i;
					  ram_wr_en <= 1'b1;
					  load_cnt <= load_cnt + 1'b1;
					  state <= IDLE;
				 end

				 RAM_STREAM_READ_ADDR: begin
					  ram_wr_en <= 1'b0;
					  ram_addr <= unload_cnt;
					  state <= RAM_STREAM_READ_DATA;
				 end

				 RAM_STREAM_READ_DATA: begin
					  ram_wr_en <= 1'b0;
					  readback_data <= ram_rdata;
					  if (apb_rdata_pop) begin
							if (unload_cnt == 2'd3) begin
								 unload_cnt <= 2'd0;
								 state <= DONE;
							end else begin
								 unload_cnt <= unload_cnt + 1'b1;
								 state <= RAM_STREAM_READ_ADDR;
							end
					  end
				 end

				 EXT_WRITE: begin
					  apb_busy_o <= 1;
					  if (!parallel_req_o) begin
							parallel_req_o <= 1;
							parallel_wr_o <= 1;
							parallel_addr_o <= apb_addr_i;
							parallel_wdata_o <= apb_wdata_i;
					  end

					  if (parallel_done_i) begin
							parallel_req_o <= 0;
							state <= DONE;
					  end
				 end

				 EXT_READ: begin
					  apb_busy_o <= 1;
					  parallel_req_o <= 1;
					  parallel_wr_o <= 0;
					  parallel_addr_o <= apb_addr_i;
					  if (parallel_done_i) begin
							parallel_req_o <= 0;
							readback_data <= parallel_rdata_i;
							state <= DONE;
					  end
				 end

				EXT_STREAM_HANDLE: begin
					 apb_busy_o <= 1'b1;
					 ram_addr   <= word_cnt;
					 ram_wr_en  <= 1'b0;

					 if (parallel_done_i) begin
						  parallel_req_o <= 1'b0;
						  state <= EXT_STREAM_WAIT;
					 end else if (!parallel_req_o) begin
						  parallel_req_o  <= 1'b1;
						  parallel_addr_o <= apb_addr_i + word_cnt;
						  if (apb_cmd_i[0] == 1'b1) begin
								parallel_wr_o    <= 1'b1;
								parallel_wdata_o <= ram_rdata;
						  end else begin
								parallel_wr_o    <= 1'b0;
						  end
					 end
				end

				 EXT_STREAM_WAIT: begin
					  parallel_req_o <= 1'b0;
					  if (!parallel_done_i) begin
							if (word_cnt == 2'd3) begin
								 state <= DONE;
							end else begin
								 apb_busy_o <= 1'b1;
								 ram_wr_en  <= 1'b0;
								 word_cnt   <= word_cnt + 1'b1;
								 state      <= EXT_STREAM_HANDLE;
							end
					  end
				 end

				 DONE: begin
					  apb_busy_o <= 1'b0;
					  parallel_req_o <= 0;
					  ram_wr_en <= 1'b0;
					  word_cnt <= 2'b0;
					  load_cnt <= 2'b0;
					  state <= IDLE;
				 end
			endcase
		end
    end
	
    always_ff @(posedge clk) begin
        if (state == DONE && apb_cmd_i == 2'b10) begin
            unload_cnt <= 2'd0;
            state <= RAM_STREAM_READ_ADDR;
        end
    end
	 
endmodule
