// push_button_if.sv
//
// This interface carries a row of debounced push buttons. Bit n of pressed is 1 while button n
// is held. Bit n of press is 1 for one clock when pressed[n] rises. Both are
// synchronous to the clock of the module on the source modport.

interface push_button_if #(
  parameter int unsigned Count = 2
);
  // verilator lint_off UNDRIVEN
  // verilator lint_off UNUSEDSIGNAL

  logic [Count-1:0] pressed;
  logic [Count-1:0] press;

  modport source (output pressed, press);
  modport sink   (input  pressed, press);

endinterface
