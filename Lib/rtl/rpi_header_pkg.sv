// rpi_header_pkg.sv
//
// This package names the pins of the Raspberry Pi 40-pin header by BCM GPIO number. The names are each GPIO's
// alternate function in its usual role: GPIO0 and GPIO1 are the HAT identification
// EEPROM's I2C bus, GPIO2 and GPIO3 are I2C bus 1, GPIO7 to GPIO11 are SPI bus 0,
// GPIO14 and GPIO15 are UART0, and GPIO16 to GPIO21 are SPI bus 1 (the auxiliary SPI).
// GPIO4 is the general purpose clock, GPIO12/13/18/19 carry PWM and GPIO18 to GPIO21
// carry PCM audio; they are plain pins here.

package rpi_header_pkg;
  // verilator lint_off UNUSEDPARAM

  localparam int unsigned NumGpio = 28;

  localparam int unsigned Id0Sda   = 0;
  localparam int unsigned Id0Scl   = 1;
  localparam int unsigned I2c1Sda  = 2;
  localparam int unsigned I2c1Scl  = 3;
  localparam int unsigned Gpclk0   = 4;
  localparam int unsigned Spi0Ce1  = 7;
  localparam int unsigned Spi0Ce0  = 8;
  localparam int unsigned Spi0Miso = 9;
  localparam int unsigned Spi0Mosi = 10;
  localparam int unsigned Spi0Sclk = 11;
  localparam int unsigned Uart0Txd = 14;
  localparam int unsigned Uart0Rxd = 15;
  localparam int unsigned Spi1Ce2  = 16;
  localparam int unsigned Spi1Ce1  = 17;
  localparam int unsigned Spi1Ce0  = 18;
  localparam int unsigned Spi1Miso = 19;
  localparam int unsigned Spi1Mosi = 20;
  localparam int unsigned Spi1Sclk = 21;

endpackage
