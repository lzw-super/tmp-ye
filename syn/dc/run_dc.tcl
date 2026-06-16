set TOP dwt_2d_frame_syn_top

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set PROJECT_ROOT [file normalize "$SCRIPT_DIR/../.."]
set REPORT_DIR "$PROJECT_ROOT/syn/reports"
file mkdir $REPORT_DIR

set DEFAULT_NANGATE45_DB "/home/synopsys/syn/pdks/OpenROAD-flow-scripts/flow/platforms/nangate45/db/nangate.db"

if {[info exists ::env(NANGATE45_DB)] && [file exists $::env(NANGATE45_DB)]} {
    set NANGATE45_DB $::env(NANGATE45_DB)
} elseif {[file exists $DEFAULT_NANGATE45_DB]} {
    set NANGATE45_DB $DEFAULT_NANGATE45_DB
} else {
    error "Set NANGATE45_DB to the Nangate45 .db file"
}

puts "INFO: Using Nangate45 DB: $NANGATE45_DB"

set_app_var search_path [list "$PROJECT_ROOT/rtl" "$SCRIPT_DIR"]
set_app_var target_library [list $NANGATE45_DB]
set_app_var link_library [concat "*" $target_library]

analyze -format sverilog [list \
    "$PROJECT_ROOT/rtl/dwt_pkg.sv" \
    "$PROJECT_ROOT/rtl/dwt_2d_frame.sv" \
    "$SCRIPT_DIR/dwt_2d_frame_syn_top.sv" \
]

elaborate $TOP
current_design $TOP
link

uniquify
check_design > "$REPORT_DIR/${TOP}.pre_compile.check_design.rpt"

source "$SCRIPT_DIR/constraints.sdc"

compile_ultra

check_design > "$REPORT_DIR/${TOP}.check_design.rpt"
report_timing -max_paths 20 > "$REPORT_DIR/${TOP}.timing.rpt"
report_area -hierarchy > "$REPORT_DIR/${TOP}.area.rpt"
report_power > "$REPORT_DIR/${TOP}.power.rpt"
report_qor > "$REPORT_DIR/${TOP}.qor.rpt"
report_constraint -all_violators > "$REPORT_DIR/${TOP}.constraints.rpt"

write -format ddc -hierarchy -output "$REPORT_DIR/${TOP}.ddc"
write -format verilog -hierarchy -output "$REPORT_DIR/${TOP}.mapped.v"
write_sdc "$REPORT_DIR/${TOP}.mapped.sdc"

puts "INFO: DC synthesis completed for $TOP"
