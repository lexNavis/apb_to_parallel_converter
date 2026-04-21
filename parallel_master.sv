module parallel_master (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        req_i,
    input  logic [7:0]  addr_i,
    input  logic        wr_i,
    input  logic [15:0] wdata_i,
    input  logic        ext_ready_i,
    input  logic        ext_ack_i,
    input  logic [7:0]  ext_rdata_i,

    output logic        busy_o,
    output logic        done_o,
    output logic [15:0] rdata_o,
    output logic [7:0]  ext_addr_o,
    output logic [1:0]  ext_cmd_o,
    output logic [7:0]  ext_data_o
);

    // ---------------------------
    // FSM States
    // ---------------------------
    typedef enum logic [2:0] {
        IDLE,
        ADDR_PHASE,
        DATA_PHASE,
        WAIT_ACK
    } state_t;

    // ---------------------------
    // Internal signals
    // ---------------------------
    logic [2:0]  div_cnt;      // Clock divider counter (0..6)
    logic        ext_tick;     // External bus enable (active each 7th cycle)
    logic        byte_cnt;     // Byte counter: 0 = high byte, 1 = low byte
    state_t      state;        // Current FSM state

    // ---------------------------
    // Internal registers
    // ---------------------------
    logic [7:0]  addr_reg;     // Latched address
    logic [15:0] data_reg;     // Latched write data / received read data
    logic        wr_reg;       // Latched direction: 1 = write, 0 = read

    // =======================================================================
    // Clock Divider
    // Generates ext_tick every 7 clock cycles.
    // =======================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt  <= 3'b0;
            ext_tick <= 1'b0;
        end else begin
            div_cnt  <= (div_cnt == 3'd6) ? 3'b0 : (div_cnt + 1'b1);
            ext_tick <= (div_cnt == 3'd6);
        end
    end

    // =======================================================================
    // Main FSM (synchronous transitions)
    // =======================================================================
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy_o   <= 1'b0;
            addr_reg <= 8'b0;
            wr_reg   <= 1'b0;
            data_reg <= 16'b0;
            byte_cnt <= 1'b0;
            state    <= IDLE;
        end else begin
            if (ext_tick) begin
                case (state)

                    // -------------------------------------------------------
                    // IDLE: Wait for request from controller
                    // -------------------------------------------------------
                    IDLE: begin
                        done_o <= 1'b0;
                        if (req_i && !busy_o) begin
                            busy_o   <= 1'b1;
                            addr_reg <= addr_i;
                            data_reg <= wdata_i;
                            wr_reg   <= wr_i;
                            state    <= ADDR_PHASE;
                        end
                    end

                    // -------------------------------------------------------
                    // ADDR_PHASE: Wait for slave ready, then move to data
                    // -------------------------------------------------------
                    ADDR_PHASE: begin
                        if (ext_ready_i) begin
                            state <= DATA_PHASE;
                        end
                    end

                    // -------------------------------------------------------
                    // DATA_PHASE: Transmit or receive two bytes
                    // -------------------------------------------------------
                    DATA_PHASE: begin
                        if (wr_reg) begin
                            // Write operation: transmit high then low byte
                            if (byte_cnt == 1'b0) begin
                                byte_cnt <= 1'b1;
                            end else begin
                                byte_cnt <= 1'b0;
                                state    <= WAIT_ACK;
                            end
                        end else begin
                            // Read operation: receive high then low byte
                            if (byte_cnt == 1'b0) begin
                                data_reg[15:8] <= ext_rdata_i;
                                byte_cnt       <= 1'b1;
                            end else begin
                                data_reg[7:0] <= ext_rdata_i;
                                byte_cnt       <= 1'b0;
                                state          <= WAIT_ACK;
                            end
                        end
                    end

                    // -------------------------------------------------------
                    // WAIT_ACK: Wait for slave acknowledgment
                    // -------------------------------------------------------
                    WAIT_ACK: begin
                        if (ext_ack_i) begin
                            done_o  <= 1'b1;
                            busy_o  <= 1'b0;
                            if (!wr_reg) begin
                                rdata_o <= data_reg;
                            end
                            state   <= IDLE;
                        end
                    end

                    default: state <= IDLE;
                endcase
            end
        end
    end

    // =======================================================================
    // Combinational Output Logic
    // Maps FSM state to external bus signals.
    // =======================================================================
    always_comb begin
        case (state)
            IDLE: begin
                ext_cmd_o  = 2'b00;
                ext_addr_o = 8'h00;
                ext_data_o = 8'h00;
            end

            ADDR_PHASE: begin
                ext_cmd_o  = 2'b01;
                ext_addr_o = addr_reg;
                ext_data_o = 8'h00;
            end

            DATA_PHASE: begin
                ext_addr_o = addr_reg;
                if (wr_reg) begin
                    ext_cmd_o  = 2'b11;
                    ext_data_o = (byte_cnt == 1'b0) ? data_reg[15:8] : data_reg[7:0];
                end else begin
                    ext_cmd_o  = 2'b10;
                    ext_data_o = 8'h00;
                end
            end

            WAIT_ACK: begin
                ext_cmd_o  = 2'b00;
                ext_addr_o = 8'h00;
                ext_data_o = 8'h00;
            end

            default: begin
                ext_cmd_o  = 2'b00;
                ext_addr_o = 8'h00;
                ext_data_o = 8'h00;
            end
        endcase
    end

endmodule