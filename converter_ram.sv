module converter_ram (
    // Clock signal
    input logic clk,
    // Address bus (4 cells -> 2 bits)
    input logic [1:0] addr,
    // Write data bus (16 bits word)
    input logic [15:0] wdata,
    // Write enable signal (1 = write, 0 = read)
    input logic wr_en,
    // Read data bus (16 bits word)
    output logic [15:0] rdata
);
    // Memory array: 4 words of 16 bits
    logic [15:0] mem [0:3];

    // Synchronous write operation
    // Data is written on the positive edge of the clock
    // when write enable is active
    always_ff @(posedge clk) begin
        if (wr_en)
            mem[addr] <= wdata;
    end

    // Combinational read operation
    // Data appears on rdata immediately after address changes
    // This infers a read-first Block RAM during synthesis
    always_comb begin
        rdata = mem[addr];
    end
endmodule