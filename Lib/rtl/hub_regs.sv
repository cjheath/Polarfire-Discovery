// hub_regs.sv
//
// This module is the register block of the hub: an APB slave for one 256-byte slot of FIC3. It holds an identity, four scratch
// registers, a free-running counter with a one-shot compare, the DIP switches and the push buttons, and one interrupt that
// collects their events. Every access completes without wait states. An access to an unknown or unaligned offset, and a
// write to a read-only register, returns pslverr and changes nothing. Offsets are in bytes:
//
//   0x00 ID          read only: 0x48554231 ("HUB1")
//   0x04 VERSION     read only: the major version in bits 31:16 and the minor version in bits 15:0
//   0x08 CLOCK_HZ    read only: the frequency of clk_i, which COUNTER counts
//   0x0c SCRATCH0    read and write: four words that hold what you write (SCRATCH1 at 0x10, SCRATCH2 at 0x14, SCRATCH3 at 0x18)
//   0x1c COUNTER     read only: counts clk_i from reset, and wraps at 2^CounterBits (CounterBits is 32 unless a test shortens it)
//   0x20 COMPARE     read and write: a write arms a one-shot match. When COUNTER equals COMPARE, TIMER is set in IRQ_STATUS
//                    and the match disarms
//   0x24 DIP         read only: bits 7:0, where 1 means that the switch is on
//   0x28 BUTTONS     read only: bits 1:0, where 1 means that the button is pressed
//   0x2c IRQ_STATUS  read; write 1 to a bit to clear it. Bit 0 TIMER, bit 1 DIP_CHANGED, bit 2 BUTTON0_PRESSED,
//                    bit 3 BUTTON1_PRESSED. An event that arrives as its bit is cleared stays set
//   0x30 IRQ_ENABLE  read and write: bits 3:0 select the IRQ_STATUS bits that drive irq_o
//
// irq_o is high while an enabled IRQ_STATUS bit is set, so software clears the bit and then re-enables the interrupt.

module hub_regs #(
  parameter int unsigned ClockHz     = 125_000_000,
  parameter int unsigned CounterBits = 32
) (
  input  logic clk_i,
  input  logic rst_ni,
  apb_if.completer apb,
  dip_switch_if.sink dip,
  push_button_if.sink buttons,
  output logic irq_o
);

  localparam logic [7:0] IdOffset        = 8'h00;
  localparam logic [7:0] VersionOffset   = 8'h04;
  localparam logic [7:0] ClockHzOffset   = 8'h08;
  localparam logic [7:0] Scratch0Offset  = 8'h0c;
  localparam logic [7:0] Scratch1Offset  = 8'h10;
  localparam logic [7:0] Scratch2Offset  = 8'h14;
  localparam logic [7:0] Scratch3Offset  = 8'h18;
  localparam logic [7:0] CounterOffset   = 8'h1c;
  localparam logic [7:0] CompareOffset   = 8'h20;
  localparam logic [7:0] DipOffset       = 8'h24;
  localparam logic [7:0] ButtonsOffset   = 8'h28;
  localparam logic [7:0] StatusOffset    = 8'h2c;
  localparam logic [7:0] EnableOffset    = 8'h30;

  localparam logic [31:0] IdValue      = 32'h4855_4231;
  localparam logic [31:0] VersionValue = 32'h0001_0000;

  logic [31:0] scratch_q [4];
  logic [CounterBits-1:0] counter_q;
  logic [CounterBits-1:0] compare_q;
  logic        armed_q;
  logic [7:0]  dip_previous_q;
  logic [3:0]  status_q;
  logic [3:0]  enable_q;

  logic [3:0]  status_d;
  logic        armed_d;
  logic [3:0]  events;
  logic        timer_match;

  // The slot decoder in front of this block selects the slot, so only the low address byte matters here.
  logic [7:0] offset;
  assign offset = apb.paddr[7:0];

  // verilator lint_off UNUSEDSIGNAL
  logic unused_address_bits;
  assign unused_address_bits = ^apb.paddr[15:8];
  // verilator lint_on UNUSEDSIGNAL

  logic access;
  logic known;
  logic writable;
  logic write_ok;

  always_comb begin
    known    = 1'b1;
    writable = 1'b0;
    unique case (offset)
      IdOffset, VersionOffset, ClockHzOffset, CounterOffset, DipOffset, ButtonsOffset: writable = 1'b0;
      Scratch0Offset, Scratch1Offset, Scratch2Offset, Scratch3Offset,
      CompareOffset, StatusOffset, EnableOffset: writable = 1'b1;
      default: known = 1'b0;
    endcase
  end

  assign access   = apb.psel && apb.penable;
  assign write_ok = access && apb.pwrite && known && writable;

  assign apb.pready  = 1'b1;
  assign apb.pslverr = access && (!known || (apb.pwrite && !writable));

  always_comb begin
    apb.prdata = '0;
    unique case (offset)
      IdOffset:       apb.prdata = IdValue;
      VersionOffset:  apb.prdata = VersionValue;
      ClockHzOffset:  apb.prdata = 32'(ClockHz);
      Scratch0Offset: apb.prdata = scratch_q[0];
      Scratch1Offset: apb.prdata = scratch_q[1];
      Scratch2Offset: apb.prdata = scratch_q[2];
      Scratch3Offset: apb.prdata = scratch_q[3];
      CounterOffset:  apb.prdata = 32'(counter_q);
      CompareOffset:  apb.prdata = 32'(compare_q);
      DipOffset:      apb.prdata = 32'(dip.on);
      ButtonsOffset:  apb.prdata = 32'(buttons.pressed);
      StatusOffset:   apb.prdata = 32'(status_q);
      EnableOffset:   apb.prdata = 32'(enable_q);
      default:        apb.prdata = '0;
    endcase
  end

  assign timer_match = armed_q && (counter_q == compare_q);
  assign events      = {buttons.press, dip.on != dip_previous_q, timer_match};

  // The clear comes first and the events after it, so that an event that arrives with a clear is not lost.
  always_comb begin
    status_d = status_q;
    if (write_ok && offset == StatusOffset) status_d = status_d & ~apb.pwdata[3:0];
    status_d = status_d | events;

    armed_d = armed_q;
    if (timer_match) armed_d = 1'b0;
    if (write_ok && offset == CompareOffset) armed_d = 1'b1;
  end

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      for (int i = 0; i < 4; i++) scratch_q[i] <= '0;
      counter_q      <= '0;
      compare_q      <= '0;
      armed_q        <= 1'b0;
      dip_previous_q <= dip.on;
      status_q       <= '0;
      enable_q       <= '0;
    end else begin
      counter_q      <= counter_q + CounterBits'(1);
      dip_previous_q <= dip.on;
      status_q       <= status_d;
      armed_q        <= armed_d;
      if (write_ok) begin
        unique case (offset)
          Scratch0Offset: scratch_q[0] <= apb.pwdata;
          Scratch1Offset: scratch_q[1] <= apb.pwdata;
          Scratch2Offset: scratch_q[2] <= apb.pwdata;
          Scratch3Offset: scratch_q[3] <= apb.pwdata;
          CompareOffset:  compare_q    <= apb.pwdata[CounterBits-1:0];
          EnableOffset:   enable_q     <= apb.pwdata[3:0];
          default: ;
        endcase
      end
    end
  end

  assign irq_o = |(status_q & enable_q);

endmodule
