module tryte_ram #(
  parameter int DEPTH = 6561,
  parameter int AW = 15,
  parameter INIT_FILE = ""
) (
  input  logic          clk,
  input  logic          we,
  input  logic [AW-1:0] addr,
  input  logic [17:0]   wdata,
  output logic [17:0]   rdata
);

  localparam int IW = $clog2(DEPTH);

  logic [17:0] mem [0:DEPTH-1];

  generate
    if (INIT_FILE != "") begin : init
      initial $readmemh(INIT_FILE, mem);
    end
  endgenerate

  always_ff @(posedge clk) begin
    if (we && addr < AW'(DEPTH)) mem[addr[IW-1:0]] <= wdata;
    rdata <= addr < AW'(DEPTH) ? mem[addr[IW-1:0]] : 18'h15555;
  end

endmodule
