// ============================================================================
// memctrl128 : kontroler pamieci
// BRAM 128-bit + interfejs DDR3 MIG; byte enable ma 16 lane'ow (16 B).
// Adres jest bajtowy, a pojedynczy transfer obejmuje wyrownane slowo 16 B.
// ============================================================================
`include "kurroma_defs.vh"

module memctrl128 #(
    parameter BRAM_WORDS = 16384,
    parameter ADDR_BITS  = 14
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [49:0]  addr,
    input  wire [127:0] wdata,
    input  wire [15:0]  be,
    input  wire         we,
    input  wire         re,
    output reg  [127:0] rdata,
    output reg          ready,
    output reg          fault,
    output reg  [27:0]  app_addr,
    output reg  [2:0]   app_cmd,
    output reg          app_en,
    input  wire         app_rdy,
    input  wire [127:0] app_rd_data,
    input  wire         app_rd_data_valid,
    output reg  [127:0] app_wdf_data,
    output reg          app_wdf_wren,
    output reg  [15:0]  app_wdf_mask,
    input  wire         app_wdf_rdy,
    output reg  [63:0]  bram_hits,
    output reg  [63:0]  ddr_access
);
    reg [127:0] mem [0:BRAM_WORDS-1];
    wire [ADDR_BITS-1:0] widx = addr[ADDR_BITS+3:4];
    wire in_bram = (addr[49:ADDR_BITS+4] == 0);
    integer lane;

    // Zapobiega ponownemu przyjeciu tego samego requestu, gdy master
    // utrzymuje re/we do chwili zobaczenia zarejestrowanego ready.
    reg req_armed;
    reg ddr_busy;
    reg cmd_pending;
    reg data_pending;
    reg read_pending;

    // BRAM: kazdy bit be steruje dokladnie jednym bajtem.
    always @(posedge clk) begin
        if (we && in_bram && req_armed) begin
            for (lane = 0; lane < 16; lane = lane + 1)
                if (be[lane])
                    mem[widx][lane*8 +: 8] <= wdata[lane*8 +: 8];
        end
    end

    // DDR3 MIG: komenda i dane zapisu maja niezalezne handshaki.
    // app_wdf_mask jest aktywny w stanie niskim (MIG).
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rdata        <= 128'd0;
            ready        <= 1'b0;
            fault        <= 1'b0;
            app_addr     <= 28'd0;
            app_cmd      <= 3'd0;
            app_en       <= 1'b0;
            app_wdf_data <= 128'd0;
            app_wdf_wren <= 1'b0;
            app_wdf_mask <= 16'hffff;
            bram_hits    <= 64'd0;
            ddr_access   <= 64'd0;
            req_armed    <= 1'b1;
            ddr_busy     <= 1'b0;
            cmd_pending  <= 1'b0;
            data_pending <= 1'b0;
            read_pending <= 1'b0;
        end else begin
            ready <= 1'b0;
            fault <= 1'b0;

            if (!(re || we))
                req_armed <= 1'b1;

            if (ddr_busy) begin
                if (cmd_pending && app_rdy) begin
                    cmd_pending <= 1'b0;
                    app_en <= 1'b0;
                end
                if (data_pending && app_wdf_rdy) begin
                    data_pending <= 1'b0;
                    app_wdf_wren <= 1'b0;
                end
                if (read_pending && app_rd_data_valid) begin
                    rdata <= app_rd_data;
                    read_pending <= 1'b0;
                end

                if ((!cmd_pending || app_rdy) &&
                    (!data_pending || app_wdf_rdy) &&
                    (!read_pending || app_rd_data_valid)) begin
                    ready <= 1'b1;
                    ddr_busy <= 1'b0;
                end
            end

            if ((re || we) && req_armed && !ddr_busy) begin
                req_armed <= 1'b0;
                if (in_bram) begin
                    bram_hits <= bram_hits + 64'd1;
                    if (re)
                        rdata <= mem[widx];
                    ready <= 1'b1;
                end else begin
                    ddr_access <= ddr_access + 64'd1;
                    app_addr <= addr[31:4];
                    app_cmd <= we ? 3'd0 : 3'd1;
                    app_en <= 1'b1;
                    cmd_pending <= 1'b1;
                    ddr_busy <= 1'b1;
                    if (we) begin
                        app_wdf_data <= wdata;
                        app_wdf_mask <= ~be;
                        app_wdf_wren <= 1'b1;
                        data_pending <= 1'b1;
                        read_pending <= 1'b0;
                    end else begin
                        app_wdf_wren <= 1'b0;
                        data_pending <= 1'b0;
                        read_pending <= 1'b1;
                    end
                end
            end
        end
    end
endmodule
