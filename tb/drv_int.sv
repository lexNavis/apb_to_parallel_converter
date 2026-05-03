// ============================================================
// APB Interface — signal bundle for APB bus
// Contains standard APB signals and extra debug signals
// ============================================================
interface apb_if;
    // Standard APB signals
    logic        clk;
    logic        rst_n;
    logic        psel;
    logic        penable;
    logic        pwrite;
    logic [7:0]  paddr;
    logic [15:0] pwdata;
    logic [15:0] prdata;
    logic        pready;
    logic        pslverr;

    // Extra signals routed from APB slave to FSM (for debug / monitoring)
    logic        busy_from_ctrl;
    logic [15:0] req_data;
    logic        start_req;
    logic        data_written_o;
    logic [1:0]  cmd_out;
    logic [7:0]  addr_out;
    logic [15:0] data_out;
endinterface

// ============================================================
// APB Internal Driver — drives APB write/read transactions
// Uses virtual interface to control APB signals
// ============================================================
class drv_int;
    virtual apb_if vif;

    // ============================================
    // APB write — Setup -> Access -> Wait -> Cleanup
    // ============================================
    task write(
        input [7:0] addr,
        input [15:0] data
    );
        @(posedge vif.clk);
        // Setup phase: place address, data, and control on the bus
        vif.psel = 1; vif.penable = 0; vif.pwrite = 1; vif.paddr = addr; vif.pwdata = data;
        @(posedge vif.clk);
        // Access phase: enable the transfer
        vif.penable = 1;
        // Wait for slave to respond
        while (!vif.pready)
            @(posedge vif.clk);
        // Cleanup: deassert control signals
        vif.psel = 0; vif.penable = 0;
        // Warn if slave reported an error
        if (vif.pslverr)
            $display("[DRV_INT] WRITE_WARNING: pslverr=1 for addr=0x%0h", addr);
    endtask

    // ============================================
    // APB read — Setup -> Access -> Wait -> Latch -> Cleanup
    // ============================================
    task read(
        input [7:0] addr,
        output [15:0] data
    );
        @(posedge vif.clk);
        // Setup phase: place address and control on the bus
        vif.psel = 1; vif.penable = 0; vif.pwrite = 0; vif.paddr = addr;
        @(posedge vif.clk);
        // Access phase: enable the transfer
        vif.penable = 1;
        // Wait for slave to respond
        while (!vif.pready)
            @(posedge vif.clk);
        // Latch the read data
        data = vif.prdata;
        @(posedge vif.clk);
        // Cleanup: deassert control signals
        vif.psel = 0; vif.penable = 0;
        // Warn if slave reported an error
        if (vif.pslverr)
            $display("[DRV_INT] READ_WARNING: pslverr=1 for addr=0x%0h", addr);
    endtask
endclass