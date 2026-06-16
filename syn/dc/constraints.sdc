create_clock -name clk -period 10.0 [get_ports clk]
set_clock_uncertainty -setup 0.2 [get_clocks clk]
set_clock_uncertainty -hold 0.0 [get_clocks clk]

set input_ports [remove_from_collection [all_inputs] [get_ports clk]]
if {[sizeof_collection $input_ports] > 0} {
    set_input_delay 1.0 -clock clk $input_ports
}

set output_ports [all_outputs]
if {[sizeof_collection $output_ports] > 0} {
    set_output_delay 1.0 -clock clk $output_ports
}

set_false_path -from [get_ports rst_n]
set_max_fanout 16 [current_design]
