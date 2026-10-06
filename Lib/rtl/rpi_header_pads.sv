// rpi_header_pads.sv
//
// Joins an rpi_header_if to the pad signals of the FPGA. pad_io has one bit for each
// pin in Owned, in order of BCM number, lowest first. An output-enabled pin drives
// its pad; an unowned pin reads as 0.

module rpi_header_pads #(
  parameter logic [27:0] Owned = '1
) (
  rpi_header_if.pads hdr,
  inout  wire [$countones(Owned)-1:0] pad_io
);

  for (genvar pin = 0; pin < 28; pin++) begin : g_pin
    if (Owned[pin]) begin : g_owned
      localparam int unsigned PadIndex = $countones(Owned & ((28'd1 << pin) - 28'd1));
      assign pad_io[PadIndex] = hdr.gpio_oe[pin] ? hdr.gpio_o[pin] : 1'bz;
      assign hdr.gpio_i[pin]  = pad_io[PadIndex];
    end else begin : g_missing
      assign hdr.gpio_i[pin]  = 1'b0;
    end
  end

endmodule
