// model_vsc8221_smi.sv  (test)
//
// This module is a bit-level model of the VSC8221's management interface and the
// EEPROM behind it, as far as phy_eeprom uses them. It follows the IEEE 802.3 clause 22 frame (preamble
// of at least one 1, start 01, operation, 5-bit PHY address, 5-bit register address,
// turn-around, 16 data bits), samples on the rising edge of mdc and drives read data
// after the rising edge. It does not answer other PHY addresses.
//
// Register 31 selects page 0 or 1, and the model counts any other value in errors.
// On page 1, register 21 is the EEPROM control register (bit 13 starts an access, bit 12
// reads, bit 11 is ready, bits 10:0 are the address) and register 22 is the data register
// (15:8 read data, 7:0 write data). Other registers are 16-bit storage. The model counts a fault in errors for any of these:
//   - an access started while not ready, or before WriteRecoveryClocks after a write
//   - register 21 written with bits 15:14 different from its previous value
//   - an EEPROM access address outside the memory
// The ready output is low for BusyClocks clocks after an access starts, and never_ready
// holds it low.

`timescale 1ns / 1ps

// verilator lint_off DECLFILENAME
module model_vsc8221_smi #(
  parameter logic [4:0]  PhyAddress          = 5'd11,
  parameter int unsigned BusyClocks          = 40,
  parameter int unsigned WriteRecoveryClocks = 300
) (
  input  logic clk_i,
  input  logic mdc_i,
  input  logic mdio_i,
  output logic mdio_o,
  output logic mdio_oe,
  input  logic phy_present_i,
  input  logic never_ready_i
);

  logic [15:0] page0 [32];
  logic [15:0] page1 [32];
  logic [7:0]  eeprom [2048];

  logic        page_is_one = 1'b0;
  int unsigned errors = 0;
  int unsigned frames = 0;
  int unsigned eeprom_writes = 0;
  int unsigned eeprom_reads = 0;
  int unsigned ready_polls = 0;
  int unsigned last_write_address = 0;

  // Ready and recovery timers run on clk_i.
  int unsigned busy_left = 0;
  int unsigned recovery_left = 0;
  logic        ready = 1'b1;

  always @(posedge clk_i) begin
    if (busy_left != 0) begin
      busy_left <= busy_left - 1;
      if (busy_left == 1) ready <= 1'b1;
    end
    if (recovery_left != 0) recovery_left <= recovery_left - 1;
  end

  function automatic logic ready_now();
    return ready && !never_ready_i;
  endfunction

  function automatic logic [15:0] read_register(input logic [4:0] reg_addr);
    if (page_is_one && reg_addr == 5'd21) begin
      ready_polls++;
      return {page1[21][15:12], ready_now(), page1[21][10:0]};
    end
    if (reg_addr == 5'd31) return {15'd0, page_is_one};
    return page_is_one ? page1[reg_addr] : page0[reg_addr];
  endfunction

  task automatic write_register(input logic [4:0] reg_addr, input logic [15:0] value);
    if (reg_addr == 5'd31) begin
      if (value > 16'd1) begin
        errors++;
        $error("model: register 31 written with %h", value);
      end
      page_is_one = (value == 16'd1);
    end else if (page_is_one && reg_addr == 5'd21) begin
      if (value[15:14] != page1[21][15:14]) begin
        errors++;
        $error("model: register 21E bits 15:14 changed from %b to %b",
               page1[21][15:14], value[15:14]);
      end
      page1[21][15:14] = value[15:14];
      page1[21][12]    = value[12];
      page1[21][10:0]  = value[10:0];
      if (value[13]) start_eeprom_access();
    end else if (page_is_one && reg_addr == 5'd22) begin
      page1[22][7:0] = value[7:0];
    end else begin
      if (page_is_one) page1[reg_addr] = value; else page0[reg_addr] = value;
    end
  endtask

  task automatic start_eeprom_access();
    int unsigned address;
    address = int'(page1[21][10:0]);
    if (!ready_now()) begin
      errors++;
      $error("model: EEPROM access started while not ready");
    end
    if (recovery_left != 0) begin
      errors++;
      $error("model: EEPROM access started %0d clocks before the write recovery ended", recovery_left);
    end
    if (page1[21][12]) begin
      page1[22][15:8] = eeprom[address];
      eeprom_reads++;
    end else begin
      eeprom[address] = page1[22][7:0];
      eeprom_writes++;
      last_write_address = address;
      recovery_left = BusyClocks + WriteRecoveryClocks;
    end
    ready     = 1'b0;
    busy_left = BusyClocks;
  endtask

  // The bit-level frame decoder. bit_index counts rising edges since the start of frame.
  logic        in_frame = 1'b0;
  logic        saw_one = 1'b0;
  int unsigned bit_index = 0;
  logic [1:0]  start_bits;
  logic        is_read;
  logic [4:0]  frame_phy;
  logic [4:0]  frame_reg;
  logic [15:0] read_data;
  logic [15:0] write_data;
  logic        addressed;

  initial begin
    mdio_o  = 1'b0;
    mdio_oe = 1'b0;
    for (int i = 0; i < 32; i++) begin
      page0[i] = 16'(16'h1000 + i);
      page1[i] = 16'(16'h2000 + i);
    end
    page1[21] = 16'h4000;  // bits 15:14 = 01, an arbitrary mode
    page1[22] = 16'h0000;
    for (int i = 0; i < 2048; i++) eeprom[i] = 8'(i * 7 + 3);
  end

  always @(posedge mdc_i) begin
    if (!in_frame) begin
      if (mdio_i) begin
        saw_one = 1'b1;
      end else if (saw_one) begin
        in_frame   = 1'b1;
        bit_index  = 1;      // this 0 is the first start bit
        start_bits = 2'b00;
        is_read    = 1'b0;
        frame_phy  = '0;
        frame_reg  = '0;
        write_data = '0;
        addressed  = 1'b0;
      end
    end else begin
      // bit_index 1 = second start bit, 2 and 3 = operation, 4..8 = PHY, 9..13 = register,
      // 14 and 15 = turn-around, 16..31 = data.
      if (bit_index == 1) start_bits = {1'b0, mdio_i};
      else if (bit_index == 2) is_read = mdio_i;       // 10 is a read, 01 a write: first bit
      else if (bit_index >= 4 && bit_index <= 8) frame_phy = {frame_phy[3:0], mdio_i};
      else if (bit_index >= 9 && bit_index <= 13) frame_reg = {frame_reg[3:0], mdio_i};
      else if (bit_index >= 16 && bit_index <= 31 && !is_read) write_data = {write_data[14:0], mdio_i};

      if (bit_index == 13) begin
        addressed = phy_present_i && (frame_phy == PhyAddress);
        read_data = addressed ? read_register(frame_reg) : 16'hffff;
      end
      // Read: the PHY drives the second turn-around bit (index 15) and the data after that.
      if (is_read && addressed && bit_index >= 15 && bit_index <= 31) begin
        mdio_oe = 1'b1;
        mdio_o  = (bit_index == 15) ? 1'b0 : read_data[31 - bit_index];
      end
      if (bit_index == 31) begin
        if (start_bits != 2'b01) begin
          errors++;
          $error("model: bad start of frame %b", start_bits);
        end
        if (!is_read && addressed) write_register(frame_reg, write_data);
        frames++;
        in_frame = 1'b0;
        saw_one  = 1'b0;
      end
      bit_index++;
    end
  end

  // The PHY lets go of the data line when mdc falls after the last data bit.
  always @(negedge mdc_i) begin
    if (!in_frame) begin
      mdio_oe = 1'b0;
    end
  end

endmodule
