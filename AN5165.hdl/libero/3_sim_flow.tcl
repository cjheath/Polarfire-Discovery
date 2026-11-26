# Replaces Microchip's src/3_sim_flow.tcl in the build copy. Microchip's testbench reaches inside
# the original modules by name, so it does not apply to the rewrite. The simulations of this
# repository (make test-hdl) are the tests of the gateware.

save_project
puts "Simulation skipped: make test-hdl simulates the rewrite\n"
