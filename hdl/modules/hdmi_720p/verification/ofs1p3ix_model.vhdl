-- Behavioural model of the Lattice ECP5 output flipflop OFS1P3IX (positive edge, clock
-- enable SP, synchronous clear CD), the VHDL twin of ofs1p3ix_model.v for the fully
-- instantiated 'screens' check. It binds to the OFS1P3IX component of hdmi_720p.vhdl.
library ieee;
use ieee.std_logic_1164.all;

entity OFS1P3IX is
    port ( CD   : in  std_logic;
           D    : in  std_logic;
           SP   : in  std_logic;
           SCLK : in  std_logic;
           Q    : out std_logic );
end entity;

architecture model of OFS1P3IX is
begin
    process (SCLK)
    begin
        if rising_edge(SCLK) then
            if CD = '1' then
                Q <= '0';
            elsif SP = '1' then
                Q <= D;
            end if;
        end if;
    end process;
end architecture;
