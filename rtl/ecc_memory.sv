`timescale 1ns/1ps
// Single-port memory. Synchronous reset starts a destructive zero fill.
module ecc_memory #(
    parameter integer AW=8,
    parameter integer INTERVAL=64,
    parameter bit INJECTION=0
)(
    input wire clk, reset, scrub_enable,
    input wire req_valid, req_write,
    output wire req_ready,
    input wire [AW-1:0] req_addr,
    input wire [31:0] req_data,
    output reg rsp_valid,
    input wire rsp_ready,
    output reg [31:0] rsp_data,
    output reg rsp_ce, rsp_ue,
    input wire fi_valid,
    output wire fi_ready,
    input wire [AW-1:0] fi_addr,
    input wire [38:0] fi_mask,
    output wire initialized,
    output reg scrub_done,
    output reg [AW-1:0] scrub_addr,
    output reg event_ce, event_ue, event_scrub,
    output reg [AW-1:0] last_addr,
    output reg [5:0] last_syndrome,
    output reg [31:0] ce_count, ue_count
);
    localparam integer CW=$clog2(INTERVAL+1);
    localparam [2:0] FILL=0, IDLE=1, READ=2, SCRUB=3, FLIP=4;
    reg [2:0] state;
    reg [AW-1:0] address, cursor;
    reg [CW-1:0] elapsed;
    reg [38:0] mask;
    reg [38:0] ram[0:(1<<AW)-1];
    reg [38:0] raw;
    wire [38:0] encoded, repaired;
    wire [31:0] decoded;
    wire [5:0] syndrome;
    wire ce,ue;
    ecc_encode encoder(req_data, encoded);
    ecc_decode decoder(raw, decoded, repaired, syndrome, ce, ue);

    assign initialized = !reset && state!=FILL;
    wire due = scrub_enable && elapsed==CW'(INTERVAL);
    wire available = !reset && state==IDLE && !due;
    assign fi_ready = available && INJECTION;
    assign req_ready = available && !(INJECTION && fi_valid) && (!rsp_valid || rsp_ready);
    wire host = req_valid && req_ready;
    wire inject = fi_valid && fi_ready;
    wire patrol = !reset && state==IDLE && due;
    wire checking = state==READ || state==SCRUB;

    // One address and one operation per clock. Reserve the second cycle
    // for decode and repair so a newer host store cannot be overwritten.
    wire [AW-1:0] port_addr = state!=IDLE ? address :
                              due ? cursor : inject ? fi_addr : req_addr;
    wire store = state==FILL || state==FLIP || (checking && ce) || (host && req_write);
    wire [38:0] write_word = state==FILL ? 39'b0 :
                             state==FLIP ? raw ^ mask :
                             checking ? repaired : encoded;
    always @(posedge clk) if (!reset) begin
        if (store) ram[port_addr] <= write_word;
        else if (inject || patrol || host) raw <= ram[port_addr];
    end

    always @(posedge clk) begin
        if (reset) begin
            state<=FILL;
            address<=0; cursor<=0; elapsed<=0;
            rsp_valid<=0; rsp_data<=0; rsp_ce<=0; rsp_ue<=0;
            event_ce<=0; event_ue<=0; event_scrub<=0;
            scrub_done<=0; scrub_addr<=0;
            last_addr<=0; last_syndrome<=0;
            ce_count<=0; ue_count<=0;
        end else begin
            event_ce<=0; event_ue<=0; event_scrub<=0; scrub_done<=0;
            if (rsp_valid && rsp_ready) rsp_valid<=0;
            if (!scrub_enable || state==FILL || patrol) elapsed<=0;
            else if (!due) elapsed<=elapsed+1'b1;
            case (state)
                FILL: begin
                    address<=address+1'b1;
                    if (&address) state<=IDLE;
                end
                IDLE: begin
                    if (patrol) begin
                        state<=SCRUB;
                        address<=cursor;
                    end else if (inject) begin
                        state<=FLIP;
                        address<=fi_addr;
                        mask<=fi_mask;
                    end else if (host) begin
                        if (req_write) begin
                            rsp_valid<=1; rsp_data<=0; rsp_ce<=0; rsp_ue<=0;
                        end else begin
                            state<=READ;
                            address<=req_addr;
                        end
                    end
                end
                FLIP: state<=IDLE;
                READ, SCRUB: begin
                    state<=IDLE;
                    if (state==READ) begin
                        rsp_valid<=1; rsp_data<=decoded; rsp_ce<=ce; rsp_ue<=ue;
                    end else begin
                        scrub_done<=1; scrub_addr<=address;
                        cursor<=cursor+1'b1;
                    end
                    if (ce || ue) begin
                        event_ce<=ce; event_ue<=ue; event_scrub<=state==SCRUB;
                        last_addr<=address; last_syndrome<=syndrome;
                        if (ce && !(&ce_count)) ce_count<=ce_count+1'b1;
                        if (ue && !(&ue_count)) ue_count<=ue_count+1'b1;
                    end
                end
                default: begin state<=FILL; address<=0; end
            endcase
        end
    end
    if (AW<1 || INTERVAL<2) begin: invalid_parameters
        initial $fatal(1,"Use AW >= 1 and INTERVAL >= 2");
    end
endmodule
