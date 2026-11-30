module taylor_soc #(
  parameter int          CLK_HZ = 27000000,
  parameter int          BAUD = 115200,
  parameter int          DEPTH = 6561,
  parameter int          AW = 15,
  parameter              INIT_FILE = "",
  parameter logic [55:0] ENTRY = {28{2'b01}},
  parameter int          STACK_LIMIT = 0
) (
  input  logic       clk,
  input  logic       hold,
  input  logic       uart_rx,
  output logic       uart_tx,
  output logic [5:0] led
);

  localparam int DIVISOR = CLK_HZ / BAUD;

  logic [3:0] por = 4'd0;
  logic       rst;
  assign rst = por != 4'hf;
  always_ff @(posedge clk)
    if (hold) por <= 4'd0;
    else if (rst) por <= por + 4'd1;

  logic [AW-1:0] mem_addr;
  logic          mem_we;
  logic [17:0]   mem_wdata, mem_rdata;

  tryte_ram #(.DEPTH(DEPTH), .AW(AW), .INIT_FILE(INIT_FILE)) ram (
    .clk(clk), .we(mem_we), .addr(mem_addr), .wdata(mem_wdata), .rdata(mem_rdata)
  );

  logic        hc_req, hc_ack;
  logic [53:0] hc_service, hc_a, hc_b, hc_c, hc_result, hc_error, exit_status;
  logic [1:0]  mode, s_trit, c_trit, v_trit;
  logic [2:0]  fault;
  logic [55:0] ip;
  logic [31:0] sp;
  logic [485:0] regs;
  logic [63:0] steps;

  taylor_core #(.AW(AW)) core (
    .clk(clk), .rst(rst), .entry(ENTRY), .mem_size(32'(DEPTH)), .stack_limit(32'(STACK_LIMIT)),
    .budget({64{1'b1}}),
    .mem_addr(mem_addr), .mem_we(mem_we), .mem_wdata(mem_wdata), .mem_rdata(mem_rdata),
    .hc_req(hc_req), .hc_service(hc_service), .hc_a(hc_a), .hc_b(hc_b), .hc_c(hc_c),
    .hc_ack(hc_ack), .hc_result(hc_result), .hc_error(hc_error),
    .mode(mode), .fault(fault), .exit_status(exit_status), .ip(ip), .sp(sp), .regs(regs),
    .s_trit(s_trit), .c_trit(c_trit), .v_trit(v_trit), .steps(steps)
  );

  logic       tx_start, tx_ready, rx_valid;
  logic [7:0] tx_data, rx_data;

  host_uart host (
    .clk(clk), .rst(rst), .hc_req(hc_req), .hc_service(hc_service), .hc_a(hc_a), .hc_b(hc_b), .steps(steps),
    .hc_ack(hc_ack), .hc_result(hc_result), .hc_error(hc_error),
    .tx_start(tx_start), .tx_data(tx_data), .tx_ready(tx_ready), .rx_valid(rx_valid), .rx_data(rx_data)
  );

  uart_tx #(.DIVISOR(DIVISOR)) transmitter (
    .clk(clk), .rst(rst), .start(tx_start), .data(tx_data), .ready(tx_ready), .tx(uart_tx)
  );

  uart_rx #(.DIVISOR(DIVISOR)) receiver (
    .clk(clk), .rst(rst), .rx(uart_rx), .valid(rx_valid), .data(rx_data)
  );

  assign led = ~{fault, mode == 2'd2, mode == 2'd1, mode == 2'd0};

endmodule
