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

    output logic        done_o,
    output logic [15:0] rdata_o,
    output logic [7:0]  ext_addr_o,
    output logic [1:0]  ext_cmd_o,
    output logic [7:0]  ext_data_o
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
    state_t      state;
    logic [15:0] data_reg;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            div_cnt  <= 3'b0;
            ext_tick <= 1'b0;
        end else begin
            div_cnt  <= (div_cnt == 3'd6) ? 3'b0 : (div_cnt + 1'b1);
            ext_tick <= (div_cnt == 3'd6);
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            data_reg <= 16'b0;
            byte_cnt <= 1'b0;
            state    <= IDLE;
        end else begin
            if (ext_tick) begin
                case (state)
                    IDLE: begin
                        done_o <= 1'b0;
                        if (req_i) begin
                            state <= ADDR_PHASE;
                        end
                    end

                    ADDR_PHASE: begin
                        if (ext_ready_i) begin
                            state <= DATA_PHASE;
                        end
                    end

                    DATA_PHASE: begin
                        if (wr_i) begin
                            if (byte_cnt == 1'b0) begin
                                byte_cnt <= 1'b1;
                            end else begin
                                byte_cnt <= 1'b0;
                                state    <= WAIT_ACK;
                            end
                        end else begin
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

                    WAIT_ACK: begin
                        if (ext_ack_i) begin
                            done_o  <= 1'b1;
                            if (!wr_i) begin
                                rdata_o <= data_reg;
                            end
                            state <= IDLE;
                        end
                    end

                    default: state <= IDLE;
                endcase
            end
        end
    end

    always_comb begin
        ext_cmd_o  = 2'b00;
        ext_addr_o = 8'h00;
        ext_data_o = 8'h00;

        case (state)
            ADDR_PHASE: begin
                ext_cmd_o  = 2'b01;
                ext_addr_o = addr_i;
            end

            DATA_PHASE: begin
                ext_addr_o = addr_i;
                if (wr_i) begin
                    ext_cmd_o  = 2'b11;
                    ext_data_o = (byte_cnt == 1'b0) ? wdata_i[15:8] : wdata_i[7:0];
                end else begin
                    ext_cmd_o  = 2'b10;
                end
            end
        endcase
    end

endmodule