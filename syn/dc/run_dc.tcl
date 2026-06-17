set TOP dwt_2d_frame_syn_top

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set PROJECT_ROOT [file normalize "$SCRIPT_DIR/../.."]
set REPORT_DIR "$PROJECT_ROOT/syn/reports"
file mkdir $REPORT_DIR

if {[info exists ::env(SYN_TOP)] && ($::env(SYN_TOP) ne "")} {
    set TOP $::env(SYN_TOP)
}

if {[info exists ::env(SYN_TOP_FILE)] && ($::env(SYN_TOP_FILE) ne "")} {
    set SYN_TOP_FILE "$SCRIPT_DIR/$::env(SYN_TOP_FILE)"
} else {
    set SYN_TOP_FILE "$SCRIPT_DIR/${TOP}.sv"
}

if {![file exists $SYN_TOP_FILE]} {
    error "Cannot find synthesis top file: $SYN_TOP_FILE"
}

set COMPILE_MODE "ultra"
if {[info exists ::env(COMPILE_MODE)] && ($::env(COMPILE_MODE) ne "")} {
    set COMPILE_MODE $::env(COMPILE_MODE)
}

set DEFAULT_NANGATE45_DB "/home/synopsys/syn/pdks/OpenROAD-flow-scripts/flow/platforms/nangate45/db/nangate.db"

if {[info exists ::env(NANGATE45_DB)] && [file exists $::env(NANGATE45_DB)]} {
    set NANGATE45_DB $::env(NANGATE45_DB)
} elseif {[file exists $DEFAULT_NANGATE45_DB]} {
    set NANGATE45_DB $DEFAULT_NANGATE45_DB
} else {
    error "Set NANGATE45_DB to the Nangate45 .db file"
}

puts "INFO: Using Nangate45 DB: $NANGATE45_DB"
puts "INFO: Using synthesis top: $TOP"
puts "INFO: Using synthesis top file: $SYN_TOP_FILE"
puts "INFO: Using compile mode: $COMPILE_MODE"

set_app_var search_path [list "$PROJECT_ROOT/rtl" "$SCRIPT_DIR"]
set_app_var target_library [list $NANGATE45_DB]
set_app_var link_library [concat "*" $target_library]

set RTL_FILES [list \
    "$PROJECT_ROOT/rtl/dwt_pkg.sv" \
    "$PROJECT_ROOT/rtl/dwt_subband_writer.sv" \
    "$PROJECT_ROOT/rtl/dwt_2d_frame.sv" \
]

if {[info exists ::env(EXTRA_RTL)] && ($::env(EXTRA_RTL) ne "")} {
    set EXTRA_RTL_LIST [string map {"," " "} $::env(EXTRA_RTL)]
    foreach RTL_FILE $EXTRA_RTL_LIST {
        if {[file pathtype $RTL_FILE] eq "absolute"} {
            set EXTRA_FILE [file normalize $RTL_FILE]
        } else {
            set EXTRA_FILE [file normalize "$PROJECT_ROOT/$RTL_FILE"]
        }

        if {![file exists $EXTRA_FILE]} {
            error "Cannot find extra RTL file: $EXTRA_FILE"
        }

        lappend RTL_FILES $EXTRA_FILE
    }
}

lappend RTL_FILES $SYN_TOP_FILE

puts "INFO: RTL analyze files:"
foreach RTL_FILE $RTL_FILES {
    puts "INFO:   $RTL_FILE"
}

analyze -format sverilog $RTL_FILES

elaborate $TOP
current_design $TOP
link

uniquify
check_design > "$REPORT_DIR/${TOP}.pre_compile.check_design.rpt"

source "$SCRIPT_DIR/constraints.sdc"

if {$COMPILE_MODE eq "standard"} {
    compile
} else {
    compile_ultra
}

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
