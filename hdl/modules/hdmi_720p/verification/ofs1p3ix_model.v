// Behavioural model of the Lattice ECP5 output flipflop OFS1P3IX (positive edge, clock
// enable SP, synchronous clear CD), for the fully instantiated 'screens' check. Gold and
// silver (ofs1p3ix_model.vhdl) both use it, so the flipflops are compared like any other
// logic instead of becoming independent free values as blackboxes after 'flatten'.
module OFS1P3IX (
    input  wire CD,
    input  wire D,
    input  wire SP,
    input  wire SCLK,
    output reg  Q
);
  always @(posedge SCLK)
    if (CD) Q <= 1'b0;
    else if (SP) Q <= D;
endmodule
