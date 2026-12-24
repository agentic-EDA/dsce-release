# No placement, physical wire delays or SRAM Liberty arcs.
set platform $env(NANGATE45_ROOT)
read_lef $platform/lef/NangateOpenCellLibrary.tech.lef
read_lef $platform/lef/NangateOpenCellLibrary.macro.mod.lef
read_lef $env(R6_LEF)
read_liberty $env(GROUP_LIB)
read_verilog integrated.v
link_design $env(CHECK_TOP)
source $env(G6_SDC)
report_design_area
report_cell_usage -file usage.rpt
check_setup -verbose > check_setup.rpt
report_check_types -max_slew -max_capacitance -max_fanout -violators > electrical.rpt
foreach type {min max} {
    report_worst_slack -$type -digits 6
    report_tns -$type -digits 6
    report_checks -path_delay $type -digits 6 -group_path_count 5 > $type.rpt
}
# The all-register filter allocates timing tags for each launch point.
if {$env(CHECK_TOP) eq "pair_top"} {
    report_checks -path_delay max -from [all_registers] -to [all_registers] -digits 6 > reg.rpt
    if {[info exists env(DSCE_REPAIR)]} {
        report_checks -path_delay max -group_path_count 400 -fields {capacitance slew fanout} -digits 6 > critical.rpt
    } else {
        set_power_activity -input -activity 0.1 -duty 0.5
        report_power -digits 6 > power.rpt
    }
}
