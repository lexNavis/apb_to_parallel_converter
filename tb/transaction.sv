// ============================================================
// Transaction — data package exchanged between
// external driver and agent, and between agent and test classes.
// ============================================================
class trans_t;
    logic [4:0]  addr;       // target address in agent memory (0..31)
    logic [15:0] data;       // data to write / data read
    logic        wr_en;      // 1 = write, 0 = read
    logic [15:0] fib_sum;    // Fibonacci sum result (valid for write transactions)
endclass