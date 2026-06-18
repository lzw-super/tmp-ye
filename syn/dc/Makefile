DC_SHELL ?= dc_shell
SCRIPT   ?= run_dc.tcl
TOP      ?= dwt_2d_frame_syn_top
SYN_TOP_FILE ?= $(TOP).sv
COMPILE_MODE ?= ultra
EXTRA_RTL ?=
LOG      ?= ../reports/$(TOP).dc.log
QOR_97_MAX_CRIT_NS ?= 7.50
QOR_97_N3_MAX_CRIT_NS ?= 5.50
QOR_97_N4_MAX_CRIT_NS ?= 5.50
QOR_97_N4_MAX_CELL_AREA ?= 19030.00
QOR_2D_53_LINE_MAX_CRIT_NS ?= 4.00
QOR_2D_53_LINE_MAX_CELL_AREA ?= 10500.00
QOR_DWT97_COL_MAX_CRIT_NS ?= 5.50
QOR_DWT97_COL_MAX_CELL_AREA ?= 5000.00
QOR_DWT97_COL_ARRAY_MAX_CRIT_NS ?= 5.80
QOR_DWT97_COL_ARRAY_MAX_CELL_AREA ?= 15500.00
QOR_2D_97_LINE_MAX_CRIT_NS ?= 5.50
QOR_2D_97_LINE_MAX_CELL_AREA ?= 23000.00

.PHONY: synth synth_5x3 synth_17x15 synth_top synth_idwt_2d synth_2d_multilevel synth_2d_line synth_2d_line_m1 synth_2d_53_line_stream synth_2d_97 synth_2d_97_line_stream synth_dwt53_col_line_buffer synth_dwt53_col_line_array synth_dwt97_col_line_buffer synth_dwt97_col_line_array synth_matrix check_no_ver318 check_2d_53_line_qor check_2d_97_line_qor check_dwt97_col_line_qor check_dwt97_col_line_array_qor check_n5_line_qor check_2d_97_n2_qor check_2d_97_n3_qor check_2d_97_n4_qor clean

synth:
	mkdir -p ../reports
	SYN_TOP=$(TOP) SYN_TOP_FILE=$(SYN_TOP_FILE) COMPILE_MODE=$(COMPILE_MODE) EXTRA_RTL="$(EXTRA_RTL)" $(DC_SHELL) -f $(SCRIPT) | tee $(LOG)

synth_5x3:
	$(MAKE) synth TOP=dwt_2d_frame_syn_top SYN_TOP_FILE=dwt_2d_frame_syn_top.sv COMPILE_MODE=ultra

synth_17x15:
	$(MAKE) synth TOP=dwt_2d_frame_syn_top_17x15 SYN_TOP_FILE=dwt_2d_frame_syn_top_17x15.sv COMPILE_MODE=standard

synth_top:
	$(MAKE) synth TOP=dwt_top_syn_top SYN_TOP_FILE=dwt_top_syn_top.sv EXTRA_RTL=rtl/dwt_top.sv COMPILE_MODE=standard

synth_idwt_2d:
	$(MAKE) synth TOP=idwt_2d_frame_syn_top SYN_TOP_FILE=idwt_2d_frame_syn_top.sv EXTRA_RTL=rtl/idwt_2d_frame.sv COMPILE_MODE=ultra

synth_2d_multilevel:
	$(MAKE) synth TOP=dwt_2d_multilevel_syn_top SYN_TOP_FILE=dwt_2d_multilevel_syn_top.sv EXTRA_RTL=rtl/dwt_2d_multilevel.sv COMPILE_MODE=standard

synth_2d_line:
	$(MAKE) synth_2d_53_line_stream

synth_2d_line_m1:
	$(MAKE) synth TOP=dwt_2d_line_syn_top SYN_TOP_FILE=dwt_2d_line_syn_top.sv EXTRA_RTL=rtl/dwt_2d_line.sv COMPILE_MODE=ultra

synth_2d_53_line_stream:
	$(MAKE) synth TOP=dwt_2d_53_line_stream_syn_top SYN_TOP_FILE=dwt_2d_53_line_stream_syn_top.sv EXTRA_RTL="rtl/dwt53_col_line_buffer.sv rtl/dwt53_col_line_array.sv rtl/dwt_2d_53_line_stream.sv" COMPILE_MODE=ultra

