// ============================================================
// Converter FSM — Main Control Unit
// ============================================================
// Coordinates data flow between APB slave, Parallel master, and internal RAM.
// Supports four operation modes:
//   00 — Single read      01 — Single write
//   10 — Stream read (4 words)   11 — Stream write (4 words)
//
// Stream write: load 4 words into RAM via APB, then send via parallel master
// Stream read:  receive 4 words via parallel master into RAM, then unload via APB
// ============================================================

module converter_fsm (
    input  logic        clk,
    input  logic        rst_n,

    // APB slave interface — configuration and data from processor
    input  logic [7:0]  apb_addr_i,          // target address on external bus
    input  logic [15:0] apb_wdata_i,         // write data from processor
    input  logic [1:0]  apb_cmd_i,           // operation code
    input  logic        apb_start_req,       // pulse: start transaction
    input  logic        apb_data_written_o,  // pulse: DATA_REG written (load RAM)
    input  logic        apb_rdata_pop,       // pulse: processor read result (unload RAM)

    // APB slave readback
    output logic        apb_busy_o,          // converter busy flag
    output logic [15:0] apb_rdata_o,         // data returned to processor

    // Parallel master status inputs
    input  logic        parallel_done_i,     // transaction completed
    input  logic        parallel_word_done_i,// single word completed (stream)
    input  logic [15:0] parallel_rdata_i,    // received data from external bus

    // Parallel master control outputs
    output logic        parallel_req_o,      // request external transaction
    output logic [7:0]  parallel_addr_o,     // external bus address
    output logic [1:0]  parallel_cmd_o,      // operation code for master
    output logic [15:0] parallel_wdata_o,    // data to send to external bus

    // Internal RAM interface
    input  logic [15:0] ram_rdata,           // data read from RAM
    output logic [1:0]  ram_addr,            // RAM word address (0..3)
    output logic [15:0] ram_wdata,           // data to write to RAM
    output logic        ram_wr_en            // RAM write strobe
);

    // ============================================
    // State enumeration
    // ============================================
    typedef enum logic [3:0] {
        IDLE,
        RAM_STREAM_WRITE,       // store one word into RAM (stream write setup)
        RAM_STREAM_READ_ADDR,   // set RAM read address for stream result unload
        RAM_STREAM_READ_DATA,   // read RAM word, wait for APB pop
        EXT_SINGLE_HANDLE,      // handle single-word external transaction
        EXT_STREAM_PREPARE,     // prepare RAM before stream word
        EXT_STREAM_HANDLE,      // process one word of a stream transaction
        EXT_STREAM_WAIT,        // wait for final parallel_done
        EXT_STREAM_WAIT_ACK,    // wait for word_done deassertion
        DONE                    // cleanup and return to IDLE
    } state_t;

    state_t state;
    state_t next_state_after_ack;  // return point after WAIT_ACK

    // ============================================
    // Counters
    // ============================================
    logic [1:0] word_cnt;      // word index within current stream (0..3)
    logic [1:0] load_cnt;      // words loaded into RAM for stream write
    logic [1:0] unload_cnt;    // words read back from RAM after stream read

    // ============================================
    // Main FSM
    // ============================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= IDLE;
            word_cnt   <= 2'b0;
            load_cnt   <= 2'b0;
            unload_cnt <= 2'b0;
        end
        else begin
            case (state)

                // ------------------------------------------
                // IDLE — wait for APB command or data write
                // ------------------------------------------
                IDLE: begin
                    next_state_after_ack <= IDLE;
                    if (apb_data_written_o)
                        state <= RAM_STREAM_WRITE;          // loading stream data
                    else if (apb_start_req) begin
                        case (apb_cmd_i)
                            2'b00, 2'b01: state <= EXT_SINGLE_HANDLE;  // single read/write
                            2'b10, 2'b11: state <= EXT_STREAM_PREPARE;  // stream read/write
                            default:      state <= IDLE;
                        endcase
                    end
                end

                // ------------------------------------------
                // RAM_STREAM_WRITE — buffer one word into RAM
                // ------------------------------------------
                RAM_STREAM_WRITE: begin
                    ram_addr  <= load_cnt;
                    ram_wdata <= apb_wdata_i;
                    ram_wr_en <= 1'b1;
                    load_cnt  <= load_cnt + 1'b1;
                    state     <= IDLE;
                end

                // ------------------------------------------
                // RAM_STREAM_READ_ADDR — set RAM address for unload
                // ------------------------------------------
                RAM_STREAM_READ_ADDR: begin
                    parallel_req_o <= 1'b0;                // ensure master is idle
                    ram_wr_en     <= 1'b0;
                    ram_addr      <= unload_cnt;
                    state         <= RAM_STREAM_READ_DATA;
                end

                // ------------------------------------------
                // RAM_STREAM_READ_DATA — read RAM and wait for APB pop
                // ------------------------------------------
                RAM_STREAM_READ_DATA: begin
                    apb_rdata_o <= ram_rdata;
                    if (apb_rdata_pop) begin
                        if (unload_cnt == 2'd3) begin       // last word unloaded
                            unload_cnt <= 2'd0;
                            state      <= DONE;
                        end else begin
                            unload_cnt <= unload_cnt + 1'b1;
                            state      <= RAM_STREAM_READ_ADDR;
                        end
                    end
                end

                // ------------------------------------------
                // EXT_SINGLE_HANDLE — single-word transaction
                // ------------------------------------------
                EXT_SINGLE_HANDLE: begin
                    apb_busy_o      <= 1;
                    parallel_req_o  <= 1;
                    parallel_addr_o <= apb_addr_i;

                    if (apb_cmd_i[0] == 1'b1) begin         // write
                        parallel_cmd_o   <= 1;
                        parallel_wdata_o <= apb_wdata_i;
                    end else begin                          // read
                        parallel_cmd_o <= 0;
                    end

                    if (parallel_done_i) begin              // transaction finished
                        parallel_req_o <= 0;
                        if (apb_cmd_i[0] == 1'b0)          // read: capture result
                            apb_rdata_o <= parallel_rdata_i;
                        state <= DONE;
                    end
                end

                // ------------------------------------------
                // EXT_STREAM_PREPARE — set up RAM before stream word
                // ------------------------------------------
                EXT_STREAM_PREPARE: begin
                    apb_busy_o <= 1'b1;
                    ram_wr_en  <= 1'b0;
                    if (apb_cmd_i[0] == 1'b1)               // write: select RAM word
                        ram_addr <= word_cnt;
                    state <= EXT_STREAM_HANDLE;
                end

                // ------------------------------------------
                // EXT_STREAM_HANDLE — process one stream word
                // ------------------------------------------
                EXT_STREAM_HANDLE: begin
                    apb_busy_o <= 1'b1;
                    ram_wr_en  <= 1'b0;

                    if (!parallel_req_o) begin              // assert request once
                        parallel_req_o  <= 1'b1;
                        parallel_cmd_o  <= apb_cmd_i;
                        parallel_addr_o <= apb_addr_i;
                    end

                    if (apb_cmd_i[0] == 1'b1)               // write: provide data from RAM
                        parallel_wdata_o <= ram_rdata;

                    if (parallel_word_done_i) begin          // word completed
                        if (apb_cmd_i[0] == 1'b0) begin     // read: store received data to RAM
                            ram_wr_en <= 1'b1;
                            ram_addr  <= word_cnt;
                            ram_wdata <= parallel_rdata_i;
                        end

                        // Plan next state after ack deassertion
                        if (word_cnt == 2'd3)               // last word
                            next_state_after_ack <= EXT_STREAM_WAIT;
                        else begin                          // more words
                            word_cnt <= word_cnt + 1'b1;
                            next_state_after_ack <= EXT_STREAM_PREPARE;
                        end

                        state <= EXT_STREAM_WAIT_ACK;
                    end
                end

                // ------------------------------------------
                // EXT_STREAM_WAIT — wait for final parallel_done
                // ------------------------------------------
                EXT_STREAM_WAIT: begin
                    if (parallel_done_i) begin
                        parallel_req_o <= 1'b0;
                        if (apb_cmd_i[0] == 1'b0) begin     // stream read done — unload RAM
                            apb_busy_o <= 1'b0;
                            word_cnt   <= 2'b0;
                            unload_cnt <= 2'd0;
                            state      <= RAM_STREAM_READ_ADDR;
                        end else begin                      // stream write done
                            state <= DONE;
                        end
                    end
                end

                // ------------------------------------------
                // EXT_STREAM_WAIT_ACK — wait for word_done to deassert
                // ------------------------------------------
                EXT_STREAM_WAIT_ACK: begin
                    apb_busy_o <= 1'b1;
                    if (!parallel_word_done_i) begin        // ack handshake complete
                        ram_wr_en <= 1'b0;
                        state     <= next_state_after_ack;
                    end
                end

                // ------------------------------------------
                // DONE — cleanup all outputs, return to IDLE
                // ------------------------------------------
                DONE: begin
                    apb_busy_o       <= 1'b0;
                    parallel_req_o   <= 1'b0;
                    parallel_cmd_o   <= 1'b0;
                    parallel_addr_o  <= 8'h00;
                    parallel_wdata_o <= 16'h0000;
                    ram_wr_en        <= 1'b0;
                    ram_wdata        <= 16'h0000;
                    word_cnt         <= 2'b0;
                    load_cnt         <= 2'b0;
                    state            <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end

endmodule
