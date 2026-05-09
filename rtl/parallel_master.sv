module parallel_master (
    // Clock and reset
    input  logic        clk,
    input  logic        rst_n,

    // Control inputs from converter FSM
    input  logic        req_i,              // transaction request strobe
    input  logic [7:0]  addr_i,             // target address on external bus
    input  logic [1:0]  wr_i,               // [1]=stream mode, [0]=1=write, 0=read
    input  logic [15:0] wdata_i,            // write data from FSM

    // External bus handshake inputs (from slave)
    input  logic        ext_ready_i,        // slave ready strobe
    input  logic        ext_ack_i,          // slave acknowledgement
    input  logic [7:0]  ext_rdata_i,        // read data from slave

    // Status outputs to converter FSM
    output logic        done_o,             // transaction completed
    output logic        word_done_o,        // word completed (stream mode)
    output logic [15:0] rdata_o,            // read data to FSM

    // External bus outputs (to slave)
    output logic [7:0]  ext_addr_o,         // address bus
    output logic [1:0]  ext_cmd_o,          // command: 00=IDLE, 01=ADDR, 10=READ, 11=WRITE
    output logic [7:0]  ext_data_o,         // write data bus

    // Sideband outputs
    output logic        ext_stream_o,       // stream mode indicator (for testbench)
    output logic        ext_word_done_o,    // alias of word_done_o (for testbench)
    output logic        ext_tick_o          // debug: internal divided clock enable
);

    typedef enum logic [2:0] {
        IDLE,
        ADDR_PHASE,
        DATA_PHASE,
        WAIT_ACK
    } state_t;

    logic [2:0]  div_cnt;
    logic        ext_tick;               // divided clock enable (1 cycle every 7)
    logic        byte_cnt;               // byte index within a word (0=HIGH, 1=LOW)
    logic [1:0]  word_cnt;               // word index within a stream (0..3)
    logic        stream_mode;            // stream transaction flag
    state_t      state;
    logic [15:0] data_reg;               // accumulates received bytes during read
    logic        ready_seen;             // edge detector flag for ext_ready_i

    assign ext_word_done_o = word_done_o;
    assign ext_tick_o      = ext_tick;

    // ============================================
    // Clock divider — generates ext_tick every 7 clk cycles
    // ============================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt  <= 3'b0;
            ext_tick <= 1'b0;
        end else begin
            div_cnt  <= (div_cnt == 3'd6) ? 3'b0 : (div_cnt + 1'b1);
            ext_tick <= (div_cnt == 3'd6);
        end
    end

    // ============================================
    // Main FSM — operates on ext_tick (slow domain)
    // ============================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            data_reg    <= 16'b0;
            byte_cnt    <= 1'b0;
            word_cnt    <= 2'b0;
            stream_mode <= 1'b0;
            state       <= IDLE;
            done_o      <= 1'b0;
            word_done_o <= 1'b0;
            ready_seen  <= 1'b0;
        end else if (ext_tick) begin
            done_o <= 1'b0;                      // pulse done for one tick only

            case (state)

                // ------------------------------------------
                // IDLE — wait for transaction request
                // ------------------------------------------
                IDLE: begin
                    ready_seen <= 1'b0;
                    if (req_i) begin
                        stream_mode <= wr_i[1];
                        word_cnt    <= 2'b0;
                        byte_cnt    <= 1'b0;
                        state       <= ADDR_PHASE;
                    end
                end

                // ------------------------------------------
                // ADDR_PHASE — send address, wait for slave ready
                // ------------------------------------------
                ADDR_PHASE: begin
                    ready_seen <= 1'b0;
                    if (ext_ready_i) begin
                        state <= DATA_PHASE;
                    end
                end

                // ------------------------------------------
                // DATA_PHASE — transfer bytes
                // Write: proceeds immediately (master drives data)
                // Read:  waits for ext_ready_i strobe per byte
                // ------------------------------------------
                DATA_PHASE: begin
                    // Reset edge detector when ready is low
                    if (!ext_ready_i) begin
                        ready_seen <= 1'b0;
                    end

                    // Entry condition: always for write, edge-triggered for read
                    if (wr_i[0] || (ext_ready_i && !ready_seen)) begin
                        if (ext_ready_i && !ready_seen) begin
                            ready_seen <= 1'b1;       // mark this ready edge as handled
                        end

                        if (wr_i[0]) begin            // Write
                            if (byte_cnt == 1'b0) begin
                                byte_cnt <= 1'b1;     // sent HIGH, next is LOW
                            end else begin
                                byte_cnt <= 1'b0;     // sent LOW, word complete
                                state    <= WAIT_ACK;
                            end
                        end else begin                // Read
                            if (byte_cnt == 1'b0) begin
                                data_reg[15:8] <= ext_rdata_i;   // capture HIGH
                                byte_cnt <= 1'b1;
                            end else begin
                                data_reg[7:0]  <= ext_rdata_i;   // capture LOW
                                rdata_o        <= {data_reg[15:8], ext_rdata_i};
                                byte_cnt       <= 1'b0;
                                state          <= WAIT_ACK;
                            end
                        end
                    end
                end

                // ------------------------------------------
                // WAIT_ACK — word-level handshake
                // First tick: raise word_done
                // Then:       wait for ext_ack_i from slave
                // On ack:     advance to next word or finish
                // ------------------------------------------
                WAIT_ACK: begin
                    ready_seen <= 1'b0;
                    if (ext_ack_i) begin                     // slave acknowledged
                        word_done_o <= 1'b0;

                        if (!wr_i[0]) begin                  // read: finalize output
                            rdata_o <= data_reg;
                        end

                        if (stream_mode && (word_cnt < 2'd3)) begin  // more words in stream
                            word_cnt <= word_cnt + 1'b1;
                            state    <= DATA_PHASE;
                        end else begin                        // last word or single
                            word_cnt <= 2'b0;
                            done_o   <= 1'b1;
                            state    <= IDLE;
                        end
                    end else if (!word_done_o) begin          // first tick: signal word done
                        word_done_o <= 1'b1;
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end

    // ============================================
    // Combinational outputs — formed from state and counters
    // ============================================
    always_comb begin
        // Default assignments — prevent latches
        ext_addr_o   = addr_i;
        ext_stream_o = wr_i[1];
        ext_cmd_o    = 2'b00;
        ext_data_o   = 8'b00;

        case (state)
            ADDR_PHASE: begin
                ext_cmd_o  = 2'b01;              // ADDR command
                ext_addr_o = addr_i;
            end

            DATA_PHASE: begin
                // For stream mode, address increments per word
                ext_addr_o = stream_mode ? (addr_i + word_cnt) : addr_i;

                if (wr_i[0]) begin               // Write
                    ext_cmd_o  = 2'b11;           // WRITE command
                    ext_data_o = (byte_cnt == 1'b0) ? wdata_i[15:8] : wdata_i[7:0];
                end else begin                   // Read
                    ext_cmd_o  = 2'b10;           // READ command
                end
            end

            WAIT_ACK: begin
                ext_addr_o = stream_mode ? (addr_i + word_cnt) : addr_i;
                // Hold command to keep slave in transaction context
                ext_cmd_o  = wr_i[0] ? 2'b11 : 2'b10;
                if (wr_i[0])
                    ext_data_o = wdata_i[7:0];   // hold last byte for stability
            end

            default: begin                       // IDLE — all outputs to zero
                ext_cmd_o  = 2'b00;
                ext_addr_o = 8'b00;
                ext_data_o = 8'b00;
            end
        endcase
    end

endmodule