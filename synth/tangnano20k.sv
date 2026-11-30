module tangnano20k #(
  parameter              INIT_FILE = "",
  parameter logic [55:0] ENTRY = {28{2'b01}},
  parameter int          STACK_LIMIT = 0,
  parameter int          DEPTH = 6561
) (
  input  logic       clk,
  input  logic       uart_rx,
  output logic       uart_tx,
  output logic [5:0] led
);

  localparam int CORE_HZ = 3375000;

  logic core_clk, locked;

  rPLL #(
    .FCLKIN("27"),
    .IDIV_SEL(0),
    .FBDIV_SEL(0),
    .ODIV_SEL(32),
    .CLKOUTD_SRC("CLKOUT"),
    .DYN_SDIV_SEL(8)
  ) pll (
    .CLKIN(clk), .CLKFB(1'b0), .RESET(1'b0), .RESET_P(1'b0), .FBDSEL(6'b0), .IDSEL(6'b0), .ODSEL(6'b0),
    .PSDA(4'b0), .DUTYDA(4'b0), .FDLY(4'b0),
    .CLKOUT(), .CLKOUTP(), .CLKOUTD(core_clk), .CLKOUTD3(), .LOCK(locked)
  );

  taylor_soc #(
    .CLK_HZ(CORE_HZ), .DEPTH(DEPTH), .INIT_FILE(INIT_FILE), .ENTRY(ENTRY), .STACK_LIMIT(STACK_LIMIT)
  ) soc (
    .clk(core_clk), .hold(!locked), .uart_rx(uart_rx), .uart_tx(uart_tx), .led(led)
  );

endmodule
