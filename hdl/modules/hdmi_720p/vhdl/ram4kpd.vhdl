library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity dualPortRam4k is
    port (
        address1    : in  std_logic_vector(11 downto 0);
        address2    : in  std_logic_vector(11 downto 0);
        clock1      : in  std_logic;
        clock2      : in  std_logic;
        writeEnable : in  std_logic;
        dataIn1     : in  std_logic_vector(7 downto 0);
        dataOut2    : out std_logic_vector(7 downto 0)        
    );
end entity;

architecture rtl of dualPortRam4k is

    type t_memory is array (0 to 4095) of std_logic_vector(7 downto 0);
    signal memory : t_memory;

begin

    writePort : process (clock1)
    begin
        if rising_edge(clock1) then
            if ?? writeEnable then
                memory(to_integer(unsigned(address1))) <= dataIn1;
            end if;
        end if;
    end process;

    readPort : process (clock2)
    begin
        if rising_edge(clock2) then
            dataOut2 <= memory(to_integer(unsigned(address2)));
        end if;
    end process;

end architecture;