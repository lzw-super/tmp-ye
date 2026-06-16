DC_SHELL ?= dc_shell
SCRIPT   ?= run_dc.tcl
LOG      ?= ../reports/dc.log

.PHONY: synth clean

synth:
	mkdir -p ../reports
	$(DC_SHELL) -f $(SCRIPT) | tee $(LOG)

clean:
	rm -rf ../reports/*
	rm -rf alib-52 default.svf command.log filenames.log filenames_*.log
	rm -rf *.mr *.pvk *-verilog.pvl *-verilog.syn
