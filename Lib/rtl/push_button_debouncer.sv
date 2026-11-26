// push_button_debouncer.sv
//
// Reads push button pads into a push_button_if. Each pad goes through two
// flip-flops. A button changes state when its synchronised level has differed
// from the current state for DebounceClocks clocks in a row. A change shorter
// than that is ignored. After a pad change that lasts, pressed follows
// DebounceClocks + 2 clocks later. During reset every button reads as released.
// ActiveLow is 1 when a held button pulls its pad low.

module push_button_debouncer #(
  parameter int unsigned Count          = 2,
  parameter int unsigned DebounceClocks = 500_000,
  parameter bit          ActiveLow      = 1'b1
) (
  input  logic              clk_i,
  input  logic              rst_ni,
  input  logic [Count-1:0]  pad_i,
  push_button_if.source     buttons
);

  if (DebounceClocks < 1) begin : g_bad_debounce
    $error("push_button_debouncer: DebounceClocks must be at least 1");
  end

  localparam int unsigned CounterBits = (DebounceClocks > 1) ? $clog2(DebounceClocks) : 1;

  logic [Count-1:0] pad_first_q;
  logic [Count-1:0] pad_second_q;
  logic [Count-1:0] held_level;
  logic [Count-1:0] pressed_vector;
  logic [Count-1:0] press_vector;

  assign held_level = ActiveLow ? ~pad_second_q : pad_second_q;

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      pad_first_q  <= ActiveLow ? '1 : '0;
      pad_second_q <= ActiveLow ? '1 : '0;
    end else begin
      pad_first_q  <= pad_i;
      pad_second_q <= pad_first_q;
    end
  end

  for (genvar i = 0; i < Count; i++) begin : g_button
    logic [CounterBits-1:0] differing_clocks_q;
    logic                   pressed_q;
    logic                   pressed_previous_q;

    always_ff @(posedge clk_i) begin
      if (!rst_ni) begin
        differing_clocks_q <= '0;
        pressed_q          <= 1'b0;
      end else if (held_level[i] == pressed_q) begin
        differing_clocks_q <= '0;
      end else if (differing_clocks_q == CounterBits'(DebounceClocks - 1)) begin
        differing_clocks_q <= '0;
        pressed_q          <= held_level[i];
      end else begin
        differing_clocks_q <= differing_clocks_q + 1'b1;
      end
    end

    always_ff @(posedge clk_i) begin
      if (!rst_ni) begin
        pressed_previous_q <= 1'b0;
      end else begin
        pressed_previous_q <= pressed_q;
      end
    end

    assign pressed_vector[i] = pressed_q;
    assign press_vector[i]   = pressed_q & ~pressed_previous_q;
  end

  // The interface gets whole vectors: Libero's Synplify rejects a bit-select of an interface variable assigned in a generate loop.
  assign buttons.pressed = pressed_vector;
  assign buttons.press   = press_vector;

endmodule
