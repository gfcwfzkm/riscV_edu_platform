library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity graphicsController is
    generic (
        DataBits    : positive := 32;  -- must be 32 for this module
        AddrBits    : positive := 32;
        BaseAddress : std_logic_vector(AddrBits - 1 downto 0) := (others => '0')
    );
    port (
        CLK_I : in std_logic;
        RST_I : in std_logic;

        graphicsWidth  : out std_logic_vector(9 downto 0);
        graphicsHeight : out std_logic_vector(9 downto 0);
        -- here we define the interface to the pixel buffer
        newScreen : in std_logic;
        newLine   : in std_logic;
        bufferWe      : out std_logic;
        bufferAddress : out std_logic_vector(8 downto 0);
        bufferData    : out std_logic_vector(31 downto 0);
        writeIndex    : out std_logic;
        dualPixel     : out std_logic;
        grayscale     : out std_logic;

        -- here the bus master interface signals are defined
        master_DAT_I : in std_logic_vector(DataBits - 1 downto 0);
        master_DAT_O : out std_logic_vector(DataBits - 1 downto 0);
        master_ACK_I : in std_logic;
        master_ADDR_O : out std_logic_vector(AddrBits - 1 downto 0);
        master_CYC_O : out std_logic;
        master_ERR_I : in std_logic;
        master_SEL_O : out std_logic_vector(DataBits / 8 - 1 downto 0);
        master_STB_O : out std_logic;
        master_WE_O  : out std_logic;
        master_CTI_O : out std_logic_vector(2 downto 0);
        master_BTE_O : out std_logic_vector(1 downto 0); -- Registered feedback

        -- here the bus slave interface signals are defined
        slave_DAT_I : in std_logic_vector(DataBits - 1 downto 0);
        slave_DAT_O : out std_logic_vector(DataBits - 1 downto 0);
        slave_ACK_O : out std_logic;
        slave_ADDR_I : in std_logic_vector(AddrBits - 1 downto 0);
        slave_CYC_I : in std_logic;
        slave_ERR_O : out std_logic;
        slave_SEL_I : in std_logic_vector(DataBits / 8 - 1 downto 0);
        slave_STB_I : in std_logic;
        slave_WE_I  : in std_logic;
        slave_CTI_I : in std_logic_vector(2 downto 0) -- Registered feedback
    );
end entity;

--
-- This module implements a memory mapped slave that has following memory map (baseAddress+)
-- and allows only word single accesses:
-- 0 -> The width of the graphic area (read-write) (maximum value is 640) (1<<31 gives double pixel, here maximum value 320)
-- 4 -> The height of the graphic area (read-write) (maximum value is 720) (1<<31 gives double line, here maximum value 360)
-- 8 -> The color mode: 1 for RGB565 16 bits/pixel (default), 2 for grayscale 8bits/pixel
-- C -> The start address of the frame/pixel buffer (read-write). It needs to be word-alligned
--      (bits 1,0 need to be 0) otherwise the module is disabled. The graphic screen will be
--      black if the modules is disabled.
--
-- Furthermore, it provides a DMA-master that reads the pixels from the bus if the modules is
-- enabled.
--
architecture rtl of graphicsController is

    subtype t_dmaState is std_logic_vector(2 downto 0);
    constant IDLE             : t_dmaState := "000";
    constant DO_READ          : t_dmaState := "001";
    constant READ_DONE        : t_dmaState := "010";
    constant ERROR            : t_dmaState := "011";
    constant INIT_WRITE_BLACK : t_dmaState := "100";
    constant WRITE_BLACK      : t_dmaState := "101";

    signal s_ackReg, s_errReg                        : std_logic;
    signal s_graphicsWidthReg, s_graphicsHeightReg   : std_logic_vector(9 downto 0);
    signal s_dualLineReg, s_dualPixelReg, s_grayScaleReg : std_logic;
    signal s_frameBufferAddressReg, s_selectedData, s_dataInReg : std_logic_vector(31 downto 0);
    signal isMyTransaction, isValidTransaction       : std_logic;
    signal s_weWidth, s_weHeight, s_weGray, s_weFrame : std_logic;
    signal s_graphicsWidth, s_graphicsHeight         : std_logic_vector(9 downto 0);

    signal s_dmaStateReg, s_dmaStateNext : t_dmaState;
    signal s_skipLineReg                 : std_logic;
    signal s_writeAddressReg             : std_logic_vector(9 downto 0);
    signal s_writeBufferIndexReg         : std_logic;
    signal s_requestData                 : std_logic;
    signal s_burstSizeSel                : std_logic_vector(1 downto 0);
    signal s_nrOfWordsToFetch            : std_logic_vector(8 downto 0);

