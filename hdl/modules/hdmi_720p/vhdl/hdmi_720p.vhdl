library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity hdmi_720p is
    port (
        pixelClockIn : in std_logic;
        reset        : in std_logic;
        testPicture  : in std_logic;
        pixelClkX2   : in std_logic;
        hdmiRed   : out std_logic_vector(4 downto 0);
        hdmiBlue  : out std_logic_vector(4 downto 0);
        hdmiGreen : out std_logic_vector(4 downto 0);
        pixelClock    : out std_logic;
        horizontalSync : out std_logic;
        verticalSync   : out std_logic;
        activePixel    : out std_logic;

        pixelIndex   : out std_logic_vector(10 downto 0);
        lineIndex    : out std_logic_vector(9 downto 0);
        requestPixel : out std_logic;
        newScreen    : out std_logic;
        nextLine     : out std_logic;
        hSyncOut     : out std_logic;
        vSyncOut     : out std_logic;
        hSyncIn  : in std_logic;
        vSyncIn  : in std_logic;
        activeIn : in std_logic;
        redIn  : in std_logic_vector(4 downto 0);
        blueIn : in std_logic_vector(4 downto 0);
        greenIn : in std_logic_vector(5 downto 0)
    );
end entity;

architecture rtl of hdmi_720p is

    -- The Lattice ECP5 output flipflop of the HDMI transmitter IOs. It is a vendor
    -- primitive and left as a black box: the equivalence checks prove only the logic
    -- around it (see verification/equivalence.toml).
    component OFS1P3IX is
        port ( CD   : in  std_logic;
               D    : in  std_logic;
               SP   : in  std_logic;
               SCLK : in  std_logic;
               Q    : out std_logic );
    end component;

    subtype t_state is std_logic_vector(1 downto 0);
    constant BACKPORCH  : t_state := "00";
    constant ACTIVE_VIDEO : t_state := "01";  -- name avoids clash with port activePixel
    constant FRONTPORCH : t_state := "10";
    constant SYNC       : t_state := "11";

    constant horizontalBackPorch      : std_logic_vector(10 downto 0) := std_logic_vector(to_unsigned(220 - 1, 11));
    constant horizontalFrontPorch     : std_logic_vector(10 downto 0) := std_logic_vector(to_unsigned(110 - 1, 11));
    constant horizontalSyncCount      : std_logic_vector(10 downto 0) := std_logic_vector(to_unsigned(40 - 1, 11));
    constant horizontalActiveVideo    : std_logic_vector(10 downto 0) := std_logic_vector(to_unsigned(1280 - 1, 11));
    constant verticalBackPorch        : std_logic_vector(9 downto 0) := std_logic_vector(to_unsigned(20 - 1, 10));
    constant verticalFrontPorch       : std_logic_vector(9 downto 0) := std_logic_vector(to_unsigned(5 - 1, 10));
    constant verticalSyncCount        : std_logic_vector(9 downto 0) := std_logic_vector(to_unsigned(5 - 1, 10));
    constant verticalActiveVideo      : std_logic_vector(9 downto 0) := std_logic_vector(to_unsigned(720 - 1, 10));

    signal s_redReg, s_blueReg       : std_logic_vector(4 downto 0);
    signal s_greenReg                : std_logic_vector(5 downto 0);
    signal s_hSyncReg, s_vSyncReg, s_activeReg : std_logic;
    signal s_activeVideo             : std_logic;
    signal s_horizontalCounterZero, s_nextLine, s_verticalCounterZero : std_logic;
    signal s_red, s_blue             : std_logic_vector(4 downto 0);
    signal s_green                   : std_logic_vector(5 downto 0);
    signal s_horizontalNextState, s_verticalNextState : t_state;
    signal s_horizontalState, s_verticalState         : t_state;
    signal s_horizontalCounterNext   : std_logic_vector(10 downto 0);
    signal s_horizontalCounter, s_horizontalReloadValue : std_logic_vector(10 downto 0);
    signal s_verticalCounterNext     : std_logic_vector(9 downto 0);
    signal s_verticalCounter, s_verticalReloadValue    : std_logic_vector(9 downto 0);
    signal s_horizontalSync, s_verticalSync, s_newScreen : std_logic;
    signal s_earlyNextLine           : std_logic;

    -- all outputs are registered
    signal s_pixelClockReg : std_logic;

    -- nets driving the blackboxed OFS1P3IX outputs (named with a trailing 'Out'
    -- because VHDL is case-insensitive and the ports are activePixel/pixelClock/...)
    signal pixelClockOut    : std_logic;
    signal horizontalSyncOut : std_logic;
    signal verticalSyncOut   : std_logic;
    signal activePixelOut    : std_logic;

