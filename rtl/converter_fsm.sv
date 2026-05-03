// ============================================================
// Converter FSM — main control unit.
// Manages data flow between:
// APB slave (configuration, data to send, readback)
// Parallel master (external serial-parallel interface)
// Internal RAM (stream data storage, 4 x 16-bit words)
//
// Operation modes (from apb_cmd_i):
//   00 — single read
//   01 — single write
//   10 — stream read  (4 words)
//   11 — stream write (4 words)
//
// Stream write flow:
//   RAM_STREAM_WRITE (4x) -> START -> EXT_STREAM_PREP -> EXT_STREAM_HANDLE -> EXT_STREAM_WAIT -> DONE
// Stream read flow:
//   START -> EXT_STREAM_PREP -> EXT_STREAM_HANDLE -> EXT_STREAM_WAIT -> RAM_STREAM_READ_ADDR -> RAM_STREAM_READ_DATA -> DONE
// ============================================================
module converter_fsm (
    // Clock and reset
    input logic         clk,
    input logic         rst_n,

    // APB slave interface (configuration and data)
    input logic [7:0]   apb_addr_i,          // external address for parallel bus
    input logic [15:0]  apb_wdata_i,         // write data from processor
    input logic [1:0]   apb_cmd_i,           // operation code
    input logic         apb_start_req,       // start pulse from processor
    input logic         apb_data_written_o,  // data written to DATA_REG strobe
    input logic         apb_rdata_pop,       // read done pulse (for stream unload)

    // APB slave readback
    output logic        apb_busy_o,          // converter busy status
    output logic [15:0] apb_rdata_o,         // data to return to processor

    // Parallel master status
    input logic         parallel_done_i,     // external transaction completed
    input logic [15:0]  parallel_rdata_i,    // data received from external bus

    // Parallel master control
    output logic        parallel_req_o,      // request external transaction
    output logic [7:0]  parallel_addr_o,     // external address
    output logic        parallel_wr_o,       // 1 = write, 0 = read
    output logic [15:0] parallel_wdata_o,    // data to send to external bus

    // Internal RAM interface
    input logic [15:0]  ram_rdata,           // data read from RAM
    output logic [1:0]  ram_addr,            // RAM address (0..3)
    output logic [15:0] ram_wdata,           // data to write to RAM
    output logic        ram_wr_en            // RAM write enable
);

    // ============================================
    // FSM state enumeration
    // ============================================
    typedef enum logic [3:0] {
        IDLE,
        RAM_STREAM_WRITE,        // store one word into RAM (stream write loading)
        RAM_STREAM_READ_ADDR,    // set RAM address for readback
        RAM_STREAM_READ_DATA,    // read word from RAM, wait for pop, advance counter
        EXT_SINGLE_HANDLE,       // single external transaction (read or write)
        EXT_STREAM_PREP,         // set RAM address before stream transaction
        EXT_STREAM_HANDLE,       // execute one word of stream transaction
        EXT_STREAM_WAIT,         // wait for parallel_done to deassert
        DONE                     // cleanup outputs and return to IDLE
    } state_t;

    state_t state;

    // ============================================
    // Internal counters
    // ============================================
    logic [1:0] word_cnt;        // counts words in current stream (0..3)
    logic [1:0] load_cnt;        // counts words loaded into RAM before stream write
    logic [1:0] unload_cnt;      // counts words read back from RAM after stream read

    // ============================================
    // Main FSM — synchronous transitions
    // ============================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            word_cnt <= 2'b0;
            load_cnt <= 2'b0;
            unload_cnt <= 2'b0;
        end
        else begin
            case(state)

				// --------------------------------------------------
                // IDLE — wait for command or incoming data
                // --------------------------------------------------
                IDLE: begin
                    if (apb_data_written_o)
                        state <= RAM_STREAM_WRITE;
                    else if (apb_start_req) begin
                        case (apb_cmd_i)
                            2'b00, 2'b01: state <= EXT_SINGLE_HANDLE;
                            2'b10, 2'b11: state <= EXT_STREAM_PREP;
                            default:      state <= IDLE;
                        endcase
                    end
                end

                // --------------------------------------------------
                // RAM_STREAM_WRITE — load one word into RAM
                // --------------------------------------------------
                RAM_STREAM_WRITE: begin
                    ram_addr <= load_cnt;
                    ram_wdata <= apb_wdata_i;
                    ram_wr_en <= 1'b1;
                    load_cnt <= load_cnt + 1'b1;
                    state <= IDLE;
                end

                // --------------------------------------------------
                // RAM_STREAM_READ_ADDR — prepare RAM address
                // --------------------------------------------------
                RAM_STREAM_READ_ADDR: begin
                    ram_wr_en <= 1'b0;
                    ram_addr <= unload_cnt;
                    state <= RAM_STREAM_READ_DATA;
                end

                // --------------------------------------------------
                // RAM_STREAM_READ_DATA — read word, wait for pop
                // --------------------------------------------------
                RAM_STREAM_READ_DATA: begin
                    apb_rdata_o <= ram_rdata;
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

                // --------------------------------------------------
                // EXT_SINGLE_HANDLE — single external transaction
                // --------------------------------------------------
                EXT_SINGLE_HANDLE: begin
                    apb_busy_o <= 1;
                    parallel_req_o <= 1;
                    parallel_addr_o <= apb_addr_i;

                    if (apb_cmd_i[0] == 1'b1) begin
                        parallel_wr_o <= 1;
                        parallel_wdata_o <= apb_wdata_i;
                    end else begin
                        parallel_wr_o <= 0;
                    end

                    if (parallel_done_i) begin
                        parallel_req_o <= 0;
                        if (apb_cmd_i[0] == 1'b0)
                            apb_rdata_o <= parallel_rdata_i;
                        state <= DONE;
                    end
                end

                // --------------------------------------------------
                // EXT_STREAM_PREP — set RAM address before stream
                // --------------------------------------------------
                EXT_STREAM_PREP: begin
                    apb_busy_o <= 1'b1;
                    ram_addr   <= word_cnt;
                    ram_wr_en  <= 1'b0;
                    state      <= EXT_STREAM_HANDLE;
                end

                // --------------------------------------------------
                // EXT_STREAM_HANDLE — execute one stream transaction
                // --------------------------------------------------
                EXT_STREAM_HANDLE: begin
                    apb_busy_o <= 1'b1;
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

                // --------------------------------------------------
                // EXT_STREAM_WAIT — wait for done to deassert
                // --------------------------------------------------
                EXT_STREAM_WAIT: begin
                    parallel_req_o <= 1'b0;
                    if (!parallel_done_i) begin	
                        if (word_cnt == 2'd3) begin
                            if (apb_cmd_i[0] == 1'b0) begin
                                apb_busy_o <= 1'b0;
                                word_cnt <= 2'b0;
                                unload_cnt <= 2'd0;
                                state <= RAM_STREAM_READ_ADDR;
                            end else begin
                                state <= DONE;
                            end
                        end else begin
                            apb_busy_o <= 1'b1;
                            ram_wr_en  <= 1'b0;
                            word_cnt   <= word_cnt + 1'b1;
                            state <= EXT_STREAM_PREP;
                        end
                    end
                end

                // --------------------------------------------------
                // DONE — cleanup and return to IDLE
                // --------------------------------------------------
                DONE: begin
                    apb_busy_o      <= 1'b0;
                    parallel_req_o  <= 1'b0;
                    parallel_wr_o   <= 1'b0;
                    parallel_addr_o <= 8'h00;
                    parallel_wdata_o<= 16'h0000;
                    ram_wr_en       <= 1'b0;
                    ram_wdata       <= 16'h0000;
                    word_cnt        <= 2'b0;
                    load_cnt        <= 2'b0;
                    state           <= IDLE;
                end

            endcase
        end
    end

endmodule