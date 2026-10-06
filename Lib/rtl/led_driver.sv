// led_driver.sv
//
// Drives LED pads from a led_if. The pads go to the unlit level during reset and
// follow lit one clock later. ActiveHigh is 1 when a high pad lights the LED.

module led_driver #(
  parameter int unsigned Count      = 8,
  parameter bit          ActiveHigh = 1'b1
) (
  input  logic              clk_i,
  input  logic              rst_ni,
  led_if.sink               leds,
  output logic [Count-1:0]  pad_o
);

  localparam logic [Count-1:0] UnlitLevel = ActiveHigh ? '0 : '1;

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      pad_o <= UnlitLevel;
    end else begin
      pad_o <= ActiveHigh ? leds.lit : ~leds.lit;
    end
  end

endmodule
