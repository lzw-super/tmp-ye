VCS ?= vcs
CC  ?= gcc

COMMON_FILELIST = filelist.f
TOP_1D = tb_dwt_1d_53
FILELIST_1D = filelist_1d.f
SIMV_1D = simv_1d
LOG_1D_COMPILE = compile_1d.log
LOG_1D_RUN = run_1d.log
TOP_2D = tb_dwt_2d_frame
FILELIST_2D = filelist_2d.f
SIMV_2D = simv_2d
LOG_2D_COMPILE = compile_2d.log
LOG_2D_RUN = run_2d.log
TOP_2D_VECTORS = tb_dwt_2d_vectors
FILELIST_2D_VECTORS = filelist_2d_vectors.f
SIMV_2D_VECTORS = simv_2d_vectors
LOG_2D_VECTORS_COMPILE = compile_2d_vectors.log
LOG_2D_VECTORS_RUN = run_2d_vectors.log
TOP_DWT_TOP = tb_dwt_top
FILELIST_TOP = filelist_top.f
SIMV_TOP = simv_top
LOG_TOP_COMPILE = compile_top.log
LOG_TOP_RUN = run_top.log
TOP_IDWT_2D = tb_idwt_2d_vectors
FILELIST_IDWT_2D = filelist_idwt_2d.f
SIMV_IDWT_2D = simv_idwt_2d
LOG_IDWT_2D_COMPILE = compile_idwt_2d.log
LOG_IDWT_2D_RUN = run_idwt_2d.log
TOP_2D_MULTILEVEL = tb_dwt_2d_multilevel_vectors
FILELIST_2D_MULTILEVEL = filelist_2d_multilevel.f
SIMV_2D_MULTILEVEL = simv_2d_multilevel
LOG_2D_MULTILEVEL_COMPILE = compile_2d_multilevel.log
LOG_2D_MULTILEVEL_RUN = run_2d_multilevel.log
TOP_2D_LINE = tb_dwt_2d_line_vectors
FILELIST_2D_LINE = filelist_2d_53_line_stream.f
SIMV_2D_LINE = simv_2d_line
LOG_2D_LINE_COMPILE = compile_2d_line.log
LOG_2D_LINE_RUN = run_2d_line.log
TOP_2D_LINE_M1 = tb_dwt_2d_line_vectors
FILELIST_2D_LINE_M1 = filelist_2d_line.f
SIMV_2D_LINE_M1 = simv_2d_line_m1
LOG_2D_LINE_M1_COMPILE = compile_2d_line_m1.log
LOG_2D_LINE_M1_RUN = run_2d_line_m1.log
TOP_2D_53_LINE_STREAM = tb_dwt_2d_line_vectors
FILELIST_2D_53_LINE_STREAM = filelist_2d_53_line_stream.f
SIMV_2D_53_LINE_STREAM = simv_2d_53_line_stream
LOG_2D_53_LINE_STREAM_COMPILE = compile_2d_53_line_stream.log
LOG_2D_53_LINE_STREAM_RUN = run_2d_53_line_stream.log
TOP_2D_97 = tb_dwt_2d_97_vectors
FILELIST_2D_97 = filelist_2d_97.f
SIMV_2D_97 = simv_2d_97
LOG_2D_97_COMPILE = compile_2d_97.log
LOG_2D_97_RUN = run_2d_97.log
TOP_2D_97_LINE_STREAM = tb_dwt_2d_97_vectors
FILELIST_2D_97_LINE_STREAM = filelist_2d_97_line_stream.f
SIMV_2D_97_LINE_STREAM = simv_2d_97_line_stream
LOG_2D_97_LINE_STREAM_COMPILE = compile_2d_97_line_stream.log
LOG_2D_97_LINE_STREAM_RUN = run_2d_97_line_stream.log
TOP_DWT53_COL_LINE = tb_dwt53_col_line_buffer
FILELIST_DWT53_COL_LINE = filelist_dwt53_col_line_buffer.f
SIMV_DWT53_COL_LINE = simv_dwt53_col_line_buffer
LOG_DWT53_COL_LINE_COMPILE = compile_dwt53_col_line_buffer.log
LOG_DWT53_COL_LINE_RUN = run_dwt53_col_line_buffer.log
TOP_DWT53_COL_ARRAY = tb_dwt53_col_line_array
FILELIST_DWT53_COL_ARRAY = filelist_dwt53_col_line_array.f
SIMV_DWT53_COL_ARRAY = simv_dwt53_col_line_array
LOG_DWT53_COL_ARRAY_COMPILE = compile_dwt53_col_line_array.log
LOG_DWT53_COL_ARRAY_RUN = run_dwt53_col_line_array.log
TOP_DWT97_COL_LINE = tb_dwt97_col_line_buffer
FILELIST_DWT97_COL_LINE = filelist_dwt97_col_line_buffer.f
SIMV_DWT97_COL_LINE = simv_dwt97_col_line_buffer
LOG_DWT97_COL_LINE_COMPILE = compile_dwt97_col_line_buffer.log
LOG_DWT97_COL_LINE_RUN = run_dwt97_col_line_buffer.log
TOP_DWT97_COL_ARRAY = tb_dwt97_col_line_array
FILELIST_DWT97_COL_ARRAY = filelist_dwt97_col_line_array.f
SIMV_DWT97_COL_ARRAY = simv_dwt97_col_line_array
LOG_DWT97_COL_ARRAY_COMPILE = compile_dwt97_col_line_array.log
LOG_DWT97_COL_ARRAY_RUN = run_dwt97_col_line_array.log
VECTOR_CASE ?= ../sw/vectors/case_002_random_8x8
VECTOR_CASE_LIST ?= vector_cases.txt
MULTILEVEL_VECTOR_CASE_LIST ?= multilevel_vector_cases.txt
VECTOR_97_CASE_LIST ?= vector_cases_97.txt

