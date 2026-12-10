// Blackbox for the Lattice ECP5 output flipflop used by the HDMI output registers.
// The real cell lives in the vendor library (latticehcipclldk); for the equivalence
// checks only its port names matter (see "Blackboxed instances" in verification/README.md).
(* blackbox *)
module OFS1P3IX (
    input  wire CD,
    input  wire D,
    input  wire SP,
    input  wire SCLK,
    output wire Q
);
endmodule
