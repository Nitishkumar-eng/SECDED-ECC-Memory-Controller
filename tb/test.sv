`timescale 1ns/1ps
module test;
    bit clk,reset=1,scrub_enable,req_valid,req_write,rsp_ready=1,fi_valid;
    bit [3:0] req_addr,fi_addr;
    bit [31:0] req_data;
    bit [38:0] fi_mask;
    wire req_ready,rsp_valid,rsp_ce,rsp_ue,fi_ready,initialized,scrub_done;
    wire event_ce,event_ue,event_scrub;
    wire [31:0] rsp_data,ce_count,ue_count;
    wire [3:0] last_addr,scrub_addr;
    wire [5:0] last_syndrome;
    ecc_memory #(.AW(4),.INTERVAL(7),.INJECTION(1)) dut(.*);
    always #5 clk=!clk;
    int cycles,fd,visits,host_count,prev;
    bit log_on;
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(cycles>100000) $fatal(1,"watchdog");
    end
    task automatic tick;
        @(negedge clk);
        assert(!(event_ce && event_ue));
        if(log_on)
            $fdisplay(fd,"%0d %b %b %b %b %b %b %0d %0d %0d",cycles,
                rsp_valid,rsp_ce,rsp_ue,event_ce,event_ue,scrub_done,
                scrub_addr,ce_count,ue_count);
    endtask
    task automatic boot;
        reset=1; scrub_enable=0; req_valid=0; fi_valid=0; rsp_ready=1;
        tick();
        reset=0;
        repeat(16) begin
            assert(!req_ready && !fi_ready);
            tick();
        end
        assert(initialized && ce_count==0 && ue_count==0);
    endtask
    task automatic transact(input bit wr,input bit [3:0] addr,
                           input bit [31:0] value,input bit ce,ue);
        req_valid=1; req_write=wr; req_data=value; req_addr=addr;
        #1;
        while(!req_ready) tick();
        tick();
        req_valid=0;
        while(!rsp_valid) tick();
        assert({rsp_ce,rsp_ue}=={ce,ue});
        assert(rsp_data==((wr || ue) ? 0 : value));
        if(ce || ue) assert(last_addr==addr && !event_scrub);
    endtask
    task automatic flip(input bit [3:0] addr,input bit [38:0] mask);
        fi_addr=addr; fi_mask=mask; fi_valid=1;
        #1;
        while(!fi_ready) tick();
        tick();
        fi_valid=0;
        tick();
    endtask
    task automatic visit(input bit [3:0] addr);
        do tick(); while(!scrub_done);
        assert(scrub_addr==addr);
    endtask
    int campaign,gap,successes;
    bit should_recover;
    int single_count,pair_count;
    bit [31:0] payload;
    bit [38:0] bad_word;
    initial begin
        boot();
        for(int k=0;k<16;k++) transact(0,k[3:0],0,0,0);
        for(int pat=0;pat<4;pat++) begin
            case(pat)
                0: payload=0;
                1: payload='1;
                2: payload=32'ha5a55a5a;
                3: payload=32'hc90372b1;
            endcase
            transact(1,5,payload,0,0);
            for(int i=0;i<39;i++) begin
                flip(5,39'b1<<i);
                transact(0,5,payload,1,0);
                assert(last_syndrome==(i==38 ? 6'd0 : i[5:0]+1'b1));
                transact(0,5,payload,0,0);
                single_count++;
                for(int j=i+1;j<39;j++) begin
                    flip(5,(39'b1<<i)|(39'b1<<j));
                    bad_word=dut.ram[5];
                    transact(0,5,0,0,1);
                    assert(dut.ram[5]==bad_word);
                    transact(1,5,payload,0,0);
                    pair_count++;
                end
            end
        end
        assert(ce_count==156 && ue_count==2964);
        $display("PASS host repair=%0d double detected and preserved=%0d",single_count,pair_count);
        boot();
        fd=$fopen("build/events.csv","w");
        assert(fd!=0);
        if($test$plusargs("trace")) begin
            $dumpfile("build/scrub.vcd");
            $dumpvars(0,test);
        end
        log_on=1;
        transact(1,0,32'hfeed1234,0,0);
        transact(1,1,32'h1234abcd,0,0);
        flip(0,39'h4);
        flip(1,39'h3);
        bad_word=dut.ram[1];
        // Hold the host response while independent scrub transactions run.
        rsp_ready=0;
        transact(0,3,0,0,0);
        scrub_enable=1;
        visit(0);
        assert(event_scrub && event_ce && last_addr==0 && last_syndrome==3);
        assert(rsp_valid && rsp_data==0 && !rsp_ce && !rsp_ue);
        visit(1);
        assert(event_scrub && event_ue && last_addr==1 && dut.ram[1]==bad_word);
        assert(rsp_valid && !rsp_ce && !rsp_ue && !req_ready);
        scrub_enable=0; rsp_ready=1;
        transact(0,0,32'hfeed1234,0,0);
        transact(0,1,0,0,1);
        assert(ce_count==1 && ue_count==2);
        transact(1,1,32'habcdef01,0,0);
        transact(0,1,32'habcdef01,0,0);
        tick();
        log_on=0;
        $fclose(fd);
        $display("PASS scrub repair, persistent UE, host overwrite and response backpressure");
        boot();
        // Every word gets a distinct single fault. Saturate the host port
        // with writes to word 15, replacing its fault before the patrol.
        for(int k=0;k<16;k++) flip(k[3:0],39'b1<<k);
        req_write=1; req_valid=1; req_addr=15; req_data=32'hdeadbeef;
        scrub_enable=1;
        repeat(256) begin
            #1;
            if(req_ready) host_count++;
            tick();
            if(scrub_done) begin
                assert(scrub_addr==visits[3:0]);
                if(visits>0) assert(cycles-prev==8);
                prev=cycles;
                visits++;
            end
        end
        req_valid=0; scrub_enable=0;
        assert(visits>=31 && host_count>180 && ce_count==15 && ue_count==0);
        transact(0,15,32'hdeadbeef,0,0);
        $display("PASS saturated host: 256 cycles, %0d stores, %0d scrub completions, 15 repairs",host_count,visits);
        // Invalid shortened syndrome 1 ^ 2 ^ 36 = 39 is never indexed.
        flip(3,(39'b1<<35)|39'h3);
        transact(0,3,0,0,1);
        assert(last_syndrome==39);
        $display("PASS out-of-range syndrome guard");
        // Two different data-bit upsets at the same address. Vary only
        // the idle window between injections and the scrub enable.
        campaign=$fopen("build/campaign.csv","w");
        assert(campaign!=0);
        $fdisplay(campaign,"scrub,window_cycles,trials,recovered,uncorrectable");
        for(int mode=0;mode<2;mode++) begin
            for(int point=0;point<5;point++) begin
                gap=point==0 ? 0 : (8<<point)+1;
                successes=0;
                for(int a=0;a<16;a++) begin
                    boot();
                    transact(1,a[3:0],32'hfa1180ce,0,0);
                    flip(a[3:0],39'h4);
                    scrub_enable=mode[0];
                    repeat(gap) tick();
                    scrub_enable=0;
                    flip(a[3:0],39'h10);
                    should_recover=mode!=0 && gap>=9+8*a;
                    transact(0,a[3:0],32'hfa1180ce,should_recover,!should_recover);
                    if(rsp_ce) begin
                        assert(ce_count==2 && ue_count==0);
                        successes++;
                    end else assert(ce_count==0 && ue_count==1);
                end
                $fdisplay(campaign,"%0d,%0d,16,%0d,%0d",mode,gap,successes,16-successes);
            end
        end
        $fclose(campaign);
        $display("PASS paired-upset sweep: 160 trials across 16 addresses");
        $finish;
    end
endmodule