begin

    isMyTransaction <= slave_CYC_I and slave_STB_I when slave_ADDR_I(AddrBits - 1 downto 4) = BaseAddress(AddrBits - 1 downto 4) else '0';
    isValidTransaction <= isMyTransaction when slave_SEL_I = (slave_SEL_I'range => '1') and slave_CTI_I = "000" else '0';
    s_weWidth  <= isValidTransaction and slave_WE_I and not s_ackReg when slave_ADDR_I(3 downto 2) = "00" else '0';
    s_weHeight <= isValidTransaction and slave_WE_I and not s_ackReg when slave_ADDR_I(3 downto 2) = "01" else '0';
    s_weGray   <= isValidTransaction and slave_WE_I and not s_ackReg when slave_ADDR_I(3 downto 2) = "10" else '0';
    s_weFrame  <= isValidTransaction and slave_WE_I and not s_ackReg when slave_ADDR_I(3 downto 2) = "11" else '0';

    s_graphicsWidth <= std_logic_vector(to_unsigned(640, 10)) when s_dataInReg(31) = '1' and unsigned(s_dataInReg(9 downto 0)) > 320 else
                       s_dataInReg(8 downto 0) & '0'          when ?? s_dataInReg(31)                                                else
                       std_logic_vector(to_unsigned(640, 10)) when unsigned(s_dataInReg(9 downto 0)) > 640                           else
                       s_dataInReg(9 downto 0);
    s_graphicsHeight <= std_logic_vector(to_unsigned(720, 10)) when s_dataInReg(31) = '1' and unsigned(s_dataInReg(9 downto 0)) > 360 else
                        s_dataInReg(8 downto 0) & '0'          when ?? s_dataInReg(31)                                                else
                        std_logic_vector(to_unsigned(720, 10)) when unsigned(s_dataInReg(9 downto 0)) > 720                           else
                        s_dataInReg(9 downto 0);

    graphicsWidth  <= s_graphicsWidthReg;
    graphicsHeight <= s_graphicsHeightReg;
    dualPixel      <= s_dualPixelReg;
    grayscale      <= s_grayScaleReg;
    slave_ACK_O    <= s_ackReg;
    slave_ERR_O    <= s_errReg;

    selectReadData : process (slave_ADDR_I, s_dualPixelReg, s_graphicsWidthReg,
                              s_dualLineReg, s_graphicsHeightReg,
                              s_grayScaleReg, s_frameBufferAddressReg)
    begin
        case slave_ADDR_I(3 downto 2) is
            when "00" =>
                if ?? s_dualPixelReg then
                    s_selectedData <= s_dualPixelReg & (21 downto 0 => '0') & s_graphicsWidthReg(9 downto 1);
                else
                    s_selectedData <= (21 downto 0 => '0') & s_graphicsWidthReg;
                end if;
            when "01" =>
                if ?? s_dualLineReg then
                    s_selectedData <= s_dualLineReg & (21 downto 0 => '0') & s_graphicsHeightReg(9 downto 1);
                else
                    s_selectedData <= (21 downto 0 => '0') & s_graphicsHeightReg;
                end if;
            when "10" =>
                s_selectedData <= (31 downto 2 => '0') & s_grayScaleReg & not s_grayScaleReg;
            when others =>
                s_selectedData <= s_frameBufferAddressReg;
        end case;
    end process selectReadData;

    sync : process (CLK_I)
    begin
        if rising_edge(CLK_I) then
            slave_DAT_O <= s_selectedData;
            s_dataInReg <= slave_DAT_I;
            s_graphicsWidthReg <= std_logic_vector(to_unsigned(512, 10)) when ?? RST_I     else
                                  s_graphicsWidth                        when ?? s_weWidth else 
                                  s_graphicsWidthReg;
            s_graphicsHeightReg <= std_logic_vector(to_unsigned(512, 10)) when ?? RST_I      else
                                   s_graphicsHeight                       when ?? s_weHeight else 
                                   s_graphicsHeightReg;
            s_frameBufferAddressReg <= x"00000001" when ?? RST_I     else
                                       s_dataInReg when ?? s_weFrame else s_frameBufferAddressReg;
            s_dualLineReg <= '0'              when ?? RST_I      else
                             s_dataInReg(31)  when ?? s_weHeight else s_dualLineReg;
            s_dualPixelReg <= '0'             when ?? RST_I     else
                              s_dataInReg(31) when ?? s_weWidth else s_dualPixelReg;
            s_grayScaleReg <= '0'             when ?? RST_I      else
                              s_dataInReg(1)  when ?? s_weGray   else s_grayScaleReg;
            s_ackReg <= isValidTransaction when isMyTransaction = '1' and s_ackReg = '0' else '0';
            s_errReg <= not isValidTransaction when isMyTransaction = '1' and s_errReg = '0' else '0';
        end if;
    end process sync;

    -- here the bus-master DMA-controller is defined
    s_requestData <= newScreen or (newLine and not s_dualLineReg) or
                     (newLine and s_dualLineReg and not s_skipLineReg);
    -- the number of pixels per line are:
    -- s_dualLineReg  s_grayScaleReg  NrOfPixels:         NrOfWords (32-bit):
    --       0              0         s_graphicsWidthReg  s_graphicsWidthReg >> 1
    --       0              1         s_graphicsWidthReg  s_graphicsWidthReg >> 2
    --       1              0         s_graphicsWidthReg  s_graphicsWidthReg >> 2
    --       1              1         s_graphicsWidthReg  s_graphicsWidthReg >> 3
    s_burstSizeSel <= s_dualLineReg & s_grayScaleReg;

    writeIndex     <= s_writeBufferIndexReg;
    bufferAddress  <= s_writeAddressReg(8 downto 0);
    bufferData     <= (others => '0') when s_dmaStateReg = WRITE_BLACK else master_DAT_I;
    bufferWe       <= '1' when s_dmaStateReg = WRITE_BLACK or
                                (s_dmaStateReg = DO_READ and master_ACK_I = '1') else '0';
    master_CYC_O   <= '1' when s_dmaStateReg = DO_READ else '0';
    master_STB_O   <= '1' when s_dmaStateReg = DO_READ else '0';
    master_DAT_O   <= (others => '0');
    master_SEL_O   <= (others => '1');
    master_WE_O    <= '0';
    master_CTI_O   <= "111" when s_dmaStateReg = DO_READ and
                                 s_writeAddressReg(8 downto 0) = s_nrOfWordsToFetch else "001";
    master_BTE_O   <= "00";

    computeNrOfWords : process (s_burstSizeSel, s_graphicsWidthReg)
    begin
        case s_burstSizeSel is
            when "00" =>
                s_nrOfWordsToFetch <= std_logic_vector(unsigned(s_graphicsWidthReg(9 downto 1)) - 1);
            when "11" =>
                s_nrOfWordsToFetch <= std_logic_vector(resize(unsigned(s_graphicsWidthReg(9 downto 3)), 9) - 1);
            when others =>
                s_nrOfWordsToFetch <= std_logic_vector(resize(unsigned(s_graphicsWidthReg(9 downto 2)), 9) - 1);
        end case;
    end process computeNrOfWords;

    dmaNextState : process (s_dmaStateReg, s_requestData, s_frameBufferAddressReg,
                            s_writeAddressReg, s_nrOfWordsToFetch, master_ACK_I, master_ERR_I)
    begin
        case s_dmaStateReg is
            when IDLE =>
                if ?? s_requestData then
                    if s_frameBufferAddressReg(1 downto 0) = "00" then
                        s_dmaStateNext <= DO_READ;
                    else
                        s_dmaStateNext <= INIT_WRITE_BLACK;
                    end if;
                else
                    s_dmaStateNext <= IDLE;
                end if;
            when DO_READ =>
                if (s_writeAddressReg(8 downto 0) = s_nrOfWordsToFetch and master_ACK_I = '1') or
                   master_ERR_I = '1' then
                    s_dmaStateNext <= READ_DONE;
                else
                    s_dmaStateNext <= DO_READ;
                end if;
            when INIT_WRITE_BLACK =>
                s_dmaStateNext <= WRITE_BLACK;
            when WRITE_BLACK =>
                if ?? s_writeAddressReg(9) then
                    s_dmaStateNext <= IDLE;
                else
                    s_dmaStateNext <= WRITE_BLACK;
                end if;
            when others =>
                s_dmaStateNext <= IDLE;
        end case;
    end process dmaNextState;

    dma : process (CLK_I)
    begin
        if rising_edge(CLK_I) then
            s_skipLineReg <= '0' when RST_I = '1' or newScreen = '1' else s_skipLineReg xor newLine;
            s_writeBufferIndexReg <= '0' when ?? RST_I                           else
                not s_writeBufferIndexReg when s_dmaStateReg = READ_DONE or
                    (s_dmaStateReg = WRITE_BLACK and s_writeAddressReg(9) = '1') else
                s_writeBufferIndexReg;
            s_dmaStateReg <= IDLE when ?? RST_I else s_dmaStateNext;
            s_writeAddressReg <= (others => '0') when s_dmaStateReg = IDLE else
                std_logic_vector(unsigned(s_writeAddressReg) + 1) when s_dmaStateReg = WRITE_BLACK or
                    (s_dmaStateReg = DO_READ and master_ACK_I = '1') else
                s_writeAddressReg;
            master_ADDR_O <= s_frameBufferAddressReg when RST_I = '1' or newScreen = '1' else
                std_logic_vector(unsigned(master_ADDR_O) + 4) when
                    s_dmaStateReg = DO_READ and master_ACK_I = '1' else
                master_ADDR_O;
        end if;
    end process dma;

end architecture;