VCS_COMPILE_OPTS = \
	-full64 \
	-sverilog \
	-timescale=1ns/1ps \
	-LDFLAGS -Wl,--no-as-needed \
	-debug_acc+all \
	-kdb

.PHONY: all vcs_1d run_1d vcs_2d run_2d vcs_2d_vectors run_2d_vectors vcs_top run_top vcs_idwt_2d run_idwt_2d vcs_2d_multilevel run_2d_multilevel vcs_2d_line run_2d_line_vectors vcs_2d_line_m1 run_2d_line_m1_vectors vcs_2d_53_line_stream run_2d_53_line_stream_vectors vcs_2d_97 run_2d_97_vectors vcs_2d_97_line_stream run_2d_97_line_stream_vectors vcs_dwt53_col_line_buffer run_dwt53_col_line_buffer vcs_dwt53_col_line_array run_dwt53_col_line_array vcs_dwt97_col_line_buffer run_dwt97_col_line_buffer vcs_dwt97_col_line_array run_dwt97_col_line_array regression regression_vectors list clean

all: regression

list:
	@cat $(COMMON_FILELIST)

pthread_yield_shim.o: pthread_yield_shim.c
	$(CC) -c $< -o $@

vcs_1d: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_1D_COMPILE) -top $(TOP_1D) -f $(FILELIST_1D) pthread_yield_shim.o -o $(SIMV_1D)

run_1d: vcs_1d
	./$(SIMV_1D) -l $(LOG_1D_RUN)

vcs_2d: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_2D_COMPILE) -top $(TOP_2D) -f $(FILELIST_2D) pthread_yield_shim.o -o $(SIMV_2D)

run_2d: vcs_2d
	./$(SIMV_2D) -l $(LOG_2D_RUN)

vcs_2d_vectors: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_2D_VECTORS_COMPILE) -top $(TOP_2D_VECTORS) -f $(FILELIST_2D_VECTORS) pthread_yield_shim.o -o $(SIMV_2D_VECTORS)

run_2d_vectors: vcs_2d_vectors
	./$(SIMV_2D_VECTORS) +CASE=$(VECTOR_CASE) -l $(LOG_2D_VECTORS_RUN)

regression:
	$(MAKE) clean
	$(MAKE) run_1d
	$(MAKE) clean
	$(MAKE) run_2d

regression_vectors: vcs_2d_vectors
	./$(SIMV_2D_VECTORS) +CASE_LIST=$(VECTOR_CASE_LIST) -l $(LOG_2D_VECTORS_RUN)

vcs_top: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_TOP_COMPILE) -top $(TOP_DWT_TOP) -f $(FILELIST_TOP) pthread_yield_shim.o -o $(SIMV_TOP)

run_top: vcs_top
	./$(SIMV_TOP) -l $(LOG_TOP_RUN)

vcs_idwt_2d: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_IDWT_2D_COMPILE) -top $(TOP_IDWT_2D) -f $(FILELIST_IDWT_2D) pthread_yield_shim.o -o $(SIMV_IDWT_2D)

run_idwt_2d: vcs_idwt_2d
	./$(SIMV_IDWT_2D) +CASE_LIST=$(VECTOR_CASE_LIST) -l $(LOG_IDWT_2D_RUN)

vcs_2d_multilevel: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_2D_MULTILEVEL_COMPILE) -top $(TOP_2D_MULTILEVEL) -f $(FILELIST_2D_MULTILEVEL) pthread_yield_shim.o -o $(SIMV_2D_MULTILEVEL)

run_2d_multilevel: vcs_2d_multilevel
	./$(SIMV_2D_MULTILEVEL) +CASE_LIST=$(MULTILEVEL_VECTOR_CASE_LIST) -l $(LOG_2D_MULTILEVEL_RUN)

vcs_2d_line: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) +define+DWT_2D_LINE_DUT=dwt_2d_53_line_stream -l $(LOG_2D_LINE_COMPILE) -top $(TOP_2D_LINE) -f $(FILELIST_2D_LINE) pthread_yield_shim.o -o $(SIMV_2D_LINE)

run_2d_line_vectors: vcs_2d_line
	./$(SIMV_2D_LINE) +CASE_LIST=$(VECTOR_CASE_LIST) -l $(LOG_2D_LINE_RUN)

