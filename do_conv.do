#====================================================
# run.do - ModelSim script for converter
#====================================================

# Clean previous work
if {[file exists work]} {
    file delete -force work
}

# Create library
vlib work
vmap work work

# Compile RTL + testbench (only top-level files)
vlog -sv apb_slave.sv
vlog -sv converter_ram.sv
vlog -sv parallel_master.sv
vlog -sv converter_fsm.sv
vlog -sv converter_top.sv
vlog -sv tb_converter_top.sv

# Load simulation
vsim -voptargs=+acc work.tb_converter_top

# Add waves (all top-level signals)
add wave -radix hex /tb_converter_top/*

# Run simulation
run -all