synth_2d_97:
	$(MAKE) synth TOP=dwt_2d_97_syn_top SYN_TOP_FILE=dwt_2d_97_syn_top.sv EXTRA_RTL=rtl/dwt_2d_97_frame.sv COMPILE_MODE=ultra

synth_2d_97_line_stream:
	$(MAKE) synth TOP=dwt_2d_97_line_stream_syn_top SYN_TOP_FILE=dwt_2d_97_line_stream_syn_top.sv EXTRA_RTL="rtl/dwt97_col_line_buffer.sv rtl/dwt97_col_line_array.sv rtl/dwt_2d_97_line_stream.sv" COMPILE_MODE=ultra

synth_dwt53_col_line_buffer:
	$(MAKE) synth TOP=dwt53_col_line_buffer_syn_top SYN_TOP_FILE=dwt53_col_line_buffer_syn_top.sv EXTRA_RTL=rtl/dwt53_col_line_buffer.sv COMPILE_MODE=ultra

synth_dwt53_col_line_array:
	$(MAKE) synth TOP=dwt53_col_line_array_syn_top SYN_TOP_FILE=dwt53_col_line_array_syn_top.sv EXTRA_RTL="rtl/dwt53_col_line_buffer.sv rtl/dwt53_col_line_array.sv" COMPILE_MODE=ultra

synth_dwt97_col_line_buffer:
	$(MAKE) synth TOP=dwt97_col_line_buffer_syn_top SYN_TOP_FILE=dwt97_col_line_buffer_syn_top.sv EXTRA_RTL=rtl/dwt97_col_line_buffer.sv COMPILE_MODE=ultra

synth_dwt97_col_line_array:
	$(MAKE) synth TOP=dwt97_col_line_array_syn_top SYN_TOP_FILE=dwt97_col_line_array_syn_top.sv EXTRA_RTL="rtl/dwt97_col_line_buffer.sv rtl/dwt97_col_line_array.sv" COMPILE_MODE=ultra

synth_matrix: clean
	$(MAKE) synth_5x3
	$(MAKE) synth_17x15
	$(MAKE) synth_top

check_no_ver318:
	ls ../reports/*.dc.log >/dev/null
	! grep -n "VER-318" ../reports/*.dc.log

check_2d_53_line_qor:
	python3 check_qor.py ../reports/dwt_2d_53_line_stream_syn_top.qor.rpt --max-critical-path $(QOR_2D_53_LINE_MAX_CRIT_NS) --max-cell-area $(QOR_2D_53_LINE_MAX_CELL_AREA)

check_dwt97_col_line_qor:
	python3 check_qor.py ../reports/dwt97_col_line_buffer_syn_top.qor.rpt --max-critical-path $(QOR_DWT97_COL_MAX_CRIT_NS) --max-cell-area $(QOR_DWT97_COL_MAX_CELL_AREA)

check_dwt97_col_line_array_qor:
	python3 check_qor.py ../reports/dwt97_col_line_array_syn_top.qor.rpt --max-critical-path $(QOR_DWT97_COL_ARRAY_MAX_CRIT_NS) --max-cell-area $(QOR_DWT97_COL_ARRAY_MAX_CELL_AREA)

check_2d_97_line_qor:
	python3 check_qor.py ../reports/dwt_2d_97_line_stream_syn_top.qor.rpt --max-critical-path $(QOR_2D_97_LINE_MAX_CRIT_NS) --max-cell-area $(QOR_2D_97_LINE_MAX_CELL_AREA)

check_n5_line_qor: check_2d_53_line_qor check_dwt97_col_line_qor check_dwt97_col_line_array_qor check_2d_97_line_qor check_2d_97_n4_qor

check_2d_97_n2_qor:
	python3 check_qor.py ../reports/dwt_2d_97_syn_top.qor.rpt --max-critical-path $(QOR_97_MAX_CRIT_NS)

check_2d_97_n3_qor:
	python3 check_qor.py ../reports/dwt_2d_97_syn_top.qor.rpt --max-critical-path $(QOR_97_N3_MAX_CRIT_NS)

check_2d_97_n4_qor:
	python3 check_qor.py ../reports/dwt_2d_97_syn_top.qor.rpt --max-critical-path $(QOR_97_N4_MAX_CRIT_NS) --max-cell-area $(QOR_97_N4_MAX_CELL_AREA)

clean:
	rm -rf ../reports/*
	rm -rf alib-52 default.svf command.log filenames.log filenames_*.log
	rm -rf *.db *.mr *.pvk *-verilog.pvl *-verilog.syn
