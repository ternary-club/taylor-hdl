module taylor_core
#(
  parameter int AW = 15,
  parameter int ADDR_TRITS = 10
) (
  input  logic          clk,
  input  logic          rst,
  input  logic [55:0]   entry,
  input  logic [31:0]   mem_size,
  input  logic [31:0]   stack_limit,
  input  logic [63:0]   budget,

  output logic [AW-1:0] mem_addr,
  output logic          mem_we,
  output logic [17:0]   mem_wdata,
  input  logic [17:0]   mem_rdata,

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

  `include "taylor_trit.svh"
  `include "taylor_isa.svh"

  localparam logic [1:0] MODE_RUN = 2'd0;
  localparam logic [1:0] MODE_EXIT = 2'd1;
  localparam logic [1:0] MODE_FAULT = 2'd2;

  localparam logic [WB-1:0] ZERO = {W{TZ}};
  localparam logic [WB-1:0] THREE = {{(W-2){TZ}}, TP, TZ};
  localparam logic [WB-1:0] SIX = {{(W-3){TZ}}, TP, TM, TZ};
  localparam logic [161:0] ZERO9 = {81{TZ}};
  localparam logic [6:0] LAST_TRIT = 7'd80;
  localparam logic [6:0] LAST_TRYTE = 7'd8;

  typedef enum logic [4:0] {
    S_CHECK, S_READ, S_WRITE, S_DECODE, S_LEGAL, S_NEXT, S_EXEC, S_HOST,
    S_RET, S_LOAD, S_STORE, S_PUSH, S_POP, S_JSR,
    S_MUL, S_TRIT, S_SHIFT, S_DSHIFT, S_DSUB1, S_DSUB2, S_DADD, S_DSUM, S_STOP
  } state_t;

  typedef enum logic [2:0] { AX_ZERO, AX_IP, AX_NEXT, AX_X, AX_Y, AX_H, AX_L } add_x_t;
  typedef enum logic [2:0] { AY_ZERO, AY_THREE, AY_SIX, AY_IMM, AY_BR3, AY_Y, AY_X, AY_B } add_y_t;

  state_t state, rd_ret, wr_ret;

  logic [1:0]   mode_q;
  logic [2:0]   fault_q;
  logic [53:0]  exit_q;
  logic [55:0]  ip_q;
  logic [55:0]  next_q;
  logic [55:0]  tgt_q;
  logic [31:0]  sp_q;
  logic [63:0]  steps_q;
  logic [485:0] rf;
  logic [1:0]   s_q, c_q, v_q;
  logic [53:0]  ir;
  logic [53:0]  imm_q;

  logic [161:0] rbuf;
  logic [161:0] wbuf;
  logic [3:0]   rd_cnt, rd_k, wr_cnt, wr_k;
  logic [AW-1:0] rd_base, wr_base;

  logic [WB-1:0] acc_h;
  logic [WB-1:0] acc_l;
  logic [WB-1:0] acc_b;
  logic [WB-1:0] acc_x;
  logic [6:0]    cnt;
  logic [1:0]    sticky;

  assign mode = mode_q;
  assign fault = fault_q;
  assign exit_status = exit_q;
  assign ip = ip_q;
  assign sp = sp_q;
  assign regs = rf;
  assign s_trit = s_q;
  assign c_trit = c_q;
  assign v_trit = v_q;
  assign steps = steps_q;
  assign hc_service = imm_q;
  assign hc_a = rf[0 +: 54];
  assign hc_b = rf[54 +: 54];
  assign hc_c = rf[108 +: 54];
  assign hc_req = state == S_HOST;

  function automatic logic signed [31:0] low_value(input logic [WB-1:0] v);
    low_value = 0;
    for (int i = ADDR_TRITS - 1; i >= 0; i--)
      low_value = low_value * 3 + $signed({30'd0, v[2*i +: 2]}) - 1;
  endfunction

  function automatic logic high_zero(input logic [WB-1:0] v);
    high_zero = 1'b1;
    for (int i = ADDR_TRITS; i < W; i++) if (v[2*i +: 2] != TZ) high_zero = 1'b0;
  endfunction

  function automatic logic fits(input logic [WB-1:0] v, input logic [3:0] k, input logic [31:0] size);
    logic signed [31:0] a;
    a = low_value(v);
    fits = high_zero(v) && a >= 0 && $unsigned(a) + {28'd0, k} <= size;
  endfunction

  function automatic logic [3:0] field_row(input logic [7:0] f);
    field_row = {2'b00, f[1:0]} + 4'd3 * {2'b00, f[3:2]};
  endfunction

  function automatic logic [3:0] field_view(input logic [7:0] f);
    field_view = {2'b00, f[5:4]} + 4'd3 * {2'b00, f[7:6]};
  endfunction

  function automatic logic field_legal(input logic [7:0] f);
    logic [3:0] r, v;
    r = field_row(f);
    v = field_view(f);
    if (v == 4'd4) field_legal = r == 4'd4;
    else if (v == 4'd8) field_legal = r == 4'd0 || r == 4'd3 || r == 4'd6;
    else field_legal = v >= 4'd5 && v <= 4'd7;
  endfunction

  function automatic logic [161:0] read_view(input logic [485:0] file, input logic [3:0] row, input logic [2:0] view);
    logic [53:0] word;
    case (row)
      4'd1: word = file[54 +: 54];
      4'd2: word = file[108 +: 54];
      4'd3: word = file[162 +: 54];
      4'd4: word = file[216 +: 54];
      4'd5: word = file[270 +: 54];
      4'd6: word = file[324 +: 54];
      4'd7: word = file[378 +: 54];
      4'd8: word = file[432 +: 54];
      default: word = file[0 +: 54];
    endcase
    if (view == 3'd4)
      case (row)
        4'd3: read_view = file[162 +: 162];
        4'd6: read_view = file[324 +: 162];
        default: read_view = file[0 +: 162];
      endcase
    else begin
      read_view = ZERO9;
      if (view >= 3'd1) read_view[17:0] = word[17:0];
      if (view >= 3'd2) read_view[35:18] = word[35:18];
      if (view >= 3'd3) read_view[53:36] = word[53:36];
    end
  endfunction

  function automatic logic [485:0] write_view(input logic [485:0] file, input logic [3:0] row, input logic [2:0] view,
                                               input logic [161:0] value);
    write_view = file;
    for (int r = 0; r < 9; r++) begin
      if (view == 3'd4 && row == 4'(r - r % 3)) write_view[54*r +: 54] = value[54*(r % 3) +: 54];
      if (view != 3'd4 && row == 4'(r)) begin
        if (view >= 3'd1) write_view[54*r +: 18] = value[17:0];
        if (view >= 3'd2) write_view[54*r + 18 +: 18] = value[35:18];
        if (view >= 3'd3) write_view[54*r + 36 +: 18] = value[53:36];
      end
    end
  endfunction

  logic [7:0]  op, fa, fb;
  logic [1:0]  longf;
  logic [27:0] short_imm;
  logic [3:0]  fmt;
  logic [3:0]  a_row, b_row;
  logic [2:0]  a_view, b_view;
  logic        a_legal, b_legal;
  logic        uses_imm, short_zero, imm_ok, a_ok, b_ok, legal, has_long;
  logic [6:0]  n;
  logic [3:0]  k_trytes;

  assign op = ir[7:0];
  assign fa = ir[15:8];
  assign fb = ir[23:16];
  assign longf = ir[25:24];
  assign short_imm = ir[53:26];
  assign fmt = op_format(op);
  assign a_row = field_row(fa);
  assign b_row = field_row(fb);
  assign a_view = 3'(field_view(fa) - 4'd4);
  assign b_view = 3'(field_view(fb) - 4'd4);
  assign a_legal = field_legal(fa);
  assign b_legal = field_legal(fb);
  assign n = view_trits(a_view);
  assign k_trytes = view_trytes(a_view);

  always_comb begin
    uses_imm = fmt == FMT_RI || fmt == FMT_RS || fmt == FMT_M || fmt == FMT_J || fmt == FMT_BT
      || fmt == FMT_B3 || fmt == FMT_S;
    short_zero = short_imm == {14{TZ}};
    if (fmt == FMT_B3) imm_ok = longf == TP && short_zero;
    else if (uses_imm) imm_ok = longf == TZ || (longf == TP && short_zero);
    else imm_ok = longf == TZ && short_zero;
    case (fmt)
      FMT_R, FMT_RR, FMT_RI, FMT_RS, FMT_M: a_ok = a_legal && a_view != 3'd0;
      FMT_BT: a_ok = fa[3:2] != TZ && fa[5:4] == TZ && fa[7:6] == TZ;
      default: a_ok = fa == {4{TZ}};
    endcase
    case (fmt)
      FMT_RR: b_ok = b_legal && b_view != 3'd0;
      FMT_M: b_ok = b_legal;
      default: b_ok = fb == {4{TZ}};
    endcase
    legal = fmt != FMT_NONE && imm_ok && a_ok && b_ok && (op != OP_JR || a_view == 3'd3);
    has_long = uses_imm && longf == TP;
  end

  logic [WB-1:0] x, y, imm_ext, ip_ext, next_ext;
  logic [1:0]    sx, sy;

  assign x = vext(read_view(rf, a_row, a_view));
  assign y = vext(read_view(rf, b_row, b_view));
  assign imm_ext = {{55{TZ}}, imm_q};
  assign ip_ext = {{54{TZ}}, ip_q};
  assign next_ext = {{54{TZ}}, next_q};
  assign sx = vsign(x);
  assign sy = vsign(vmask(y, n));

  logic [1:0]    brt_cond, brt_pol;
  logic          brt_taken;
  logic [WB-1:0] br3_off;
  assign brt_cond = fa[1:0];
  assign brt_pol = fa[3:2];
  assign brt_taken = brt_pol == TP ? s_q == brt_cond : s_q != brt_cond;
  always_comb begin
    br3_off = ZERO;
    case (s_q)
      TM: br3_off[17:0] = imm_q[17:0];
      TZ: br3_off[17:0] = imm_q[35:18];
      default: br3_off[17:0] = imm_q[53:36];
    endcase
  end

  add_x_t        sel_x;
  add_y_t        sel_y;
  logic          mask_y, neg_y;
  logic [WB-1:0] add_x, add_y, y_raw, sum;
  logic [1:0]    add_c, mul_digit;
  logic [WB+1:0] add_out;

  assign mul_digit = acc_b[1:0];

  always_comb begin
    sel_x = AX_ZERO;
    sel_y = AY_ZERO;
    mask_y = 1'b0;
    neg_y = 1'b0;
    add_c = TZ;
    case (state)
      S_NEXT: begin
        sel_x = AX_IP;
        sel_y = has_long ? AY_SIX : AY_THREE;
      end
      S_EXEC:
        case (op)
          OP_JMP, OP_JSR: begin sel_x = AX_NEXT; sel_y = AY_IMM; end
          OP_BRT: begin sel_x = AX_NEXT; sel_y = brt_taken ? AY_IMM : AY_ZERO; end
          OP_BR3: begin sel_x = AX_NEXT; sel_y = AY_BR3; end
          OP_LD, OP_ST: begin sel_x = AX_Y; sel_y = AY_IMM; end
          OP_ADD: begin sel_x = AX_X; sel_y = AY_Y; mask_y = 1'b1; end
          OP_ADC: begin sel_x = AX_X; sel_y = AY_Y; mask_y = 1'b1; add_c = c_q; end
          OP_SUB: begin sel_x = AX_X; sel_y = AY_Y; mask_y = 1'b1; neg_y = 1'b1; end
          OP_SBC: begin sel_x = AX_X; sel_y = AY_Y; mask_y = 1'b1; neg_y = 1'b1; add_c = c_q; end
          OP_NEG: begin sel_y = AY_X; neg_y = 1'b1; end
          OP_INC: begin sel_x = AX_X; add_c = TP; end
          OP_DEC: begin sel_x = AX_X; add_c = TM; end
          OP_ADDI: begin sel_x = AX_X; sel_y = AY_IMM; mask_y = 1'b1; end
          OP_CMP: begin sel_x = AX_X; sel_y = AY_Y; neg_y = 1'b1; end
          OP_CMPI: begin sel_x = AX_X; sel_y = AY_IMM; neg_y = 1'b1; end
          default: ;
        endcase
      S_MUL: begin
        sel_x = AX_H;
        sel_y = mul_digit == TZ ? AY_ZERO : AY_X;
        neg_y = mul_digit == TM;
      end
      S_DSUB1, S_DSUB2: begin sel_x = AX_H; sel_y = AY_Y; mask_y = 1'b1; neg_y = sy != TM; end
      S_DADD: begin sel_x = AX_H; sel_y = AY_Y; mask_y = 1'b1; neg_y = sy == TM; end
      S_DSUM: begin sel_x = AX_L; sel_y = AY_B; end
      default: ;
    endcase
  end

  always_comb begin
    case (sel_x)
      AX_IP: add_x = ip_ext;
      AX_NEXT: add_x = next_ext;
      AX_X: add_x = x;
      AX_Y: add_x = y;
      AX_H: add_x = acc_h;
      AX_L: add_x = acc_l;
      default: add_x = ZERO;
    endcase
    case (sel_y)
      AY_THREE: y_raw = THREE;
      AY_SIX: y_raw = SIX;
      AY_IMM: y_raw = imm_ext;
      AY_BR3: y_raw = br3_off;
      AY_Y: y_raw = y;
      AY_X: y_raw = x;
      AY_B: y_raw = acc_b;
      default: y_raw = ZERO;
    endcase
    add_y = mask_y ? vmask(y_raw, n) : y_raw;
    if (neg_y) add_y = vneg(add_y);
  end

  assign add_out = vadd(add_x, add_y, add_c);
  assign sum = add_out[WB-1:0];

  logic [17:0] trit_tryte;
  always_comb
    for (int i = 0; i < 9; i++)
      trit_tryte[2*i +: 2] = is_tritwise2(op) ? trit_op2(op, acc_h[2*i +: 2], acc_b[2*i +: 2])
                                              : trit_op1(op, acc_h[2*i +: 2]);

  logic [WB-1:0] high_next, quotient, div_result;
  assign high_next = {TZ, sum[WB-1:2]};
  assign quotient = sx != sy && sx != TZ ? vneg(sum) : sum;
  assign div_result = op == OP_DIV ? quotient : (sx == TM ? vneg(acc_h) : acc_h);

  logic [WB-1:0] wb_val, wb_written;
  logic          wb_carry;
  logic [1:0]    wb_v, high_sign;
  assign high_sign = vsign(high_next);
  always_comb begin
    wb_val = sum;
    wb_carry = 1'b0;
    case (state)
      S_EXEC:
        case (op)
          OP_LDI: wb_val = imm_ext;
          OP_MOV: wb_val = y;
          OP_ADD, OP_ADC, OP_SUB, OP_SBC, OP_NEG, OP_INC, OP_DEC, OP_ADDI: wb_carry = 1'b1;
          default: ;
        endcase
      S_LOAD, S_POP: wb_val = vext(rbuf);
      S_MUL: wb_val = {TZ, sum[1:0], acc_l[161:2]};
      S_TRIT: wb_val = {TZ, trit_tryte, acc_l[161:18]};
      S_SHIFT: wb_val = acc_h;
      S_DSUM: wb_val = div_result;
      default: ;
    endcase
    wb_written = vmask(wb_val, n);
    if (state == S_MUL && high_sign != TZ) wb_v = high_sign;
    else if (state == S_SHIFT) wb_v = op == OP_SHL ? sticky : TZ;
    else if (state == S_TRIT) wb_v = TZ;
    else wb_v = vsign_from(wb_val, n);
  end

  logic signed [31:0] ip_low;
  logic               ip_fits, imm_fits;
  assign ip_low = low_value(ip_ext);
  assign ip_fits = fits(ip_ext, 4'd3, mem_size);
  assign imm_fits = fits(ip_ext, 4'd6, mem_size);

  logic signed [31:0] shift_low;
  logic               shift_ok;
  always_comb begin
    shift_low = 0;
    for (int i = 4; i >= 0; i--) shift_low = shift_low * 3 + $signed({30'd0, imm_q[2*i +: 2]}) - 1;
    shift_ok = imm_q[53:10] == {22{TZ}} && shift_low >= 0 && shift_low <= 81;
  end

  logic [AW-1:0] addr_low;
  assign addr_low = AW'(low_value(sum));

  always_comb begin
    mem_we = 1'b0;
    mem_addr = rd_base + AW'(rd_cnt);
    mem_wdata = wbuf[18*wr_cnt +: 18];
    if (state == S_WRITE) begin
      mem_we = 1'b1;
      mem_addr = wr_base + AW'(wr_cnt);
    end
  end

  task automatic stop_fault(input logic [2:0] code);
    mode_q <= MODE_FAULT;
    fault_q <= code;
    state <= S_STOP;
  endtask

  task automatic retire(input logic [55:0] target);
    ip_q <= target;
    steps_q <= steps_q + 64'd1;
    state <= S_CHECK;
  endtask

  task automatic start_read(input logic [AW-1:0] base, input logic [3:0] count, input state_t ret);
    rd_base <= base;
    rd_k <= count;
    rd_cnt <= 4'd0;
    rbuf <= ZERO9;
    rd_ret <= ret;
    state <= S_READ;
  endtask

  task automatic start_write(input logic [AW-1:0] base, input logic [3:0] count, input logic [161:0] data,
                             input state_t ret);
    wr_base <= base;
    wr_k <= count;
    wr_cnt <= 4'd0;
    wbuf <= data;
    wr_ret <= ret;
    state <= S_WRITE;
  endtask

  task automatic write_back;
    rf <= write_view(rf, a_row, a_view, wb_written[161:0]);
    s_q <= vsign(wb_written);
    c_q <= wb_carry ? wb_v : TZ;
    v_q <= wb_v;
  endtask

  task automatic append_digit(input logic [1:0] qa, input logic [1:0] qb);
    acc_l <= {acc_l[WB-3:0], qa};
    acc_b <= {acc_b[WB-3:0], qb};
    if (cnt == 7'd0) state <= S_DSUM;
    else begin
      cnt <= cnt - 7'd1;
      state <= S_DSHIFT;
    end
  endtask

  always_ff @(posedge clk) begin
    if (rst) begin
      state <= S_CHECK;
      mode_q <= MODE_RUN;
      fault_q <= 3'd0;
      exit_q <= {27{TZ}};
      ip_q <= entry;
      next_q <= {28{TZ}};
      tgt_q <= {28{TZ}};
      sp_q <= mem_size;
      steps_q <= 64'd0;
      rf <= {243{TZ}};
      s_q <= TZ;
      c_q <= TZ;
      v_q <= TZ;
      ir <= {27{TZ}};
      imm_q <= {27{TZ}};
      rbuf <= ZERO9;
      wbuf <= ZERO9;
      rd_cnt <= 4'd0;
      rd_k <= 4'd0;
      wr_cnt <= 4'd0;
      wr_k <= 4'd0;
      rd_base <= '0;
      wr_base <= '0;
      rd_ret <= S_CHECK;
      wr_ret <= S_CHECK;
      acc_h <= ZERO;
      acc_l <= ZERO;
      acc_b <= ZERO;
      acc_x <= ZERO;
      cnt <= 7'd0;
      sticky <= TZ;
    end else begin
      case (state)
        S_CHECK:
          if (steps_q >= budget) stop_fault(FAULT_BUDGET);
          else if (!ip_fits) stop_fault(FAULT_MEMORY);
          else start_read(AW'(ip_low), 4'd3, S_DECODE);

        S_READ: begin
          if (rd_cnt != 4'd0) rbuf[18*(rd_cnt-4'd1) +: 18] <= mem_rdata;
          if (rd_cnt == rd_k) state <= rd_ret;
          else rd_cnt <= rd_cnt + 4'd1;
        end

        S_WRITE:
          if (wr_cnt == wr_k - 4'd1) state <= wr_ret;
          else wr_cnt <= wr_cnt + 4'd1;

        S_DECODE: begin
          ir <= rbuf[53:0];
          if (vbad(rbuf)) stop_fault(FAULT_BADTRIT);
          else state <= S_LEGAL;
        end

        S_LEGAL:
          if (!legal) stop_fault(FAULT_ILLEGAL);
          else if (has_long) begin
            if (!imm_fits) stop_fault(FAULT_MEMORY);
            else start_read(AW'(ip_low + 3), 4'd3, S_NEXT);
          end else begin
            imm_q <= {{13{TZ}}, short_imm};
            state <= S_NEXT;
          end

        S_NEXT:
          if (has_long && vbad(rbuf)) stop_fault(FAULT_BADTRIT);
          else begin
            if (has_long) imm_q <= rbuf[53:0];
            next_q <= sum[55:0];
            state <= S_EXEC;
          end

        S_EXEC:
          case (op)
            OP_NOP: retire(next_q);
            OP_HALT: begin
              mode_q <= MODE_EXIT;
              exit_q <= {27{TZ}};
              steps_q <= steps_q + 64'd1;
              state <= S_STOP;
            end
            OP_SYS: state <= S_HOST;
            OP_JMP, OP_BRT, OP_BR3: retire(sum[55:0]);
            OP_JSR:
              if (sp_q < stack_limit + 32'd3) stop_fault(FAULT_STACK);
              else begin
                tgt_q <= sum[55:0];
                start_write(AW'(sp_q - 32'd3), 4'd3, {ZERO9[161:54], next_q[53:0]}, S_JSR);
              end
            OP_RET:
              if (sp_q + 32'd3 > mem_size) stop_fault(FAULT_STACK);
              else start_read(AW'(sp_q), 4'd3, S_RET);
            OP_JR: retire({TZ, x[53:0]});
            OP_LD, OP_ST:
              if (!fits(sum, k_trytes, mem_size)) stop_fault(FAULT_MEMORY);
              else if (op == OP_LD) start_read(addr_low, k_trytes, S_LOAD);
              else start_write(addr_low, k_trytes, x[161:0], S_STORE);
            OP_PUSH:
              if (sp_q < stack_limit + {28'd0, k_trytes}) stop_fault(FAULT_STACK);
              else start_write(AW'(sp_q - {28'd0, k_trytes}), k_trytes, x[161:0], S_PUSH);
            OP_POP:
              if (sp_q + {28'd0, k_trytes} > mem_size) stop_fault(FAULT_STACK);
              else start_read(AW'(sp_q), k_trytes, S_POP);
            OP_CMP, OP_CMPI: begin
              s_q <= vsign(sum);
              c_q <= TZ;
              v_q <= TZ;
              retire(next_q);
            end
            OP_MUL: begin
              acc_h <= ZERO;
              acc_l <= ZERO;
              acc_b <= vmask(y, n);
              cnt <= LAST_TRIT;
              state <= S_MUL;
            end
            OP_DIV, OP_MOD:
              if (sy == TZ) stop_fault(FAULT_DIVZERO);
              else begin
                acc_h <= ZERO;
                acc_l <= ZERO;
                acc_b <= ZERO;
                acc_x <= sx == TM ? vneg(x) : x;
                cnt <= LAST_TRIT;
                state <= S_DSHIFT;
              end
            OP_SHL, OP_SHR:
              if (!shift_ok) stop_fault(FAULT_ILLEGAL);
              else begin
                acc_h <= x;
                cnt <= 7'(shift_low);
                sticky <= TZ;
                state <= S_SHIFT;
              end
            default:
              if (is_tritwise2(op) || is_tritwise1(op)) begin
                acc_h <= x;
                acc_b <= y;
                cnt <= LAST_TRYTE;
                state <= S_TRIT;
              end else begin
                write_back();
                retire(next_q);
              end
          endcase

        S_HOST:
          if (hc_ack) begin
            if (imm_q == {27{TZ}}) begin
              mode_q <= MODE_EXIT;
              exit_q <= rf[53:0];
              steps_q <= steps_q + 64'd1;
              state <= S_STOP;
            end else begin
              rf[0 +: 54] <= hc_result;
              rf[54 +: 54] <= hc_error;
              s_q <= vsign({{55{TZ}}, hc_error});
              c_q <= TZ;
              v_q <= TZ;
              retire(next_q);
            end
          end

        S_JSR: begin
          sp_q <= sp_q - 32'd3;
          retire(tgt_q);
        end

        S_RET:
          if (vbad(rbuf)) stop_fault(FAULT_BADTRIT);
          else begin
            sp_q <= sp_q + 32'd3;
            retire({TZ, rbuf[53:0]});
          end

        S_LOAD:
          if (vbad(rbuf)) stop_fault(FAULT_BADTRIT);
          else begin
            write_back();
            retire(next_q);
          end

        S_STORE: retire(next_q);

        S_PUSH: begin
          sp_q <= sp_q - {28'd0, k_trytes};
          retire(next_q);
        end

        S_POP:
          if (vbad(rbuf)) stop_fault(FAULT_BADTRIT);
          else begin
            sp_q <= sp_q + {28'd0, k_trytes};
            write_back();
            retire(next_q);
          end

        S_MUL: begin
          acc_l[161:0] <= {sum[1:0], acc_l[161:2]};
          acc_h <= high_next;
          acc_b <= {TZ, acc_b[WB-1:2]};
          if (cnt == 7'd0) begin
            write_back();
            retire(next_q);
          end else cnt <= cnt - 7'd1;
        end

        S_TRIT: begin
          acc_l[161:0] <= {trit_tryte, acc_l[161:18]};
          acc_h <= {{9{TZ}}, acc_h[WB-1:18]};
          acc_b <= {{9{TZ}}, acc_b[WB-1:18]};
          if (cnt == 7'd0) begin
            write_back();
            retire(next_q);
          end else cnt <= cnt - 7'd1;
        end

        S_SHIFT:
          if (cnt == 7'd0) begin
            write_back();
            retire(next_q);
          end else begin
            cnt <= cnt - 7'd1;
            if (op == OP_SHL) begin
              if (sticky == TZ) sticky <= vtrit(acc_h, n - 7'd1);
              acc_h <= vmask({acc_h[WB-3:0], TZ}, n);
            end else acc_h <= {TZ, acc_h[WB-1:2]};
          end

        S_DSHIFT: begin
          acc_h <= {acc_h[WB-3:0], acc_x[161:160]};
          acc_x <= {acc_x[WB-3:0], TZ};
          state <= S_DSUB1;
        end

        S_DSUB1:
          if (vsign(sum) == TM) begin
            if (vsign(acc_h) == TM) state <= S_DADD;
            else append_digit(TZ, TZ);
          end else begin
            acc_h <= sum;
            state <= S_DSUB2;
          end

        S_DSUB2:
          if (vsign(sum) != TM) begin
            acc_h <= sum;
            append_digit(TP, TP);
          end else append_digit(TP, TZ);

        S_DADD: begin
          acc_h <= sum;
          append_digit(TM, TZ);
        end

        S_DSUM: begin
          write_back();
          retire(next_q);
        end

        default: ;
      endcase
    end
  end

endmodule
