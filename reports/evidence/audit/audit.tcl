foreach f $env(G6_LEFS) {read_lef $f}
foreach f $env(G6_LIBS) {read_liberty $f}
read_verilog $env(G6_NETLIST)
link_design $env(G6_TOP)
source $env(G6_SDC)
report_units
report_clock_properties [get_clocks clk]
report_worst_slack -max -digits 6 > setup.rpt
report_worst_slack -min -digits 6 > hold.rpt
report_clock_min_period > internal.rpt
report_clock_min_period -include_port_paths > ports.rpt
report_checks -path_delay max -group_path_count 1 -digits 6 > path.rpt
report_checks -path_delay max -from [all_registers] -to [all_registers] -group_path_count 1 -digits 6 > register.rpt
report_check_types -max_slew -max_capacitance -max_fanout -violators > drvs.rpt
check_setup -verbose > check.rpt
# Sensitivity scenarios only. Uniform global activity, no design traces.
foreach a {0.01 0.10} {
    set_power_activity -global -activity $a -duty 0.5
    report_power -digits 6 > power-$a.rpt
}
