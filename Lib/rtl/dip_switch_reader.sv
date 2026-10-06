// dip_switch_reader.sv
//
// Reads DIP switch pads into a dip_switch_if. Each pad goes through two
// flip-flops, so on follows a pad change two clocks later. During reset every
// switch reads as off. ActiveLow is 1 when a switch in its ON position pulls its
// pad low.

module dip_switch_reader #(
  parameter int unsigned Count     = 8,
  parameter bit          ActiveLow = 1'b1
) (
  input  logic              clk_i,
  input  logic              rst_ni,
  input  logic [Count-1:0]  pad_i,
  dip_switch_if.source      switches
);

  logic [Count-1:0] pad_first_q;
  logic [Count-1:0] pad_second_q;

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      pad_first_q  <= ActiveLow ? '1 : '0;
      pad_second_q <= ActiveLow ? '1 : '0;
    end else begin
      pad_first_q  <= pad_i;
      pad_second_q <= pad_first_q;
    end
  end

  assign switches.on = ActiveLow ? ~pad_second_q : pad_second_q;

endmodule
