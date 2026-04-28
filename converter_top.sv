module converter_top (
    // --- Системные сигналы ---
    input  logic        clk,
    input  logic        rst_n,

    // --- APB интерфейс (входы от процессора) ---
    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [7:0]  paddr,
    input  logic [15:0] pwdata,

    // --- APB интерфейс (выходы к процессору) ---
    output logic [15:0] prdata,
    output logic        pready,
    output logic        pslverr,

    // --- Внешний параллельный интерфейс (входы от слейва) ---
    input  logic        ext_ready_i,
    input  logic        ext_ack_i,
    input  logic [7:0]  ext_rdata_i,

    // --- Внешний параллельный интерфейс (выходы к слейву) ---
    output logic [7:0]  ext_addr_o,
    output logic [1:0]  ext_cmd_o,
    output logic [7:0]  ext_data_o
);

    // ========================================================================
    // Внутренние соединительные провода (wires)
    // ========================================================================

    // --- Провода между apb_slave и controller_fsm ---
    logic        apb_start_req;
    logic        apb_busy;
    logic [7:0]  apb_addr;
    logic [15:0] apb_wdata;
    logic [1:0]  apb_cmd;
    logic        apb_data_written;
	 //logic 			apb_rdata_stream;
	 logic apb_rdata_valid;
	logic apb_rdata_pop;

    // --- Провода между controller_fsm и parallel_master ---
    logic        parallel_req;
    logic        parallel_wr;
    logic        parallel_done;
    logic [7:0]  parallel_addr;
    logic [15:0] parallel_wdata;
    logic [15:0] parallel_rdata;
	 logic 			parallel_busy;

    // --- Провода между controller_fsm и converter_ram ---
    logic        ram_wr_en;
    logic [1:0]  ram_addr;
    logic [15:0] ram_wdata;
    logic [15:0] ram_rdata;
	 
	 logic [15:0] readback_data;

    // ========================================================================
    // Инстанциирование (экземпляры) модулей
    // ========================================================================

    // 1. APB Slave
    apb_slave u_apb_slave (
        .clk              (clk),
        .rst_n            (rst_n),
        .psel             (psel),
        .penable          (penable),
        .pwrite           (pwrite),
        .paddr            (paddr),
        .pwdata           (pwdata),
        .prdata           (prdata),
        .pready           (pready),
        .pslverr          (pslverr),
		  //.apb_rdata_stream (apb_rdata_stream),
		  .apb_rdata_valid (apb_rdata_valid),
			.apb_rdata_pop   (apb_rdata_pop),
        // Подключение к контроллеру
        .busy_from_ctrl   (apb_busy),
        .start_req        (apb_start_req),
        .cmd_out          (apb_cmd),
        .addr_out         (apb_addr),
        .data_out         (apb_wdata),
        .data_written_o   (apb_data_written),
		  .req_data	  (readback_data)
    );

    // 2. Converter RAM
    converter_ram u_converter_ram (
        .clk              (clk),
        .addr             (ram_addr),
        .wdata            (ram_wdata),
        .wr_en            (ram_wr_en),
        .rdata            (ram_rdata)
    );
		 
    // 3. Parallel Master
    parallel_master u_parallel_master (
        .clk              (clk),
        .rst_n            (rst_n),
        .req_i            (parallel_req),
        .wr_i             (parallel_wr),
        .addr_i           (parallel_addr),
        .wdata_i          (parallel_wdata),
        .busy_o           (parallel_busy),
        .done_o           (parallel_done),
        .rdata_o          (parallel_rdata),
        // Внешние порты
        .ext_ready_i      (ext_ready_i),
        .ext_ack_i        (ext_ack_i),
        .ext_rdata_i      (ext_rdata_i),
        .ext_addr_o       (ext_addr_o),
        .ext_cmd_o        (ext_cmd_o),
        .ext_data_o       (ext_data_o)
    );

    // 4. Controller FSM
    converter_fsm u_converter_fsm (
        .clk              (clk),
        .rst_n            (rst_n),
        // Подключение к APB Slave
        .apb_start_req    (apb_start_req),
        .apb_busy_o       (apb_busy),
        .apb_addr_i       (apb_addr),
        .apb_wdata_i      (apb_wdata),
        .apb_cmd_i        (apb_cmd),
        .apb_data_written_o (apb_data_written),
		  	.apb_rdata_valid (apb_rdata_valid),
			.apb_rdata_pop   (apb_rdata_pop),
		  //.apb_rdata_stream (apb_rdata_stream),
        // Подключение к Parallel Master
        .parallel_req_o   (parallel_req),
        .parallel_wr_o    (parallel_wr),
        .parallel_done_i  (parallel_done),
        .parallel_addr_o  (parallel_addr),
        .parallel_wdata_o (parallel_wdata),
        .parallel_rdata_i (parallel_rdata),
		  //.parallel_busy_i  (parallel_busy),
        // Подключение к RAM
        .ram_addr         (ram_addr),
        .ram_wdata        (ram_wdata),
        .ram_wr_en        (ram_wr_en),
        .ram_rdata        (ram_rdata),
		  .readback_data	  (readback_data)
    );

endmodule