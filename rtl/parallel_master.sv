	module parallel_master (
		input  logic        clk,
		input  logic        rst_n,
		input  logic        req_i,
		input  logic [7:0]  addr_i,
		input  logic [1:0]  wr_i,          // [1]=stream, [0]=direction (1=write,0=read)
		input  logic [15:0] wdata_i,
		input  logic        ext_ready_i,
		input  logic        ext_ack_i,
		input  logic [7:0]  ext_rdata_i,

		output logic        done_o,
		output logic        word_done_o,
		output logic [15:0] rdata_o,
		output logic [7:0]  ext_addr_o,
		output logic [1:0]  ext_cmd_o,
		output logic [7:0]  ext_data_o,
		output logic        ext_stream_o,
		output logic        ext_word_done_o
	);

		typedef enum logic [2:0] {
			IDLE,
			ADDR_PHASE,
			DATA_PHASE,
			WAIT_ACK
		} state_t;

		logic [2:0]  div_cnt;
		logic        ext_tick;
		logic        byte_cnt;
		logic [1:0]  word_cnt;
		logic        stream_mode;
		state_t      state;
		logic [15:0] data_reg;
		logic ready_seen;

		// Новый флаг для удержания word_done_o до получения ack
		logic word_done_latched;
		
		assign ext_word_done_o = word_done_o;

		// Clock divider
		always_ff @(posedge clk or negedge rst_n) begin
			if (!rst_n) begin
				div_cnt  <= 3'b0;
				ext_tick <= 1'b0;
			end else begin
				div_cnt  <= (div_cnt == 3'd6) ? 3'b0 : (div_cnt + 1'b1);
				ext_tick <= (div_cnt == 3'd6);
			end
		end

		// Main FSM
		always_ff @(posedge clk or negedge rst_n) begin
			if (!rst_n) begin
				data_reg <= 16'b0;
				byte_cnt <= 1'b0;
				word_cnt <= 2'b0;
				stream_mode <= 1'b0;
				state <= IDLE;
				done_o <= 1'b0;
				word_done_o <= 1'b0;
				word_done_latched <= 1'b0;
				ready_seen <= 1'b0;
			end else if (ext_tick) begin
				// Сброс импульсных сигналов
				done_o <= 1'b0; // Сбрасываем done, если он был

				case (state)
					IDLE: begin
						ready_seen <= 1'b0;
						if (req_i) begin
							stream_mode <= wr_i[1];
							word_cnt <= 2'b0;
							byte_cnt <= 1'b0;
							state <= ADDR_PHASE;
						end
					end

					ADDR_PHASE: begin
						ready_seen <= 1'b0;
						if (ext_ready_i) begin
							state <= DATA_PHASE;
						end
					end

					DATA_PHASE: begin
						if (!ext_ready_i) begin
							ready_seen <= 1'b0;
						end
						
						// Write: заходим сразу. Read: ждём ready и фронта
						if (wr_i[0] || (ext_ready_i && !ready_seen)) begin
							if (ext_ready_i && !ready_seen) begin
								ready_seen <= 1'b1;
							end
							
							//$display("[%0t] MASTER: DATA_PHASE, wr_i[0]=%0d, byte_cnt=%0d, word_cnt=%0d", 
									 //$time, wr_i[0], byte_cnt, word_cnt);
							
							if (wr_i[0]) begin  // Write
								if (byte_cnt == 1'b0) begin
									byte_cnt <= 1'b1;
								end else begin
									byte_cnt <= 1'b0;
									state <= WAIT_ACK;
								end
							end else begin  // Read
								if (byte_cnt == 1'b0) begin
									data_reg[15:8] <= ext_rdata_i;
									//$display("[%0t] MASTER: read HIGH byte = 0x%0h", $time, ext_rdata_i);
									byte_cnt <= 1'b1;
								end else begin
									data_reg[7:0] <= ext_rdata_i;
									//$display("[%0t] MASTER: read LOW byte = 0x%0h, full = 0x%0h", $time, ext_rdata_i, {data_reg[15:8], ext_rdata_i});
									rdata_o <= {data_reg[15:8], ext_rdata_i};
									byte_cnt <= 1'b0;
									state <= WAIT_ACK;
								end
							end
						end
					end

					WAIT_ACK: begin
						ready_seen <= 1'b0;
						if (ext_ack_i) begin
							word_done_latched <= 1'b0;
							word_done_o <= 1'b0;
							
							if (!wr_i[0]) begin
								rdata_o <= data_reg;
							end
							
							if (stream_mode && (word_cnt < 2'd3)) begin
								word_cnt <= word_cnt + 1'b1;
								state <= DATA_PHASE;
							end else begin
								word_cnt <= 2'b0;
								done_o <= 1'b1;
								state <= IDLE;
							end
						end else if (!word_done_latched) begin
							word_done_o <= 1'b1;
							word_done_latched <= 1'b1;
						end
					end

					default: state <= IDLE;
				endcase
			end
		end

		// Combinational output
		always_comb begin
			ext_cmd_o  = 2'b00;
			ext_addr_o = addr_i;
			ext_data_o = 8'b0;
			ext_stream_o = wr_i[1];

			case (state)
				ADDR_PHASE: begin
					ext_cmd_o  = 2'b01;
					ext_addr_o = addr_i;
				end

				DATA_PHASE: begin
					if (stream_mode) begin
						ext_addr_o = addr_i + word_cnt;
					end else begin
						ext_addr_o = addr_i;
					end
					
					if (wr_i[0]) begin  // Write
						ext_cmd_o  = 2'b11;
						ext_data_o = (byte_cnt == 1'b0) ? wdata_i[15:8] : wdata_i[7:0];
						//$display("[%0t] MASTER: COMB DATA_PHASE WRITE byte_cnt=%0d, ext_data=0x%0h, word_cnt=%0d", 
								 //$time, byte_cnt, ext_data_o, word_cnt);
					end else begin  // Read
						ext_cmd_o  = 2'b10;
					end
				end
				
				WAIT_ACK: begin
					if (stream_mode) begin
						ext_addr_o = addr_i + word_cnt;
					end else begin
						ext_addr_o = addr_i;
					end
					// Удерживаем последние данные/команду на шине для отладки
					if (wr_i[0]) begin
						ext_cmd_o  = 2'b11;
						// Показываем младший байт, который был только что передан
						ext_data_o = wdata_i[7:0];
					end else begin
						ext_cmd_o  = 2'b10;
					end
				end
				default: begin
					ext_cmd_o  = 2'b00;
					ext_addr_o = addr_i;
					ext_data_o = 8'b0;
				end
			endcase
		end

	endmodule