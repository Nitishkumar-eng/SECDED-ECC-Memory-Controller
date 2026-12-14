module proof(input [31:0] data, input [5:0] a,b, output ok);
    wire [38:0] encoded, fixed;
    wire [31:0] result;
    wire [5:0] syndrome;
    wire ce, ue;
    // Indices 39..63 denote no flip. Equal indices cancel.
    wire [38:0] mask = (39'b1 << a) ^ (39'b1 << b);
    wire single = (a < 39) ^ (b < 39);
    wire pair_fault = a < 39 && b < 39 && a!=b;
    ecc_encode enc(data,encoded);
    ecc_decode dec(encoded ^ mask,result,fixed,syndrome,ce,ue);
    assign ok = ce==single && ue==pair_fault &&
                (pair_fault ? result==0 && fixed==(encoded^mask) :
                              result==data && fixed==encoded);
endmodule
