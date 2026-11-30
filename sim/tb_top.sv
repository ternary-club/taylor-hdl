module tb_top #(
  parameter int DEPTH = 29000,
  parameter int AW = 15
) (
  input  logic          clk,
  input  logic          rst,
  input  logic          load_we,
  input  logic [AW-1:0] load_addr,
  input  logic [17:0]   load_data,
  input  logic [55:0]   entry,
  input  logic [31:0]   mem_size,
  input  logic [31:0]   stack_limit,
  input  logic [63:0]   budget,
  output logic          hc_req,
  output logic [53:0]   hc_service,
  output logic [53:0]   hc_a,
  output logic [53:0]   hc_b,
  output logic [53:0]   hc_c,
  input  logic          hc_ack,
  input  logic [53:0]   hc_result,
  input  logic [53:0]   hc_error,
  output logic [1:0]    mode,
  output logic [2:0]    fault,
  output logic [53:0]   exit_status,
  output logic [55:0]   ip,
  output logic [31:0]   sp,
  output logic [485:0]  regs,
  output logic [1:0]    s_trit,
  output logic [1:0]    c_trit,
  output logic [1:0]    v_trit,
  output logic [63:0]   steps
);

  logic [AW-1:0] core_addr;
  logic          core_we;
  logic [17:0]   core_wdata, rdata;

  tryte_ram #(.DEPTH(DEPTH), .AW(AW)) ram (
    .clk(clk),
    .we(load_we | core_we),
    .addr(load_we ? load_addr : core_addr),
    .wdata(load_we ? load_data : core_wdata),
    .rdata(rdata)
  );

  taylor_core #(.AW(AW)) core (
    .clk(clk), .rst(rst), .entry(entry), .mem_size(mem_size), .stack_limit(stack_limit), .budget(budget),
    .mem_addr(core_addr), .mem_we(core_we), .mem_wdata(core_wdata), .mem_rdata(rdata),
    .hc_req(hc_req), .hc_service(hc_service), .hc_a(hc_a), .hc_b(hc_b), .hc_c(hc_c),
    .hc_ack(hc_ack), .hc_result(hc_result), .hc_error(hc_error),
    .mode(mode), .fault(fault), .exit_status(exit_status), .ip(ip), .sp(sp), .regs(regs),
    .s_trit(s_trit), .c_trit(c_trit), .v_trit(v_trit), .steps(steps)
  );

endmodule