begin

    hsyncff : OFS1P3IX port map ( CD => reset, D => s_hSyncReg, SP => '1',
                                  SCLK => pixelClkX2, Q => horizontalSyncOut );
    vsyncff : OFS1P3IX port map ( CD => reset, D => s_vSyncReg, SP => '1',
                                  SCLK => pixelClkX2, Q => verticalSyncOut );
    activeff : OFS1P3IX port map ( CD => reset, D => s_activeReg, SP => '1',
                                   SCLK => pixelClkX2, Q => activePixelOut );
    clockff : OFS1P3IX port map ( CD => reset, D => s_pixelClockReg, SP => '1',
                                  SCLK => pixelClkX2, Q => pixelClockOut );

    redff0 : OFS1P3IX port map ( CD => reset, D => s_redReg(0), SP => '1', SCLK => pixelClkX2, Q => hdmiRed(0) );
    greenff0 : OFS1P3IX port map ( CD => reset, D => s_greenReg(1), SP => '1', SCLK => pixelClkX2, Q => hdmiGreen(0) );
    blueff0 : OFS1P3IX port map ( CD => reset, D => s_blueReg(0), SP => '1', SCLK => pixelClkX2, Q => hdmiBlue(0) );
    redff1 : OFS1P3IX port map ( CD => reset, D => s_redReg(1), SP => '1', SCLK => pixelClkX2, Q => hdmiRed(1) );
    greenff1 : OFS1P3IX port map ( CD => reset, D => s_greenReg(2), SP => '1', SCLK => pixelClkX2, Q => hdmiGreen(1) );
    blueff1 : OFS1P3IX port map ( CD => reset, D => s_blueReg(1), SP => '1', SCLK => pixelClkX2, Q => hdmiBlue(1) );
    redff2 : OFS1P3IX port map ( CD => reset, D => s_redReg(2), SP => '1', SCLK => pixelClkX2, Q => hdmiRed(2) );
    greenff2 : OFS1P3IX port map ( CD => reset, D => s_greenReg(3), SP => '1', SCLK => pixelClkX2, Q => hdmiGreen(2) );
    blueff2 : OFS1P3IX port map ( CD => reset, D => s_blueReg(2), SP => '1', SCLK => pixelClkX2, Q => hdmiBlue(2) );
    redff3 : OFS1P3IX port map ( CD => reset, D => s_redReg(3), SP => '1', SCLK => pixelClkX2, Q => hdmiRed(3) );
    greenff3 : OFS1P3IX port map ( CD => reset, D => s_greenReg(4), SP => '1', SCLK => pixelClkX2, Q => hdmiGreen(3) );
    blueff3 : OFS1P3IX port map ( CD => reset, D => s_blueReg(3), SP => '1', SCLK => pixelClkX2, Q => hdmiBlue(3) );
    redff4 : OFS1P3IX port map ( CD => reset, D => s_redReg(4), SP => '1', SCLK => pixelClkX2, Q => hdmiRed(4) );
    greenff4 : OFS1P3IX port map ( CD => reset, D => s_greenReg(5), SP => '1', SCLK => pixelClkX2, Q => hdmiGreen(4) );
    blueff4 : OFS1P3IX port map ( CD => reset, D => s_blueReg(4), SP => '1', SCLK => pixelClkX2, Q => hdmiBlue(4) );

    pixelClock <= pixelClockOut;
    horizontalSync <= horizontalSyncOut;
    verticalSync <= verticalSyncOut;
    activePixel <= activePixelOut;

    outputRegs : process (pixelClkX2)
    begin
        if rising_edge(pixelClkX2) then
            s_pixelClockReg <= '1' when ?? reset else not s_pixelClockReg;
            s_redReg <= s_red when ?? s_pixelClockReg else s_redReg;
            s_greenReg <= s_green when ?? s_pixelClockReg else s_greenReg;
            s_blueReg <= s_blue when ?? s_pixelClockReg else s_blueReg;
            s_hSyncReg <= s_hSyncReg when s_pixelClockReg = '0' else
                          hSyncIn when testPicture = '0' else s_horizontalSync;
            s_vSyncReg <= s_vSyncReg when s_pixelClockReg = '0' else
                          vSyncIn when testPicture = '0' else s_verticalSync;
            s_activeReg <= s_activeReg when s_pixelClockReg = '0' else
                           activeIn when testPicture = '0' else s_activeVideo;
        end if;
    end process outputRegs;

    -- here some control signals are defined
    controlRegs : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_earlyNextLine <= s_horizontalCounterZero when s_horizontalState = ACTIVE_VIDEO else '0';
            newScreen <= s_newScreen;
            nextLine <= s_earlyNextLine when s_verticalState = ACTIVE_VIDEO else '0';
            pixelIndex <= std_logic_vector(unsigned(horizontalActiveVideo) - unsigned(s_horizontalCounter));
            lineIndex <= std_logic_vector(unsigned(verticalActiveVideo) - unsigned(s_verticalCounter));
            requestPixel <= s_activeVideo;
            hSyncOut <= s_horizontalSync;
            vSyncOut <= s_verticalSync;
        end if;
    end process controlRegs;

    -- here the test picture is defined
    s_activeVideo <= '1' when s_horizontalState = ACTIVE_VIDEO and s_verticalState = ACTIVE_VIDEO else '0';
    s_red <= (others => '0') when s_activeVideo = '0' else
             s_horizontalCounter(9 downto 8) & "000" when ?? testPicture else redIn;
    s_green <= (others => '0') when s_activeVideo = '0' else
               s_horizontalCounter(7 downto 6) & "0000" when ?? testPicture else greenIn;
    s_blue <= (others => '0') when s_activeVideo = '0' else
              s_verticalCounter(8 downto 7) & "000" when ?? testPicture else blueIn;

    -- here we define the horizontal logic
    s_horizontalSync <= '1' when s_horizontalState = SYNC else '0';
    s_horizontalCounterZero <= '1' when unsigned(s_horizontalCounter) = 0 else '0';
    s_horizontalCounterNext <= s_horizontalReloadValue when ?? s_horizontalCounterZero else
                               std_logic_vector(unsigned(s_horizontalCounter) - 1);

    computeHorizontalNextState : process (s_horizontalState)
    begin
        case s_horizontalState is
            when BACKPORCH   => s_horizontalNextState <= ACTIVE_VIDEO;
            when ACTIVE_VIDEO => s_horizontalNextState <= FRONTPORCH;
            when FRONTPORCH  => s_horizontalNextState <= SYNC;
            when others      => s_horizontalNextState <= BACKPORCH;
        end case;
    end process computeHorizontalNextState;

    computeHorizontalReload : process (s_horizontalNextState)
    begin
        case s_horizontalNextState is
            when BACKPORCH   => s_horizontalReloadValue <= horizontalBackPorch;
            when ACTIVE_VIDEO => s_horizontalReloadValue <= horizontalActiveVideo;
            when FRONTPORCH  => s_horizontalReloadValue <= horizontalFrontPorch;
            when others      => s_horizontalReloadValue <= horizontalSyncCount;
        end case;
    end process computeHorizontalReload;

    horizontalFsm : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            if ?? reset then
                s_horizontalState <= SYNC;
                s_horizontalCounter <= horizontalSyncCount;
            else
                s_horizontalCounter <= s_horizontalCounterNext;
                if ?? s_horizontalCounterZero then
                    s_horizontalState <= s_horizontalNextState;
                end if;
            end if;
        end if;
    end process horizontalFsm;

    -- here we define the vertical logic
    s_newScreen <= s_verticalSync and s_verticalCounterZero;
    s_verticalSync <= '1' when s_verticalState = SYNC else '0';
    s_nextLine <= s_horizontalCounterZero when s_horizontalState = FRONTPORCH else '0';
    s_verticalCounterZero <= s_nextLine when unsigned(s_verticalCounter) = 0 else '0';
    s_verticalCounterNext <= s_verticalReloadValue when ?? s_verticalCounterZero else
                             std_logic_vector(unsigned(s_verticalCounter) - 1) when ?? s_nextLine else
                             s_verticalCounter;

    computeVerticalNextState : process (s_verticalState)
    begin
        case s_verticalState is
            when BACKPORCH   => s_verticalNextState <= ACTIVE_VIDEO;
            when ACTIVE_VIDEO => s_verticalNextState <= FRONTPORCH;
            when FRONTPORCH  => s_verticalNextState <= SYNC;
            when others      => s_verticalNextState <= BACKPORCH;
        end case;
    end process computeVerticalNextState;

    computeVerticalReload : process (s_verticalNextState)
    begin
        case s_verticalNextState is
            when BACKPORCH   => s_verticalReloadValue <= verticalBackPorch;
            when ACTIVE_VIDEO => s_verticalReloadValue <= verticalActiveVideo;
            when FRONTPORCH  => s_verticalReloadValue <= verticalFrontPorch;
            when others      => s_verticalReloadValue <= verticalSyncCount;
        end case;
    end process computeVerticalReload;

    verticalFsm : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            if ?? reset then
                s_verticalState <= SYNC;
                s_verticalCounter <= verticalSyncCount;
            else
                s_verticalCounter <= s_verticalCounterNext;
                if ?? s_verticalCounterZero then
                    s_verticalState <= s_verticalNextState;
                end if;
            end if;
        end if;
    end process verticalFsm;

end architecture;
