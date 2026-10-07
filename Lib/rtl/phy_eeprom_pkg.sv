// phy_eeprom_pkg.sv
//
// This package defines the result codes of a phy_eeprom operation.

package phy_eeprom_pkg;

  typedef enum logic [2:0] {
    EepromOk             = 3'd0,
    EepromAddressRange   = 3'd1,  // the address is beyond EepromBytes
    EepromWriteLocked    = 3'd2,  // write_enable_i was low
    EepromWriteProtected = 3'd3,  // inside the protected window without protect_override_i
    EepromBusDenied      = 3'd4,  // the MDIO bus was not granted in time
    EepromNoPhy          = 3'd5,  // the PHY did not answer on MDIO
    EepromPhyTimeout     = 3'd6   // the PHY never reported the EEPROM ready
  } phy_eeprom_error_e;

endpackage
