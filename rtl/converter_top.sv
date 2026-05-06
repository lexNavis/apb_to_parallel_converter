module converter_top (
    // --- РЎРёСЃС‚РµРјРЅС‹Рµ СЃРёРіРЅР°Р»С‹ ---
    input  logic        clk,
    input  logic        rst_n,

    // --- APB РёРЅС‚РµСЂС„РµР№СЃ (РІС…РѕРґС‹ РѕС‚ РїСЂРѕС†РµСЃСЃРѕСЂР°) ---
    input  logic        psel,
    input  logic        penable,
    input  logic        pwrite,
    input  logic [7:0]  paddr,
    input  logic [15:0] pwdata,

    // --- APB РёРЅС‚РµСЂС„РµР№СЃ (РІС‹С…РѕРґС‹ Рє РїСЂРѕС†РµСЃСЃРѕСЂСѓ) ---
    output logic [15:0] prdata,
    output logic        pready,
    output logic        pslverr,

    // --- Р’РЅРµС€РЅРёР№ РїР°СЂР°Р»Р»РµР»СЊРЅС‹Р№ РёРЅС‚РµСЂС„РµР№СЃ (РІС…РѕРґС‹ РѕС‚ СЃР»РµР№РІР°) ---
    input  logic        ext_ready_i,
    input  logic        ext_ack_i,
    input  logic [7:0]  ext_rdata_i,

    // --- Р’РЅРµС€РЅРёР№ РїР°СЂР°Р»Р»РµР»СЊРЅС‹Р№ РёРЅС‚РµСЂС„РµР№СЃ (РІС‹С…РѕРґС‹ Рє СЃР»РµР№РІСѓ) ---
    output logic [7:0]  ext_addr_o,
    output logic [1:0]  ext_cmd_o,
    output logic [7:0]  ext_data_o,
	output logic        ext_stream_o,
	output logic        ext_word_done_o
);

    // ========================================================================
    // Р’РЅСѓС‚СЂРµРЅРЅРёРµ СЃРѕРµРґРёРЅРёС‚РµР»СЊРЅС‹Рµ РїСЂРѕРІРѕРґР° (wires)
    // ========================================================================

    // --- РџСЂРѕРІРѕРґР° РјРµР¶РґСѓ apb_slave Рё controller_fsm ---
    logic        apb_start_req;
    logic        apb_busy;
    logic [7:0]  apb_addr;
    logic [15:0] apb_wdata;
    logic [1:0]  apb_cmd;
    logic        apb_data_written;
	 logic apb_rdata_valid;
	logic apb_rdata_pop;

    // --- РџСЂРѕРІРѕРґР° РјРµР¶РґСѓ controller_fsm Рё parallel_master ---
    logic        parallel_req;
    logic [1:0]  parallel_cmd;
    logic        parallel_done;
	logic 		parallel_word_done;
    logic [7:0]  parallel_addr;
    logic [15:0] parallel_wdata;
    logic [15:0] parallel_rdata;

    // --- РџСЂРѕРІРѕРґР° РјРµР¶РґСѓ controller_fsm Рё converter_ram ---
    logic        ram_wr_en;
    logic [1:0]  ram_addr;
    logic [15:0] ram_wdata;
    logic [15:0] ram_rdata;
	 
	 logic [15:0] fsm_wdata_i;

    // ========================================================================
    // РРЅСЃС‚Р°РЅС†РёРёСЂРѕРІР°РЅРёРµ (СЌРєР·РµРјРїР»СЏСЂС‹) РјРѕРґСѓР»РµР№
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

			.apb_rdata_pop   (apb_rdata_pop),
			.fsm_wdata_i	  (fsm_wdata_i),
        // РџРѕРґРєР»СЋС‡РµРЅРёРµ Рє РєРѕРЅС‚СЂРѕР»Р»РµСЂСѓ
        .busy_i   		  (apb_busy),
        .start_req        (apb_start_req),
        .cmd_out          (apb_cmd),
        .addr_out         (apb_addr),
        .data_out         (apb_wdata),
        .data_written_o   (apb_data_written)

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
    .wr_i             (parallel_cmd),
    .addr_i           (parallel_addr),
    .wdata_i          (parallel_wdata),
    .word_done_o      (parallel_word_done),
    .done_o           (parallel_done),
    .rdata_o          (parallel_rdata),
    // Внешние порты
    .ext_ready_i      (ext_ready_i),
    .ext_ack_i        (ext_ack_i),
    .ext_rdata_i      (ext_rdata_i),
    .ext_addr_o       (ext_addr_o),
    .ext_cmd_o        (ext_cmd_o),
    .ext_data_o       (ext_data_o),
    .ext_stream_o     (ext_stream_o),      // <-- добавить
    .ext_word_done_o  (ext_word_done_o)    // <-- добавить
);

    // 4. Controller FSM
    converter_fsm u_converter_fsm (
        .clk              (clk),
        .rst_n            (rst_n),
        // РџРѕРґРєР»СЋС‡РµРЅРёРµ Рє APB Slave
        .apb_start_req    (apb_start_req),
        .apb_busy_o       (apb_busy),
        .apb_addr_i       (apb_addr),
        .apb_wdata_i      (apb_wdata),
        .apb_cmd_i        (apb_cmd),
        .apb_data_written_o (apb_data_written),
			.apb_rdata_pop   (apb_rdata_pop),
			.apb_rdata_o	  (fsm_wdata_i),
        // РџРѕРґРєР»СЋС‡РµРЅРёРµ Рє Parallel Master
        .parallel_req_o   (parallel_req),
        .parallel_cmd_o    (parallel_cmd),
		.parallel_word_done_i (parallel_word_done),
        .parallel_done_i  (parallel_done),
        .parallel_addr_o  (parallel_addr),
        .parallel_wdata_o (parallel_wdata),
        .parallel_rdata_i (parallel_rdata),
        // РџРѕРґРєР»СЋС‡РµРЅРёРµ Рє RAM
        .ram_addr         (ram_addr),
        .ram_wdata        (ram_wdata),
        .ram_wr_en        (ram_wr_en),
        .ram_rdata        (ram_rdata)
    );

endmodule