// core_fft_twiddle_rom.sv
//
// This is the FFT twiddle table of AN5165.hdl/DemoHardware.md section 7.2:
//   W[k] = (round(32767 cos(2 pi k / 256)), round(-32767 sin(2 pi k / 256))),
// for k = 0 to 127. CoreIP/tools/generate_twiddle_rom.py generates it from
// CoreIP/model/corefft.py, so do not edit it by hand.
//
// The read is synchronous: the entry for address_i appears after the clock edge.

module core_fft_twiddle_rom (
  input  logic               clk_i,
  input  logic        [6:0]  address_i,
  output logic signed [15:0] real_o,
  output logic signed [15:0] imaginary_o
);

  always_ff @(posedge clk_i) begin
    unique case (address_i)
      7'd0: begin real_o <= 16'sd32767; imaginary_o <= 16'sd0; end
      7'd1: begin real_o <= 16'sd32757; imaginary_o <= -16'sd804; end
      7'd2: begin real_o <= 16'sd32728; imaginary_o <= -16'sd1608; end
      7'd3: begin real_o <= 16'sd32678; imaginary_o <= -16'sd2410; end
      7'd4: begin real_o <= 16'sd32609; imaginary_o <= -16'sd3212; end
      7'd5: begin real_o <= 16'sd32521; imaginary_o <= -16'sd4011; end
      7'd6: begin real_o <= 16'sd32412; imaginary_o <= -16'sd4808; end
      7'd7: begin real_o <= 16'sd32285; imaginary_o <= -16'sd5602; end
      7'd8: begin real_o <= 16'sd32137; imaginary_o <= -16'sd6393; end
      7'd9: begin real_o <= 16'sd31971; imaginary_o <= -16'sd7179; end
      7'd10: begin real_o <= 16'sd31785; imaginary_o <= -16'sd7962; end
      7'd11: begin real_o <= 16'sd31580; imaginary_o <= -16'sd8739; end
      7'd12: begin real_o <= 16'sd31356; imaginary_o <= -16'sd9512; end
      7'd13: begin real_o <= 16'sd31113; imaginary_o <= -16'sd10278; end
      7'd14: begin real_o <= 16'sd30852; imaginary_o <= -16'sd11039; end
      7'd15: begin real_o <= 16'sd30571; imaginary_o <= -16'sd11793; end
      7'd16: begin real_o <= 16'sd30273; imaginary_o <= -16'sd12539; end
      7'd17: begin real_o <= 16'sd29956; imaginary_o <= -16'sd13279; end
      7'd18: begin real_o <= 16'sd29621; imaginary_o <= -16'sd14010; end
      7'd19: begin real_o <= 16'sd29268; imaginary_o <= -16'sd14732; end
      7'd20: begin real_o <= 16'sd28898; imaginary_o <= -16'sd15446; end
      7'd21: begin real_o <= 16'sd28510; imaginary_o <= -16'sd16151; end
      7'd22: begin real_o <= 16'sd28105; imaginary_o <= -16'sd16846; end
      7'd23: begin real_o <= 16'sd27683; imaginary_o <= -16'sd17530; end
      7'd24: begin real_o <= 16'sd27245; imaginary_o <= -16'sd18204; end
      7'd25: begin real_o <= 16'sd26790; imaginary_o <= -16'sd18868; end
      7'd26: begin real_o <= 16'sd26319; imaginary_o <= -16'sd19519; end
      7'd27: begin real_o <= 16'sd25832; imaginary_o <= -16'sd20159; end
      7'd28: begin real_o <= 16'sd25329; imaginary_o <= -16'sd20787; end
      7'd29: begin real_o <= 16'sd24811; imaginary_o <= -16'sd21403; end
      7'd30: begin real_o <= 16'sd24279; imaginary_o <= -16'sd22005; end
      7'd31: begin real_o <= 16'sd23731; imaginary_o <= -16'sd22594; end
      7'd32: begin real_o <= 16'sd23170; imaginary_o <= -16'sd23170; end
      7'd33: begin real_o <= 16'sd22594; imaginary_o <= -16'sd23731; end
      7'd34: begin real_o <= 16'sd22005; imaginary_o <= -16'sd24279; end
      7'd35: begin real_o <= 16'sd21403; imaginary_o <= -16'sd24811; end
      7'd36: begin real_o <= 16'sd20787; imaginary_o <= -16'sd25329; end
      7'd37: begin real_o <= 16'sd20159; imaginary_o <= -16'sd25832; end
      7'd38: begin real_o <= 16'sd19519; imaginary_o <= -16'sd26319; end
      7'd39: begin real_o <= 16'sd18868; imaginary_o <= -16'sd26790; end
      7'd40: begin real_o <= 16'sd18204; imaginary_o <= -16'sd27245; end
      7'd41: begin real_o <= 16'sd17530; imaginary_o <= -16'sd27683; end
      7'd42: begin real_o <= 16'sd16846; imaginary_o <= -16'sd28105; end
      7'd43: begin real_o <= 16'sd16151; imaginary_o <= -16'sd28510; end
      7'd44: begin real_o <= 16'sd15446; imaginary_o <= -16'sd28898; end
      7'd45: begin real_o <= 16'sd14732; imaginary_o <= -16'sd29268; end
      7'd46: begin real_o <= 16'sd14010; imaginary_o <= -16'sd29621; end
      7'd47: begin real_o <= 16'sd13279; imaginary_o <= -16'sd29956; end
      7'd48: begin real_o <= 16'sd12539; imaginary_o <= -16'sd30273; end
      7'd49: begin real_o <= 16'sd11793; imaginary_o <= -16'sd30571; end
      7'd50: begin real_o <= 16'sd11039; imaginary_o <= -16'sd30852; end
      7'd51: begin real_o <= 16'sd10278; imaginary_o <= -16'sd31113; end
      7'd52: begin real_o <= 16'sd9512; imaginary_o <= -16'sd31356; end
      7'd53: begin real_o <= 16'sd8739; imaginary_o <= -16'sd31580; end
      7'd54: begin real_o <= 16'sd7962; imaginary_o <= -16'sd31785; end
      7'd55: begin real_o <= 16'sd7179; imaginary_o <= -16'sd31971; end
      7'd56: begin real_o <= 16'sd6393; imaginary_o <= -16'sd32137; end
      7'd57: begin real_o <= 16'sd5602; imaginary_o <= -16'sd32285; end
      7'd58: begin real_o <= 16'sd4808; imaginary_o <= -16'sd32412; end
      7'd59: begin real_o <= 16'sd4011; imaginary_o <= -16'sd32521; end
      7'd60: begin real_o <= 16'sd3212; imaginary_o <= -16'sd32609; end
      7'd61: begin real_o <= 16'sd2410; imaginary_o <= -16'sd32678; end
      7'd62: begin real_o <= 16'sd1608; imaginary_o <= -16'sd32728; end
      7'd63: begin real_o <= 16'sd804; imaginary_o <= -16'sd32757; end
      7'd64: begin real_o <= 16'sd0; imaginary_o <= -16'sd32767; end
      7'd65: begin real_o <= -16'sd804; imaginary_o <= -16'sd32757; end
      7'd66: begin real_o <= -16'sd1608; imaginary_o <= -16'sd32728; end
      7'd67: begin real_o <= -16'sd2410; imaginary_o <= -16'sd32678; end
      7'd68: begin real_o <= -16'sd3212; imaginary_o <= -16'sd32609; end
      7'd69: begin real_o <= -16'sd4011; imaginary_o <= -16'sd32521; end
      7'd70: begin real_o <= -16'sd4808; imaginary_o <= -16'sd32412; end
      7'd71: begin real_o <= -16'sd5602; imaginary_o <= -16'sd32285; end
      7'd72: begin real_o <= -16'sd6393; imaginary_o <= -16'sd32137; end
      7'd73: begin real_o <= -16'sd7179; imaginary_o <= -16'sd31971; end
      7'd74: begin real_o <= -16'sd7962; imaginary_o <= -16'sd31785; end
      7'd75: begin real_o <= -16'sd8739; imaginary_o <= -16'sd31580; end
      7'd76: begin real_o <= -16'sd9512; imaginary_o <= -16'sd31356; end
      7'd77: begin real_o <= -16'sd10278; imaginary_o <= -16'sd31113; end
      7'd78: begin real_o <= -16'sd11039; imaginary_o <= -16'sd30852; end
      7'd79: begin real_o <= -16'sd11793; imaginary_o <= -16'sd30571; end
      7'd80: begin real_o <= -16'sd12539; imaginary_o <= -16'sd30273; end
      7'd81: begin real_o <= -16'sd13279; imaginary_o <= -16'sd29956; end
      7'd82: begin real_o <= -16'sd14010; imaginary_o <= -16'sd29621; end
      7'd83: begin real_o <= -16'sd14732; imaginary_o <= -16'sd29268; end
      7'd84: begin real_o <= -16'sd15446; imaginary_o <= -16'sd28898; end
      7'd85: begin real_o <= -16'sd16151; imaginary_o <= -16'sd28510; end
      7'd86: begin real_o <= -16'sd16846; imaginary_o <= -16'sd28105; end
      7'd87: begin real_o <= -16'sd17530; imaginary_o <= -16'sd27683; end
      7'd88: begin real_o <= -16'sd18204; imaginary_o <= -16'sd27245; end
      7'd89: begin real_o <= -16'sd18868; imaginary_o <= -16'sd26790; end
      7'd90: begin real_o <= -16'sd19519; imaginary_o <= -16'sd26319; end
      7'd91: begin real_o <= -16'sd20159; imaginary_o <= -16'sd25832; end
      7'd92: begin real_o <= -16'sd20787; imaginary_o <= -16'sd25329; end
      7'd93: begin real_o <= -16'sd21403; imaginary_o <= -16'sd24811; end
      7'd94: begin real_o <= -16'sd22005; imaginary_o <= -16'sd24279; end
      7'd95: begin real_o <= -16'sd22594; imaginary_o <= -16'sd23731; end
      7'd96: begin real_o <= -16'sd23170; imaginary_o <= -16'sd23170; end
      7'd97: begin real_o <= -16'sd23731; imaginary_o <= -16'sd22594; end
      7'd98: begin real_o <= -16'sd24279; imaginary_o <= -16'sd22005; end
      7'd99: begin real_o <= -16'sd24811; imaginary_o <= -16'sd21403; end
      7'd100: begin real_o <= -16'sd25329; imaginary_o <= -16'sd20787; end
      7'd101: begin real_o <= -16'sd25832; imaginary_o <= -16'sd20159; end
      7'd102: begin real_o <= -16'sd26319; imaginary_o <= -16'sd19519; end
      7'd103: begin real_o <= -16'sd26790; imaginary_o <= -16'sd18868; end
      7'd104: begin real_o <= -16'sd27245; imaginary_o <= -16'sd18204; end
      7'd105: begin real_o <= -16'sd27683; imaginary_o <= -16'sd17530; end
      7'd106: begin real_o <= -16'sd28105; imaginary_o <= -16'sd16846; end
      7'd107: begin real_o <= -16'sd28510; imaginary_o <= -16'sd16151; end
      7'd108: begin real_o <= -16'sd28898; imaginary_o <= -16'sd15446; end
      7'd109: begin real_o <= -16'sd29268; imaginary_o <= -16'sd14732; end
      7'd110: begin real_o <= -16'sd29621; imaginary_o <= -16'sd14010; end
      7'd111: begin real_o <= -16'sd29956; imaginary_o <= -16'sd13279; end
      7'd112: begin real_o <= -16'sd30273; imaginary_o <= -16'sd12539; end
      7'd113: begin real_o <= -16'sd30571; imaginary_o <= -16'sd11793; end
      7'd114: begin real_o <= -16'sd30852; imaginary_o <= -16'sd11039; end
      7'd115: begin real_o <= -16'sd31113; imaginary_o <= -16'sd10278; end
      7'd116: begin real_o <= -16'sd31356; imaginary_o <= -16'sd9512; end
      7'd117: begin real_o <= -16'sd31580; imaginary_o <= -16'sd8739; end
      7'd118: begin real_o <= -16'sd31785; imaginary_o <= -16'sd7962; end
      7'd119: begin real_o <= -16'sd31971; imaginary_o <= -16'sd7179; end
      7'd120: begin real_o <= -16'sd32137; imaginary_o <= -16'sd6393; end
      7'd121: begin real_o <= -16'sd32285; imaginary_o <= -16'sd5602; end
      7'd122: begin real_o <= -16'sd32412; imaginary_o <= -16'sd4808; end
      7'd123: begin real_o <= -16'sd32521; imaginary_o <= -16'sd4011; end
      7'd124: begin real_o <= -16'sd32609; imaginary_o <= -16'sd3212; end
      7'd125: begin real_o <= -16'sd32678; imaginary_o <= -16'sd2410; end
      7'd126: begin real_o <= -16'sd32728; imaginary_o <= -16'sd1608; end
      7'd127: begin real_o <= -16'sd32757; imaginary_o <= -16'sd804; end
      default: begin real_o <= 16'sd0; imaginary_o <= 16'sd0; end
    endcase
  end

endmodule
