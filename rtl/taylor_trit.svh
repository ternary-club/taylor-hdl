  localparam logic [1:0] TM = 2'b00;
  localparam logic [1:0] TZ = 2'b01;
  localparam logic [1:0] TP = 2'b10;

  localparam int W = 82;
  localparam int WB = 2 * W;

  function automatic logic [1:0] tneg(input logic [1:0] t);
    tneg = {t == TM, t[0]};
  endfunction

  function automatic logic [WB-1:0] vneg(input logic [WB-1:0] v);
    for (int i = 0; i < W; i++) vneg[2*i +: 2] = tneg(v[2*i +: 2]);
  endfunction

  function automatic logic [3:0] tadd(input logic [1:0] x, input logic [1:0] y, input logic [1:0] c);
    logic [2:0] s;
    s = {1'b0, x} + {1'b0, y} + {1'b0, c};
    case (s)
      3'd0: tadd = {TM, TZ};
      3'd1: tadd = {TM, TP};
      3'd2: tadd = {TZ, TM};
      3'd3: tadd = {TZ, TZ};
      3'd4: tadd = {TZ, TP};
      3'd5: tadd = {TP, TM};
      3'd6: tadd = {TP, TZ};
      default: tadd = {TZ, TZ};
    endcase
  endfunction

  function automatic logic [WB+1:0] vadd(input logic [WB-1:0] x, input logic [WB-1:0] y, input logic [1:0] cin);
    logic [1:0] c;
    logic [3:0] r;
    c = cin;
    for (int i = 0; i < W; i++) begin
      r = tadd(x[2*i +: 2], y[2*i +: 2], c);
      vadd[2*i +: 2] = r[1:0];
      c = r[3:2];
    end
    vadd[WB +: 2] = c;
  endfunction

  function automatic logic [WB-1:0] vmask(input logic [WB-1:0] v, input logic [6:0] n);
    for (int i = 0; i < W; i++) vmask[2*i +: 2] = i < n ? v[2*i +: 2] : TZ;
  endfunction

  function automatic logic [1:0] vsign(input logic [WB-1:0] v);
    vsign = TZ;
    for (int i = 0; i < W; i++) if (v[2*i +: 2] != TZ) vsign = v[2*i +: 2];
  endfunction

  function automatic logic [1:0] vsign_from(input logic [WB-1:0] v, input logic [6:0] n);
    vsign_from = TZ;
    for (int i = 0; i < W; i++) if (i >= n && v[2*i +: 2] != TZ) vsign_from = v[2*i +: 2];
  endfunction

  function automatic logic [1:0] vtrit(input logic [WB-1:0] v, input logic [6:0] i);
    vtrit = v[2*i +: 2];
  endfunction

  function automatic logic vzero(input logic [WB-1:0] v);
    vzero = 1'b1;
    for (int i = 0; i < W; i++) if (v[2*i +: 2] != TZ) vzero = 1'b0;
  endfunction

  function automatic logic vbad(input logic [161:0] v);
    vbad = 1'b0;
    for (int i = 0; i < 81; i++) if (v[2*i +: 2] == 2'b11) vbad = 1'b1;
  endfunction

  function automatic logic [WB-1:0] vext(input logic [161:0] v);
    vext = {TZ, v};
  endfunction

  function automatic logic [6:0] view_trits(input logic [2:0] view);
    case (view)
      3'd1: view_trits = 7'd9;
      3'd2: view_trits = 7'd18;
      3'd3: view_trits = 7'd27;
      3'd4: view_trits = 7'd81;
      default: view_trits = 7'd0;
    endcase
  endfunction

  function automatic logic [3:0] view_trytes(input logic [2:0] view);
    case (view)
      3'd1: view_trytes = 4'd1;
      3'd2: view_trytes = 4'd2;
      3'd3: view_trytes = 4'd3;
      3'd4: view_trytes = 4'd9;
      default: view_trytes = 4'd0;
    endcase
  endfunction
