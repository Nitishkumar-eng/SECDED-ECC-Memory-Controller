`timescale 1ns/1ps
// Position p is vector bit p-1. Constant masks let synthesis balance XOR trees.
module ecc_checks(input wire [37:0] bits, output wire [5:0] parity);
    function automatic [37:0] column(input [4:0] k);
        integer p;
        begin
            for (p=1; p<=38; p=p+1) column[p-1]=p[k];
        end
    endfunction
    genvar k;
    generate for (k=0;k<6;k=k+1) begin: check
        assign parity[k]=^(bits & column(k[4:0]));
    end endgenerate
endmodule

module ecc_encode(input wire [31:0] data, output wire [38:0] code);
    reg [37:0] placed;
    wire [5:0] parity;
    integer p, i;
    always @* begin
        placed=0;
        i=0;
        for (p=1; p<=38; p=p+1) begin
            if ((p & (p-1)) != 0) begin
                placed[p-1]=data[i];
                i=i+1;
            end
        end
    end
    ecc_checks checks(placed,parity);
    genvar pos;
    generate for(pos=1;pos<=38;pos=pos+1) begin: pack_bit
        if ((pos & (pos-1))==0) begin: check_bit
            assign code[pos-1]=parity[$clog2(pos)];
        end
        else begin: data_bit
            assign code[pos-1]=placed[pos-1];
        end
    end endgenerate
    assign code[38]=^code[37:0];
endmodule

module ecc_decode(
    input wire [38:0] code,
    output reg [31:0] data,
    output reg [38:0] repaired,
    output wire [5:0] syndrome,
    output wire corrected, uncorrectable
);
    integer p, i;
    wire odd=^code;
    ecc_checks checks(code[37:0],syndrome);
    assign corrected=odd && syndrome<=38;
    assign uncorrectable=(!odd && syndrome!=0) || syndrome>38;
    always @* begin
        repaired=code;
        if (corrected) begin
            if (syndrome==0) repaired[38]=~code[38];
            else for (p=1; p<=38; p=p+1)
                if (syndrome==p[5:0]) repaired[p-1]=~code[p-1];
        end
        data=0;
        i=0;
        for (p=1; p<=38; p=p+1) begin
            if ((p & (p-1)) != 0) begin
                data[i]=repaired[p-1] && !uncorrectable;
                i=i+1;
            end
        end
    end
endmodule
