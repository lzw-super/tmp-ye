VCS ?= vcs
CC  ?= gcc

TOP_1D = tb_dwt_1d_53
FILELIST_1D = filelist_1d.f
SIMV_1D = simv_1d
TOP_2D = tb_dwt_2d_frame
FILELIST_2D = filelist_2d.f
SIMV_2D = simv_2d

VCS_COMPILE_OPTS = \
	-full64 \
	-sverilog \
	-timescale=1ns/1ps \
	-LDFLAGS -Wl,--no-as-needed \
	-debug_acc+all \
	-kdb \
	-l compile_1d.log

.PHONY: all vcs_1d run_1d vcs_2d run_2d clean

all: run_1d

pthread_yield_shim.o: pthread_yield_shim.c
	$(CC) -c $< -o $@

vcs_1d: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -top $(TOP_1D) -f $(FILELIST_1D) pthread_yield_shim.o -o $(SIMV_1D)

run_1d: vcs_1d
	./$(SIMV_1D) -l run_1d.log

vcs_2d: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -top $(TOP_2D) -f $(FILELIST_2D) pthread_yield_shim.o -o $(SIMV_2D)

run_2d: vcs_2d
	./$(SIMV_2D) -l run_2d.log

clean:
	rm -rf csrc simv simv.daidir simv_1d simv_1d.daidir simv_2d simv_2d.daidir ucli.key *.log *.vpd *.fsdb *.key DVEfiles verdiLog novas.* *.o
