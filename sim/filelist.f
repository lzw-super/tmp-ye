# Unified source inventory for DWT RTL simulation.
# Per-testbench builds still use filelist_1d.f or filelist_2d.f to avoid
# compiling unrelated top modules during quick runs.

../rtl/dwt_pkg.sv
../rtl/dwt_1d_53.sv
../rtl/dwt_frame_mem.sv
../rtl/dwt_subband_writer.sv
../rtl/dwt_2d_frame.sv
../tb/tb_dwt_1d_53.sv
../tb/tb_dwt_2d_frame.sv
