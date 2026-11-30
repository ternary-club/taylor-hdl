module uart_rx #(
  parameter int DIVISOR = 234
) (
  input  logic       clk,
  input  logic       rst,
  input  logic       rx,
  output logic       valid,
  output logic [7:0] data
);

  logic [1:0]  sync;
  logic        busy;
  logic [3:0]  bit_index;
  logic [15:0] timer;
  logic [7:0]  shift;

  always_ff @(posedge clk) begin
    if (rst) begin
      sync <= 2'b11;
      busy <= 1'b0;
      bit_index <= 4'd0;
      timer <= 16'd0;
      shift <= 8'd0;
      valid <= 1'b0;
      data <= 8'd0;
    end else begin
      sync <= {sync[0], rx};
      valid <= 1'b0;
      if (!busy) begin
        if (!sync[1]) begin
          busy <= 1'b1;
          bit_index <= 4'd0;
          timer <= 16'(DIVISOR / 2);
        end
      end else if (timer == 16'(DIVISOR - 1)) begin
        timer <= 16'd0;
        bit_index <= bit_index + 4'd1;
        if (bit_index == 4'd0) begin
          if (sync[1]) busy <= 1'b0;
        end else if (bit_index <= 4'd8) shift <= {sync[1], shift[7:1]};
        else begin
          busy <= 1'b0;
          if (sync[1]) begin
            valid <= 1'b1;
            data <= shift;
          end
        end
      end else timer <= timer + 16'd1;
    end
  end

endmodule