vcs_2d_line_m1: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_2D_LINE_M1_COMPILE) -top $(TOP_2D_LINE_M1) -f $(FILELIST_2D_LINE_M1) pthread_yield_shim.o -o $(SIMV_2D_LINE_M1)

run_2d_line_m1_vectors: vcs_2d_line_m1
	./$(SIMV_2D_LINE_M1) +CASE_LIST=$(VECTOR_CASE_LIST) -l $(LOG_2D_LINE_M1_RUN)

vcs_2d_53_line_stream: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) +define+DWT_2D_LINE_DUT=dwt_2d_53_line_stream -l $(LOG_2D_53_LINE_STREAM_COMPILE) -top $(TOP_2D_53_LINE_STREAM) -f $(FILELIST_2D_53_LINE_STREAM) pthread_yield_shim.o -o $(SIMV_2D_53_LINE_STREAM)

run_2d_53_line_stream_vectors: vcs_2d_53_line_stream
	./$(SIMV_2D_53_LINE_STREAM) +CASE_LIST=$(VECTOR_CASE_LIST) -l $(LOG_2D_53_LINE_STREAM_RUN)

vcs_2d_97: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_2D_97_COMPILE) -top $(TOP_2D_97) -f $(FILELIST_2D_97) pthread_yield_shim.o -o $(SIMV_2D_97)

run_2d_97_vectors: vcs_2d_97
	./$(SIMV_2D_97) +CASE_LIST=$(VECTOR_97_CASE_LIST) -l $(LOG_2D_97_RUN)

vcs_2d_97_line_stream: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) +define+DWT_2D_97_DUT=dwt_2d_97_line_stream -l $(LOG_2D_97_LINE_STREAM_COMPILE) -top $(TOP_2D_97_LINE_STREAM) -f $(FILELIST_2D_97_LINE_STREAM) pthread_yield_shim.o -o $(SIMV_2D_97_LINE_STREAM)

run_2d_97_line_stream_vectors: vcs_2d_97_line_stream
	./$(SIMV_2D_97_LINE_STREAM) +CASE_LIST=$(VECTOR_97_CASE_LIST) -l $(LOG_2D_97_LINE_STREAM_RUN)

vcs_dwt53_col_line_buffer: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_DWT53_COL_LINE_COMPILE) -top $(TOP_DWT53_COL_LINE) -f $(FILELIST_DWT53_COL_LINE) pthread_yield_shim.o -o $(SIMV_DWT53_COL_LINE)

run_dwt53_col_line_buffer: vcs_dwt53_col_line_buffer
	./$(SIMV_DWT53_COL_LINE) -l $(LOG_DWT53_COL_LINE_RUN)

vcs_dwt53_col_line_array: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_DWT53_COL_ARRAY_COMPILE) -top $(TOP_DWT53_COL_ARRAY) -f $(FILELIST_DWT53_COL_ARRAY) pthread_yield_shim.o -o $(SIMV_DWT53_COL_ARRAY)

run_dwt53_col_line_array: vcs_dwt53_col_line_array
	./$(SIMV_DWT53_COL_ARRAY) -l $(LOG_DWT53_COL_ARRAY_RUN)

vcs_dwt97_col_line_buffer: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_DWT97_COL_LINE_COMPILE) -top $(TOP_DWT97_COL_LINE) -f $(FILELIST_DWT97_COL_LINE) pthread_yield_shim.o -o $(SIMV_DWT97_COL_LINE)

run_dwt97_col_line_buffer: vcs_dwt97_col_line_buffer
	./$(SIMV_DWT97_COL_LINE) -l $(LOG_DWT97_COL_LINE_RUN)

vcs_dwt97_col_line_array: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -l $(LOG_DWT97_COL_ARRAY_COMPILE) -top $(TOP_DWT97_COL_ARRAY) -f $(FILELIST_DWT97_COL_ARRAY) pthread_yield_shim.o -o $(SIMV_DWT97_COL_ARRAY)

run_dwt97_col_line_array: vcs_dwt97_col_line_array
	./$(SIMV_DWT97_COL_ARRAY) -l $(LOG_DWT97_COL_ARRAY_RUN)

clean:
	rm -rf csrc simv simv.daidir simv_1d simv_1d.daidir simv_2d simv_2d.daidir simv_2d_vectors simv_2d_vectors.daidir simv_top simv_top.daidir simv_idwt_2d simv_idwt_2d.daidir simv_2d_multilevel simv_2d_multilevel.daidir simv_2d_line simv_2d_line.daidir simv_2d_line_m1 simv_2d_line_m1.daidir simv_2d_53_line_stream simv_2d_53_line_stream.daidir simv_2d_97 simv_2d_97.daidir simv_2d_97_line_stream simv_2d_97_line_stream.daidir simv_dwt53_col_line_buffer simv_dwt53_col_line_buffer.daidir simv_dwt53_col_line_array simv_dwt53_col_line_array.daidir simv_dwt97_col_line_buffer simv_dwt97_col_line_buffer.daidir simv_dwt97_col_line_array simv_dwt97_col_line_array.daidir ucli.key *.log *.vpd *.fsdb *.key DVEfiles verdiLog novas.* *.o
