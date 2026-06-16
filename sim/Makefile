VCS ?= vcs
CC  ?= gcc

TOP_1D = tb_dwt_1d_53
FILELIST_1D = filelist_1d.f
SIMV_1D = simv_1d

VCS_COMPILE_OPTS = \
	-full64 \
	-sverilog \
	-timescale=1ns/1ps \
	-LDFLAGS -Wl,--no-as-needed \
	-debug_acc+all \
	-kdb \
	-l compile_1d.log

.PHONY: all vcs_1d run_1d clean

all: run_1d

pthread_yield_shim.o: pthread_yield_shim.c
	$(CC) -c $< -o $@

vcs_1d: pthread_yield_shim.o
	$(VCS) $(VCS_COMPILE_OPTS) -top $(TOP_1D) -f $(FILELIST_1D) pthread_yield_shim.o -o $(SIMV_1D)

run_1d: vcs_1d
	./$(SIMV_1D) -l run_1d.log

clean:
	rm -rf csrc simv simv.daidir simv_1d simv_1d.daidir ucli.key *.log *.vpd *.fsdb *.key DVEfiles verdiLog novas.* *.o
