# DSCE v2 G6: 8.330 ns, 2 ns I/O delays, 20 fF output load.
# rst_n is a synchronous data/reset input and intentionally remains constrained.
# No false paths, multicycle paths, propagated clocks or physical RC are assumed.
create_clock -name clk -period 8.330 [get_ports clk]
set g6_data_inputs [get_ports -filter "direction == input && name != clk"]
set_input_delay 2.000 -clock clk $g6_data_inputs
set_output_delay 2.000 -clock clk [all_outputs]
set_driving_cell -lib_cell BUF_X1 $g6_data_inputs
# NangateOpenCellLibrary_typical uses 1 fF as its capacitance unit.
set_load 20.000 [all_outputs]
