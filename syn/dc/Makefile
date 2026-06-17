DC_SHELL ?= dc_shell
SCRIPT   ?= run_dc.tcl
LOG      ?= ../reports/dc.log

.PHONY: synth check_no_ver318 clean

synth:
	mkdir -p ../reports
	$(DC_SHELL) -f $(SCRIPT) | tee $(LOG)

check_no_ver318:
	test -f $(LOG)
	! grep -n "VER-318" $(LOG)

clean:
	rm -rf ../reports/*
	rm -rf alib-52 default.svf command.log filenames.log filenames_*.log
	rm -rf *.mr *.pvk *-verilog.pvl *-verilog.syn
