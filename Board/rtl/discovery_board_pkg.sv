// discovery_board_pkg.sv
//
// This package says which Raspberry Pi header pins the PolarFire SoC Discovery Kit
// gives the fabric. RpiFabricOwned has a 1 for each BCM GPIO number whose pin is a fabric
// (bank 1) ball: GPIO2 to GPIO6 and GPIO12 to GPIO27. GPIO0, GPIO1 and GPIO7 to GPIO11
// are MSS I/O balls, which the MSS drives (Board/README.md, section 4.5).
// Board/tools/make_pdc.py checks this mask against pins.csv.

package discovery_board_pkg;
  // verilator lint_off UNUSEDPARAM

  localparam logic [27:0] RpiFabricOwned = 28'hffff07c;

endpackage
