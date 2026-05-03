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

# Compile RTL modules
vlog -sv rtl/apb_slave.sv
vlog -sv rtl/converter_ram.sv
vlog -sv rtl/parallel_master.sv
vlog -sv rtl/converter_fsm.sv
vlog -sv rtl/converter_top.sv

# Compile top-level testbench (includes all tb files)
vlog -sv tb/tb_converter_top.sv

# Load simulation
vsim -voptargs=+acc work.tb_converter_top

# Add waves (all top-level signals)
add wave -radix hex /tb_converter_top/*

# Run simulation
run -all