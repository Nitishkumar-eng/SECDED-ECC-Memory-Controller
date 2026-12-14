.PHONY: test lint synth formal clean
RTL = rtl/codec.sv rtl/ecc_memory.sv
lint:
	verilator-cli --lint-only -Wall -Wno-DECLFILENAME --top ecc_memory $(RTL)

build/obj/Vtest: $(RTL) tb/test.sv
	mkdir -p build
	verilator-cli --binary --timing --trace --assert -j 3 -MAKEFLAGS "CFG_CXXFLAGS_PCH_I=-include OPT_FAST=-O0" --top test --Mdir build/obj $^

test: build/obj/Vtest
	build/obj/Vtest +trace > build/test.log
	cat build/test.log
	python3 tb/wave.py
	diff -u reports/scrub.svg build/scrub.svg
	diff -u reports/campaign.csv build/campaign.csv
	diff -u reports/events.csv build/events.csv

formal:
	mkdir -p build
	yosys -ql build/formal.log formal/run.ys
	python3 formal/check.py

synth:
	mkdir -p build
	yosys -ql build/synth.log -p 'read_verilog -sv $(RTL); synth -top ecc_memory -noabc; check -assert; stat'

clean:
	rm -rf build
