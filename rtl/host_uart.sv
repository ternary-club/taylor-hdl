module host_uart (
  input  logic        clk,
  input  logic        rst,
  input  logic        hc_req,
  input  logic [53:0] hc_service,
  input  logic [53:0] hc_a,
  input  logic [53:0] hc_b,
  input  logic [63:0] steps,
  output logic        hc_ack,
  output logic [53:0] hc_result,
  output logic [53:0] hc_error,
  output logic        tx_start,
  output logic [7:0]  tx_data,
  input  logic        tx_ready,
  input  logic        rx_valid,
  input  logic [7:0]  rx_data
);

  `include "taylor_trit.svh"

  localparam int DIGITS = 13;
  localparam int VALUE_BITS = 43;

  function automatic logic [53:0] word_of(input int value);
    int v, r;
    v = value;
    for (int i = 0; i < 27; i++) begin
      r = ((v % 3) + 3) % 3;
      if (r == 2) r = -1;
      word_of[2*i +: 2] = 2'(r + 1);
      v = (v - r) / 3;
    end
  endfunction

  function automatic logic [7:0] hept_char(input logic [4:0] index);
    case (index)
      5'd0: hept_char = "0";
      5'd1: hept_char = "1";
      5'd2: hept_char = "2";
      5'd3: hept_char = "3";
      5'd4: hept_char = "4";
      5'd5: hept_char = "5";
      5'd6: hept_char = "6";
      5'd7: hept_char = "7";
      5'd8: hept_char = "8";
      5'd9: hept_char = "9";
      5'd10: hept_char = "A";
      5'd11: hept_char = "B";
      5'd12: hept_char = "C";
      5'd13: hept_char = "D";
      5'd14: hept_char = "E";
      5'd15: hept_char = "F";
      5'd16: hept_char = "G";
      5'd17: hept_char = "H";
      5'd18: hept_char = "K";
      5'd19: hept_char = "M";
      5'd20: hept_char = "N";
      5'd21: hept_char = "P";
      5'd22: hept_char = "R";
      5'd23: hept_char = "T";
      5'd24: hept_char = "V";
      5'd25: hept_char = "X";
      default: hept_char = "Z";
    endcase
  endfunction

  function automatic logic [53:0] double_plus(input logic [53:0] v, input logic bit_in);
    logic [1:0] c;
    logic [3:0] r;
    c = bit_in ? TP : TZ;
    for (int i = 0; i < 27; i++) begin
      r = tadd(v[2*i +: 2], v[2*i +: 2], c);
      double_plus[2*i +: 2] = r[1:0];
      c = r[3:2];
    end
  endfunction

  typedef enum logic [3:0] {
    H_IDLE, H_BINARY, H_DISPATCH, H_BALANCED, H_HEPT, H_DABBLE, H_DECIMAL, H_UTF8, H_READ, H_TERNARY,
    H_SEND, H_ACK
  } state_t;

  state_t state, after_send;
  logic [3:0] service;
  logic       service_small;
  logic signed [VALUE_BITS-1:0] value;
  logic [VALUE_BITS-1:0] magnitude;
  logic [4*DIGITS-1:0]   bcd;
  logic [5:0]  index;
  logic        started;
  logic [20:0] code_point;
  logic [1:0]  extra;
  logic [7:0]  utf8_bytes [0:3];
  logic [2:0]  utf8_count, utf8_next;
  logic [63:0] to_convert;
  logic [53:0] result_word, error_word;
  logic        rx_full;
  logic [7:0]  rx_byte;

  assign hc_ack = state == H_ACK;
  assign hc_result = result_word;
  assign hc_error = error_word;
  assign tx_start = state == H_SEND && tx_ready;

  always_comb begin
    service = 4'd15;
    service_small = 1'b0;
    for (int k = 0; k < 10; k++)
      if (hc_service == word_of(k)) begin
        service = 4'(k);
        service_small = 1'b1;
      end
  end

  logic [1:0] trit_at;
  assign trit_at = hc_a[2*index[4:0] +: 2];

  logic [7:0] trit_char;
  assign trit_char = trit_at == TM ? "-" : trit_at == TP ? "+" : "0";

  logic [4:0] trybble_index;
  assign trybble_index = 5'(hc_a[6*index[3:0] +: 2]) + 5'd3 * 5'(hc_a[6*index[3:0] + 2 +: 2])
    + 5'd9 * 5'(hc_a[6*index[3:0] + 4 +: 2]);

  logic [3:0] digit_at;
  assign digit_at = bcd[4*index[3:0] +: 4];

  function automatic logic [4*DIGITS-1:0] add_three(input logic [4*DIGITS-1:0] b);
    for (int i = 0; i < DIGITS; i++) add_three[4*i +: 4] = b[4*i +: 4] >= 4'd5 ? b[4*i +: 4] + 4'd3 : b[4*i +: 4];
  endfunction

  task automatic send(input logic [7:0] byte_out, input state_t next);
    tx_data <= byte_out;
    after_send <= next;
    state <= H_SEND;
  endtask

  task automatic finish(input int error);
    result_word <= word_of(0);
    error_word <= word_of(error);
    state <= H_ACK;
  endtask

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= H_IDLE;
      after_send <= H_IDLE;
      tx_data <= 8'd0;
      value <= '0;
      magnitude <= '0;
      bcd <= '0;
      index <= 6'd0;
      started <= 1'b0;
      code_point <= 21'd0;
      extra <= 2'd0;
      utf8_count <= 3'd0;
      utf8_next <= 3'd0;
      to_convert <= 64'd0;
      result_word <= word_of(0);
      error_word <= word_of(0);
      for (int i = 0; i < 4; i++) utf8_bytes[i] <= 8'd0;
      rx_full <= 1'b0;
      rx_byte <= 8'd0;
    end else begin
      if (rx_valid) begin
        rx_full <= 1'b1;
        rx_byte <= rx_data;
      end
      case (state)
        H_IDLE:
          if (hc_req) begin
            result_word <= word_of(0);
            error_word <= word_of(0);
            value <= '0;
            index <= 6'd26;
            state <= H_BINARY;
          end

        H_BINARY: begin
          value <= value * 3 + VALUE_BITS'($signed({1'b0, hc_a[2*index[4:0] +: 2]})) - 1;
          if (index == 6'd0) state <= H_DISPATCH;
          else index <= index - 6'd1;
        end

        H_DISPATCH:
          if (!service_small) finish(-3);
          else
            case (service)
              4'd0: finish(0);
              4'd1:
                if (hc_b == word_of(1)) begin
                  index <= 6'd26;
                  started <= 1'b0;
                  state <= H_BALANCED;
                end else if (hc_b == word_of(2)) begin
                  index <= 6'd8;
                  state <= H_HEPT;
                end else if (hc_b == word_of(0)) begin
                  magnitude <= value < 0 ? VALUE_BITS'(-value) : VALUE_BITS'(value);
                  bcd <= '0;
                  index <= 6'(VALUE_BITS);
                  if (value < 0) send("-", H_DABBLE);
                  else state <= H_DABBLE;
                end else finish(-4);
              4'd2:
                if (value < 0 || value > 43'h10ffff || (value >= 43'hd800 && value <= 43'hdfff)) finish(-4);
                else begin
                  utf8_next <= 3'd0;
                  if (value < 43'h80) begin
                    utf8_count <= 3'd1;
                    utf8_bytes[0] <= value[7:0];
                  end else if (value < 43'h800) begin
                    utf8_count <= 3'd2;
                    utf8_bytes[0] <= {3'b110, value[10:6]};
                    utf8_bytes[1] <= {2'b10, value[5:0]};
                  end else if (value < 43'h10000) begin
                    utf8_count <= 3'd3;
                    utf8_bytes[0] <= {4'b1110, value[15:12]};
                    utf8_bytes[1] <= {2'b10, value[11:6]};
                    utf8_bytes[2] <= {2'b10, value[5:0]};
                  end else begin
                    utf8_count <= 3'd4;
                    utf8_bytes[0] <= {5'b11110, value[20:18]};
                    utf8_bytes[1] <= {2'b10, value[17:12]};
                    utf8_bytes[2] <= {2'b10, value[11:6]};
                    utf8_bytes[3] <= {2'b10, value[5:0]};
                  end
                  state <= H_UTF8;
                end
              4'd3: begin
                extra <= 2'd0;
                started <= 1'b0;
                state <= H_READ;
              end
              4'd9: begin
                to_convert <= steps;
                index <= 6'd42;
                state <= H_TERNARY;
              end
              default: finish(-2);
            endcase

        H_BALANCED:
          if (index == 6'd0) send(trit_char, H_ACK);
          else begin
            index <= index - 6'd1;
            if (started || trit_at != TZ) begin
              started <= 1'b1;
              send(trit_char, H_BALANCED);
            end
          end

        H_HEPT: begin
          index <= index - 6'd1;
          send(hept_char(trybble_index), index == 6'd0 ? H_ACK : H_HEPT);
        end

        H_DABBLE:
          if (index == 6'd0) begin
            index <= 6'(DIGITS - 1);
            started <= 1'b0;
            state <= H_DECIMAL;
          end else begin
            {bcd, magnitude} <= {add_three(bcd), magnitude} << 1;
            index <= index - 6'd1;
          end

        H_DECIMAL:
          if (index == 6'd0) send("0" + {4'd0, digit_at}, H_ACK);
          else begin
            index <= index - 6'd1;
            if (started || digit_at != 4'd0) begin
              started <= 1'b1;
              send("0" + {4'd0, digit_at}, H_DECIMAL);
            end
          end

        H_UTF8:
          if (utf8_next == utf8_count) finish(0);
          else begin
            utf8_next <= utf8_next + 3'd1;
            send(utf8_bytes[utf8_next[1:0]], H_UTF8);
          end

        H_READ:
          if (rx_full && !rx_valid) begin
            rx_full <= 1'b0;
            if (!started) begin
              started <= 1'b1;
              if (rx_byte >= 8'hf0) begin extra <= 2'd3; code_point <= {18'd0, rx_byte[2:0]}; end
              else if (rx_byte >= 8'he0) begin extra <= 2'd2; code_point <= {17'd0, rx_byte[3:0]}; end
              else if (rx_byte >= 8'hc0) begin extra <= 2'd1; code_point <= {16'd0, rx_byte[4:0]}; end
              else begin
                code_point <= {13'd0, rx_byte};
                to_convert <= {56'd0, rx_byte};
                index <= 6'd42;
                state <= H_TERNARY;
              end
            end else begin
              code_point <= {code_point[14:0], rx_byte[5:0]};
              extra <= extra - 2'd1;
              if (extra == 2'd1) begin
                to_convert <= {43'd0, code_point[14:0], rx_byte[5:0]};
                index <= 6'd42;
                state <= H_TERNARY;
              end
            end
          end

        H_TERNARY: begin
          result_word <= double_plus(result_word, to_convert[index]);
          if (index == 6'd0) state <= H_ACK;
          else index <= index - 6'd1;
        end

        H_SEND:
          if (tx_ready) state <= after_send;

        H_ACK: state <= H_IDLE;

        default: state <= H_IDLE;
      endcase
    end
  end

endmodule
