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

VCS_COMPILE_OPTS = \
	-full64 \
	-sverilog \
	-timescale=1ns/1ps \
	-LDFLAGS -Wl,--no-as-needed \
	-debug_acc+all \
	-kdb

.PHONY: all vcs_1d run_1d vcs_2d run_2d regression list clean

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

regression:
	$(MAKE) clean
	$(MAKE) run_1d
	$(MAKE) clean
	$(MAKE) run_2d

clean:
	rm -rf csrc simv simv.daidir simv_1d simv_1d.daidir simv_2d simv_2d.daidir ucli.key *.log *.vpd *.fsdb *.key DVEfiles verdiLog novas.* *.o
