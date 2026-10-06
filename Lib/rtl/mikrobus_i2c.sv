// mikrobus_i2c.sv
//
// Connects an i2c_if to the SCL and SDA pins of a mikroBUS socket.

module mikrobus_i2c (
  i2c_if.bus       i2c,
  mikrobus_if.i2c  socket
);

  assign socket.scl_o  = i2c.scl_o;
  assign socket.scl_oe = i2c.scl_oe;
  assign socket.sda_o  = i2c.sda_o;
  assign socket.sda_oe = i2c.sda_oe;
  assign i2c.scl_i     = socket.scl_i;
  assign i2c.sda_i     = socket.sda_i;

endmodule
