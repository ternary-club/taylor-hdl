  localparam logic [3:0] FMT_NONE = 4'd0;
  localparam logic [3:0] FMT_N = 4'd1;
  localparam logic [3:0] FMT_R = 4'd2;
  localparam logic [3:0] FMT_RR = 4'd3;
  localparam logic [3:0] FMT_RI = 4'd4;
  localparam logic [3:0] FMT_RS = 4'd5;
  localparam logic [3:0] FMT_M = 4'd6;
  localparam logic [3:0] FMT_J = 4'd7;
  localparam logic [3:0] FMT_BT = 4'd8;
  localparam logic [3:0] FMT_B3 = 4'd9;
  localparam logic [3:0] FMT_S = 4'd10;

  localparam logic [7:0] OP_NOP = 8'b01010110;
  localparam logic [7:0] OP_HALT = 8'b01011000;
  localparam logic [7:0] OP_SYS = 8'b01011001;
  localparam logic [7:0] OP_JMP = 8'b01011010;
  localparam logic [7:0] OP_JSR = 8'b01100000;
  localparam logic [7:0] OP_RET = 8'b01100001;
  localparam logic [7:0] OP_JR = 8'b01100010;
  localparam logic [7:0] OP_BRT = 8'b01100100;
  localparam logic [7:0] OP_BR3 = 8'b01100101;
  localparam logic [7:0] OP_LD = 8'b01100110;
  localparam logic [7:0] OP_ST = 8'b01101000;
  localparam logic [7:0] OP_LDI = 8'b01101001;
  localparam logic [7:0] OP_MOV = 8'b01101010;
  localparam logic [7:0] OP_PUSH = 8'b10000000;
  localparam logic [7:0] OP_POP = 8'b10000001;
  localparam logic [7:0] OP_ADD = 8'b10000010;
  localparam logic [7:0] OP_ADC = 8'b10000100;
  localparam logic [7:0] OP_SUB = 8'b10000101;
  localparam logic [7:0] OP_SBC = 8'b10000110;
  localparam logic [7:0] OP_MUL = 8'b10001000;
  localparam logic [7:0] OP_DIV = 8'b10001001;
  localparam logic [7:0] OP_MOD = 8'b10001010;
  localparam logic [7:0] OP_NEG = 8'b10010000;
  localparam logic [7:0] OP_INC = 8'b10010001;
  localparam logic [7:0] OP_DEC = 8'b10010010;
  localparam logic [7:0] OP_ADDI = 8'b10010100;
  localparam logic [7:0] OP_CMP = 8'b10010101;
  localparam logic [7:0] OP_CMPI = 8'b10010110;
  localparam logic [7:0] OP_SHL = 8'b10011000;
  localparam logic [7:0] OP_SHR = 8'b10011001;
  localparam logic [7:0] OP_MIN = 8'b10011010;
  localparam logic [7:0] OP_MAX = 8'b10100000;
  localparam logic [7:0] OP_NMIN = 8'b10100001;
  localparam logic [7:0] OP_NMAX = 8'b10100010;
  localparam logic [7:0] OP_XOR = 8'b10100100;
  localparam logic [7:0] OP_SUM = 8'b10100101;
  localparam logic [7:0] OP_CONS = 8'b10100110;
  localparam logic [7:0] OP_ANY = 8'b10101000;
  localparam logic [7:0] OP_ISF = 8'b10101001;
  localparam logic [7:0] OP_ISU = 8'b10101010;
  localparam logic [7:0] OP_IST = 8'b01010100;
  localparam logic [7:0] OP_CLD = 8'b01010010;
  localparam logic [7:0] OP_CLU = 8'b01010001;

  localparam logic [2:0] FAULT_ILLEGAL = 3'd1;
  localparam logic [2:0] FAULT_BADTRIT = 3'd2;
  localparam logic [2:0] FAULT_MEMORY = 3'd3;
  localparam logic [2:0] FAULT_DIVZERO = 3'd4;
  localparam logic [2:0] FAULT_STACK = 3'd5;
  localparam logic [2:0] FAULT_VERSION = 3'd6;
  localparam logic [2:0] FAULT_BUDGET = 3'd7;

  localparam int SYS_EXIT = 0;
  localparam int SYS_WRITE_INT = 1;
  localparam int SYS_WRITE_CHAR = 2;
  localparam int SYS_READ_CHAR = 3;
  localparam int SYS_READ_INT = 4;
  localparam int SYS_OPEN = 5;
  localparam int SYS_READ = 6;
  localparam int SYS_WRITE = 7;
  localparam int SYS_CLOSE = 8;
  localparam int SYS_TICKS = 9;

  function automatic logic [3:0] op_format(input logic [7:0] op);
    case (op)
      OP_NOP: op_format = FMT_N;
      OP_HALT: op_format = FMT_N;
      OP_SYS: op_format = FMT_S;
      OP_JMP: op_format = FMT_J;
      OP_JSR: op_format = FMT_J;
      OP_RET: op_format = FMT_N;
      OP_JR: op_format = FMT_R;
      OP_BRT: op_format = FMT_BT;
      OP_BR3: op_format = FMT_B3;
      OP_LD: op_format = FMT_M;
      OP_ST: op_format = FMT_M;
      OP_LDI: op_format = FMT_RI;
      OP_MOV: op_format = FMT_RR;
      OP_PUSH: op_format = FMT_R;
      OP_POP: op_format = FMT_R;
      OP_ADD: op_format = FMT_RR;
      OP_ADC: op_format = FMT_RR;
      OP_SUB: op_format = FMT_RR;
      OP_SBC: op_format = FMT_RR;
      OP_MUL: op_format = FMT_RR;
      OP_DIV: op_format = FMT_RR;
      OP_MOD: op_format = FMT_RR;
      OP_NEG: op_format = FMT_R;
      OP_INC: op_format = FMT_R;
      OP_DEC: op_format = FMT_R;
      OP_ADDI: op_format = FMT_RI;
      OP_CMP: op_format = FMT_RR;
      OP_CMPI: op_format = FMT_RI;
      OP_SHL: op_format = FMT_RS;
      OP_SHR: op_format = FMT_RS;
      OP_MIN: op_format = FMT_RR;
      OP_MAX: op_format = FMT_RR;
      OP_NMIN: op_format = FMT_RR;
      OP_NMAX: op_format = FMT_RR;
      OP_XOR: op_format = FMT_RR;
      OP_SUM: op_format = FMT_RR;
      OP_CONS: op_format = FMT_RR;
      OP_ANY: op_format = FMT_RR;
      OP_ISF: op_format = FMT_R;
      OP_ISU: op_format = FMT_R;
      OP_IST: op_format = FMT_R;
      OP_CLD: op_format = FMT_R;
      OP_CLU: op_format = FMT_R;
      default: op_format = FMT_NONE;
    endcase
  endfunction

  function automatic logic is_tritwise2(input logic [7:0] op);
    case (op)
      OP_MIN, OP_MAX, OP_NMIN, OP_NMAX, OP_XOR, OP_SUM, OP_CONS, OP_ANY: is_tritwise2 = 1'b1;
      default: is_tritwise2 = 1'b0;
    endcase
  endfunction

  function automatic logic is_tritwise1(input logic [7:0] op);
    case (op)
      OP_ISF, OP_ISU, OP_IST, OP_CLD, OP_CLU: is_tritwise1 = 1'b1;
      default: is_tritwise1 = 1'b0;
    endcase
  endfunction

  function automatic logic [1:0] trit_op2(input logic [7:0] op, input logic [1:0] x, input logic [1:0] y);
    trit_op2 = 2'b01;
    case (op)
      OP_MIN:
        case ({x, y})
          4'b0000: trit_op2 = 2'b00;
          4'b0001: trit_op2 = 2'b00;
          4'b0010: trit_op2 = 2'b00;
          4'b0100: trit_op2 = 2'b00;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b01;
          4'b1000: trit_op2 = 2'b00;
          4'b1001: trit_op2 = 2'b01;
          4'b1010: trit_op2 = 2'b10;
          default: trit_op2 = 2'b01;
        endcase
      OP_MAX:
        case ({x, y})
          4'b0000: trit_op2 = 2'b00;
          4'b0001: trit_op2 = 2'b01;
          4'b0010: trit_op2 = 2'b10;
          4'b0100: trit_op2 = 2'b01;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b10;
          4'b1000: trit_op2 = 2'b10;
          4'b1001: trit_op2 = 2'b10;
          4'b1010: trit_op2 = 2'b10;
          default: trit_op2 = 2'b01;
        endcase
      OP_NMIN:
        case ({x, y})
          4'b0000: trit_op2 = 2'b10;
          4'b0001: trit_op2 = 2'b10;
          4'b0010: trit_op2 = 2'b10;
          4'b0100: trit_op2 = 2'b10;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b01;
          4'b1000: trit_op2 = 2'b10;
          4'b1001: trit_op2 = 2'b01;
          4'b1010: trit_op2 = 2'b00;
          default: trit_op2 = 2'b01;
        endcase
      OP_NMAX:
        case ({x, y})
          4'b0000: trit_op2 = 2'b10;
          4'b0001: trit_op2 = 2'b01;
          4'b0010: trit_op2 = 2'b00;
          4'b0100: trit_op2 = 2'b01;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b00;
          4'b1000: trit_op2 = 2'b00;
          4'b1001: trit_op2 = 2'b00;
          4'b1010: trit_op2 = 2'b00;
          default: trit_op2 = 2'b01;
        endcase
      OP_XOR:
        case ({x, y})
          4'b0000: trit_op2 = 2'b00;
          4'b0001: trit_op2 = 2'b01;
          4'b0010: trit_op2 = 2'b10;
          4'b0100: trit_op2 = 2'b01;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b01;
          4'b1000: trit_op2 = 2'b10;
          4'b1001: trit_op2 = 2'b01;
          4'b1010: trit_op2 = 2'b00;
          default: trit_op2 = 2'b01;
        endcase
      OP_SUM:
        case ({x, y})
          4'b0000: trit_op2 = 2'b10;
          4'b0001: trit_op2 = 2'b00;
          4'b0010: trit_op2 = 2'b01;
          4'b0100: trit_op2 = 2'b00;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b10;
          4'b1000: trit_op2 = 2'b01;
          4'b1001: trit_op2 = 2'b10;
          4'b1010: trit_op2 = 2'b00;
          default: trit_op2 = 2'b01;
        endcase
      OP_CONS:
        case ({x, y})
          4'b0000: trit_op2 = 2'b00;
          4'b0001: trit_op2 = 2'b01;
          4'b0010: trit_op2 = 2'b01;
          4'b0100: trit_op2 = 2'b01;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b01;
          4'b1000: trit_op2 = 2'b01;
          4'b1001: trit_op2 = 2'b01;
          4'b1010: trit_op2 = 2'b10;
          default: trit_op2 = 2'b01;
        endcase
      OP_ANY:
        case ({x, y})
          4'b0000: trit_op2 = 2'b00;
          4'b0001: trit_op2 = 2'b00;
          4'b0010: trit_op2 = 2'b01;
          4'b0100: trit_op2 = 2'b00;
          4'b0101: trit_op2 = 2'b01;
          4'b0110: trit_op2 = 2'b10;
          4'b1000: trit_op2 = 2'b01;
          4'b1001: trit_op2 = 2'b10;
          4'b1010: trit_op2 = 2'b10;
          default: trit_op2 = 2'b01;
        endcase
      default: trit_op2 = 2'b01;
    endcase
  endfunction

  function automatic logic [1:0] trit_op1(input logic [7:0] op, input logic [1:0] x);
    trit_op1 = 2'b01;
    case (op)
      OP_ISF:
        case (x)
          2'b00: trit_op1 = 2'b10;
          2'b01: trit_op1 = 2'b00;
          2'b10: trit_op1 = 2'b00;
          default: trit_op1 = 2'b01;
        endcase
      OP_ISU:
        case (x)
          2'b00: trit_op1 = 2'b00;
          2'b01: trit_op1 = 2'b10;
          2'b10: trit_op1 = 2'b00;
          default: trit_op1 = 2'b01;
        endcase
      OP_IST:
        case (x)
          2'b00: trit_op1 = 2'b00;
          2'b01: trit_op1 = 2'b00;
          2'b10: trit_op1 = 2'b10;
          default: trit_op1 = 2'b01;
        endcase
      OP_CLD:
        case (x)
          2'b00: trit_op1 = 2'b00;
          2'b01: trit_op1 = 2'b01;
          2'b10: trit_op1 = 2'b01;
          default: trit_op1 = 2'b01;
        endcase
      OP_CLU:
        case (x)
          2'b00: trit_op1 = 2'b01;
          2'b01: trit_op1 = 2'b01;
          2'b10: trit_op1 = 2'b10;
          default: trit_op1 = 2'b01;
        endcase
      default: trit_op1 = 2'b01;
    endcase
  endfunction
