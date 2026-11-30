module uart_tx #(
  parameter int DIVISOR = 234
) (
  input  logic       clk,
  input  logic       rst,
  input  logic       start,
  input  logic [7:0] data,
  output logic       ready,
  output logic       tx
);

  logic [9:0]  frame;
  logic [3:0]  bits_left;
  logic [15:0] timer;

  assign ready = bits_left == 4'd0;

  logic line = 1'b1;
  assign tx = line;

  always_ff @(posedge clk) begin
    if (rst) begin
      frame <= 10'h3ff;
      bits_left <= 4'd0;
      timer <= 16'd0;
      line <= 1'b1;
    end else if (ready) begin
      line <= 1'b1;
      if (start) begin
        frame <= {1'b1, data, 1'b0};
        bits_left <= 4'd10;
        timer <= 16'd0;
      end
    end else begin
      line <= frame[0];
      if (timer == 16'(DIVISOR - 1)) begin
        timer <= 16'd0;
        frame <= {1'b1, frame[9:1]};
        bits_left <= bits_left - 4'd1;
      end else timer <= timer + 16'd1;
    end
  end

endmodule
