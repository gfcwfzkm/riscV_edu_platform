library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity screens is
    generic (
        pixelClockFrequency  : integer := 74_250_000;  -- the pixelclock is 74.25MHz
        cursorBlinkFrequency : integer := 1;
        customInstructionId  : std_logic_vector(6 downto 0) := (others => '0');
        DataBits             : positive := 32;  -- must be 32 for this module
        AddrBits             : positive := 32;
        baseAddress          : std_logic_vector(AddrBits - 1 downto 0) := (others => '0')
    );
    port (
        CLK_I        : in  std_logic;
        RST_I        : in  std_logic;
        pixelClockIn : in  std_logic;
        testPicture  : in  std_logic;
        nrOfScreens  : in  std_logic_vector(1 downto 0);

        -- Here the HDMI-interface signals are defined
        pixelClkX2   : in  std_logic;
        hdmiRed      : out std_logic_vector(4 downto 0);
        hdmiBlue     : out std_logic_vector(4 downto 0);
        hdmiGreen    : out std_logic_vector(4 downto 0);
        pixelClock   : out std_logic;
        horizontalSync : out std_logic;
        verticalSync   : out std_logic;
        activePixel    : out std_logic;

        -- Ci interface for screen 1
        ci1N     : in  std_logic_vector(6 downto 0);
        ci1DataA : in  std_logic_vector(31 downto 0);
        ci1DataB : in  std_logic_vector(31 downto 0);
        ci1Start  : in  std_logic;
        ci1Done   : out std_logic;
        ci1Result : out std_logic_vector(31 downto 0);

        -- Ci interface for screen 2
        ci2N     : in  std_logic_vector(6 downto 0);
        ci2DataA : in  std_logic_vector(31 downto 0);
        ci2DataB : in  std_logic_vector(31 downto 0);
        ci2Start  : in  std_logic;
        ci2Done   : out std_logic;
        ci2Result : out std_logic_vector(31 downto 0);

        -- Ci interface for screen 3
        ci3N     : in  std_logic_vector(6 downto 0);
        ci3DataA : in  std_logic_vector(31 downto 0);
        ci3DataB : in  std_logic_vector(31 downto 0);
        ci3Start  : in  std_logic;
        ci3Done   : out std_logic;
        ci3Result : out std_logic_vector(31 downto 0);

        -- here the bus master interface signals are defined
        master_DAT_I  : in  std_logic_vector(DataBits - 1 downto 0);
        master_DAT_O  : out std_logic_vector(DataBits - 1 downto 0);
        -- TAGD_I and TAGD_O are not implemented
        master_ACK_I  : in  std_logic;
        master_ADDR_O : out std_logic_vector(AddrBits - 1 downto 0);
        master_CYC_O  : out std_logic;
        master_ERR_I  : in  std_logic;
        -- LOCK_O is not used
        -- RTY_I is not implemented
        master_SEL_O  : out std_logic_vector(DataBits / 8 - 1 downto 0);
        master_STB_O  : out std_logic;
        -- TGA_O and TGC_O are not implemented
        master_WE_O   : out std_logic;
        master_CTI_O  : out std_logic_vector(2 downto 0);
        master_BTE_O  : out std_logic_vector(1 downto 0); -- Registered feedback

        -- here the bus slave interface signals are defined
        slave_DAT_I  : in  std_logic_vector(DataBits - 1 downto 0);
        slave_DAT_O  : out std_logic_vector(DataBits - 1 downto 0);
        -- TAGD_I and TAGD_O are not implemented
        slave_ACK_O  : out std_logic;
        slave_ADDR_I : in  std_logic_vector(AddrBits - 1 downto 0);
        slave_CYC_I  : in  std_logic;
        slave_ERR_O  : out std_logic;
        -- LOCK_I is not used
        -- RTY_I is not implemented
        slave_SEL_I  : in  std_logic_vector(DataBits / 8 - 1 downto 0);
        slave_STB_I  : in  std_logic;
        -- TGA_O and TGC_O are not implemented
        slave_WE_I   : in  std_logic;
        slave_CTI_I  : in  std_logic_vector(2 downto 0) -- Registered feedback
        -- BTE_I is not used
    );
end entity;

architecture rtl of screens is

    constant halfScreen             : std_logic_vector(10 downto 0) := std_logic_vector(to_unsigned(640, 11));
    constant verticalScreenSize     : std_logic_vector(9 downto 0)  := std_logic_vector(to_unsigned(720, 10));
    constant verticalHalfSize       : std_logic_vector(9 downto 0)  := std_logic_vector(to_unsigned(720 / 2, 10));
    constant cursorBlinkReloadValue : std_logic_vector(26 downto 0) :=
        std_logic_vector(to_unsigned(pixelClockFrequency / (cursorBlinkFrequency * 2) - 1, 27));

    signal s_requestPixel, s_newScreen, s_nextLine, s_hSyncIn, s_vSyncIn, s_grayscale : std_logic;
    signal s_hSyncOut, s_vSyncOut, s_activeOut : std_logic_vector(3 downto 0);
    signal s_testPicture                       : std_logic;
    signal s_redPixel, s_BluePixel             : std_logic_vector(4 downto 0);
    signal s_greenPixel                        : std_logic_vector(5 downto 0);
    signal s_pixelIndex                        : std_logic_vector(10 downto 0);
    signal s_lineIndex                         : std_logic_vector(9 downto 0);
    signal s_graphicsWidth                     : std_logic_vector(9 downto 0);
    signal graphicLeftMargin                   : std_logic_vector(10 downto 0);
    signal graphicLineBegin                    : std_logic_vector(10 downto 0);
    signal graphicLineEnd                      : std_logic_vector(10 downto 0);
    signal s_graphicsHeight                    : std_logic_vector(9 downto 0);
    signal graphicTopMargin                    : std_logic_vector(9 downto 0);
    signal graphicScreenEnd                    : std_logic_vector(9 downto 0);
    signal s_screenOffset, s_screenBar, s_screenHeight : std_logic_vector(10 downto 0);

    -- here we define the screen parameters
    signal s_textContent, s_isInGraphicRegion : std_logic_vector(2 downto 0);
    signal s_textScreen1Start, s_textScreen1Stop : std_logic_vector(9 downto 0);
    signal s_textScreen2Start, s_textScreen2Stop : std_logic_vector(9 downto 0);
    signal s_textScreen3Start, s_textScreen3Stop : std_logic_vector(9 downto 0);
    signal s_inTextScreen1, s_inTextScreen2, s_inTextScreen3 : std_logic;

    signal s_delayedNrOfScreensReg       : std_logic_vector(1 downto 0);
    signal s_screen1LineIndexReg         : std_logic_vector(9 downto 0);
    signal s_screen2LineIndexReg         : std_logic_vector(9 downto 0);
    signal s_screen3LineIndexReg         : std_logic_vector(9 downto 0);
    signal s_screen3LineIndex            : std_logic_vector(9 downto 0);
    signal s_screen2LineIndex            : std_logic_vector(9 downto 0);
    signal s_screen1LineIndex            : std_logic_vector(9 downto 0);
    signal s_text1RamWe                  : std_logic;
    signal s_text1RamData                : std_logic_vector(7 downto 0);
    signal s_text1RamAddress, s_text1RamLookupAddress : std_logic_vector(12 downto 0);
    signal s_text1BitSelector, s_text1LineIndex      : std_logic_vector(2 downto 0);
    signal s_text1ForeGroundColor, s_text1BackGroundColor : std_logic_vector(15 downto 0);
    signal s_text1CursorVisible          : std_logic;
    signal s_text2RamWe, s_text3RamWe    : std_logic;
    signal s_text2RamData, s_text3RamData : std_logic_vector(7 downto 0);
    signal s_text2RamAddress, s_text2RamLookupAddress : std_logic_vector(12 downto 0);
    signal s_text3RamAddress, s_text3RamLookupAddress : std_logic_vector(12 downto 0);
    signal s_text2BitSelector, s_text2LineIndex, s_text3BitSelector, s_text3LineIndex : std_logic_vector(2 downto 0);
    signal s_text2ForeGroundColor, s_text2BackGroundColor : std_logic_vector(15 downto 0);
    signal s_text3ForeGroundColor, s_text3BackGroundColor : std_logic_vector(15 downto 0);
    signal s_text2CursorVisible, s_text3CursorVisible : std_logic;
    signal s_modeChange                  : std_logic;
    signal s_resetText                   : std_logic;

    -- here the text buffers are defined
    signal s_ram1LookupAddrReg, s_ram2LookupAddrReg, s_ram3LookupAddrReg : std_logic_vector(11 downto 0);
    signal s_asciiSelector               : std_logic_vector(1 downto 0);
    signal s_screen3Reg, s_screen2Reg    : std_logic_vector(2 downto 0);
    signal s_asciiChar1, s_asciiChar2, s_asciiChar3 : std_logic_vector(7 downto 0);
    signal s_ram1We                      : std_logic;
    signal s_ram2LookupAddress           : std_logic_vector(11 downto 0);
    signal s_ram2WriteAddress            : std_logic_vector(11 downto 0);
    signal s_ram2We                      : std_logic;
    signal s_ram2Data                    : std_logic_vector(7 downto 0);

    -- lookup the bit pattern
    signal s_asciiLineIndexReg, s_aciiBitSelectorReg : std_logic_vector(2 downto 0);
    signal s_asciiChar                   : std_logic_vector(6 downto 0);
    signal s_asciiBits                   : std_logic_vector(7 downto 0);
    signal s_asciiLineIndex              : std_logic_vector(2 downto 0);
    signal s_aciiBitSelector             : std_logic_vector(2 downto 0);
    signal s_asciiBit                    : std_logic;

    -- here the cursor related signals are defined
    signal s_cursorBlinkCounterReg       : std_logic_vector(26 downto 0);
    signal s_cursorOnReg                 : std_logic;
    signal s_drawCursorReg               : std_logic_vector(2 downto 0);

    -- here the text RGB colors are defined
    signal s_selectedGrayData            : std_logic_vector(7 downto 0);
    signal s_textOnColor                 : std_logic_vector(15 downto 0);
    signal s_textOffColor                : std_logic_vector(15 downto 0);
    signal s_textRed                     : std_logic_vector(4 downto 0);
    signal s_textGreen                   : std_logic_vector(5 downto 0);
    signal s_textBlue                    : std_logic_vector(4 downto 0);

    -- here the graphics line buffer is defined
    signal s_readPixelCounterReg         : std_logic_vector(9 downto 0);
    signal s_graySelectReg               : std_logic_vector(1 downto 0);
    signal s_selectReg                   : std_logic;
    signal s_nextGraphicLineReg          : std_logic;
    signal s_pixelDataReg                : std_logic_vector(15 downto 0);
    signal s_pixelWe, s_newScreenSlow, s_newLineSlow, s_writeIndex, s_dualPixel : std_logic;
    signal s_readPixelCounterNext        : std_logic_vector(9 downto 0);
    signal s_dualPixelData1, s_dualPixelData2 : std_logic_vector(31 downto 0);
    signal s_dualPixelData               : std_logic_vector(31 downto 0);
    signal s_grayPixel                   : std_logic_vector(15 downto 0);
    signal s_pixelData                   : std_logic_vector(15 downto 0);
    signal s_pixelWriteData              : std_logic_vector(31 downto 0);
    signal s_pixelWriteAddress           : std_logic_vector(8 downto 0);
    signal s_pixelReadAddress            : std_logic_vector(8 downto 0);

begin

    -- we synchronize the testpicture with the new-screen
    syncTestPicture : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_testPicture <= '0' when ?? RST_I else testPicture when ?? s_newScreen else s_testPicture;
        end if;
    end process syncTestPicture;

    -- we map the core
    generator : entity work.hdmi_720p(rtl) port map (
        pixelClockIn => pixelClockIn,
        reset        => RST_I,
        testPicture  => s_testPicture,
        pixelClkX2   => pixelClkX2,
        hdmiRed      => hdmiRed,
        hdmiGreen    => hdmiGreen,
        hdmiBlue     => hdmiBlue,
        pixelClock   => pixelClock,
        horizontalSync => horizontalSync,
        verticalSync   => verticalSync,
        activePixel    => activePixel,
        pixelIndex   => s_pixelIndex,
        lineIndex    => s_lineIndex,
        requestPixel => s_requestPixel,
        newScreen    => s_newScreen,
        nextLine     => s_nextLine,
        hSyncOut     => s_hSyncIn,
        vSyncOut     => s_vSyncIn,
        hSyncIn  => s_hSyncOut(3),
        vSyncIn  => s_vSyncOut(3),
        activeIn => s_activeOut(3),
        redIn  => s_redPixel,
        blueIn => s_BluePixel,
        greenIn => s_greenPixel
    );

    graphicLeftMargin <= std_logic_vector(shift_right(unsigned(halfScreen) - resize(unsigned(s_graphicsWidth), 11), 1));
    graphicLineBegin  <= std_logic_vector(unsigned(halfScreen) + unsigned(graphicLeftMargin));
    graphicLineEnd    <= std_logic_vector(unsigned(graphicLineBegin) + resize(unsigned(s_graphicsWidth), 11));
    graphicTopMargin  <= std_logic_vector(shift_right(unsigned(verticalScreenSize) - unsigned(s_graphicsHeight), 1));
    graphicScreenEnd  <= std_logic_vector(unsigned(graphicTopMargin) + unsigned(s_graphicsHeight));

    syncAndDetectRegion : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_hSyncOut      <= s_hSyncOut(2 downto 0) & s_hSyncIn;
            s_vSyncOut      <= s_vSyncOut(2 downto 0) & s_vSyncIn;
            s_activeOut     <= s_activeOut(2 downto 0) & s_requestPixel;
            s_isInGraphicRegion(2 downto 1) <= s_isInGraphicRegion(1 downto 0);
            s_isInGraphicRegion(0) <= s_requestPixel when unsigned(s_lineIndex) >= unsigned(graphicTopMargin) and
                                                          unsigned(s_lineIndex) < unsigned(graphicScreenEnd) and
                                                          unsigned(s_pixelIndex) >= unsigned(graphicLineBegin) and
                                                          unsigned(s_pixelIndex) < unsigned(graphicLineEnd) else '0';
            s_textContent(2 downto 1) <= s_textContent(1 downto 0);
            s_textContent(0) <= s_requestPixel and (s_inTextScreen1 or s_inTextScreen2 or s_inTextScreen3)
                                when unsigned(s_pixelIndex) < unsigned(halfScreen) and
                                     unsigned(s_pixelIndex) >= unsigned(s_screenOffset) else '0';
        end if;
    end process syncAndDetectRegion;

    s_textScreen1Start <= s_screenOffset(9 downto 0);
    s_textScreen1Stop  <= std_logic_vector(unsigned(s_textScreen1Start) + unsigned(s_screenHeight(9 downto 0)));
    s_textScreen2Start <= std_logic_vector(resize(unsigned(s_textScreen1Stop) + resize(unsigned(s_screenBar), 11), 10));
    s_textScreen2Stop  <= std_logic_vector(unsigned(s_textScreen2Start) + unsigned(s_screenHeight(9 downto 0)));
    s_textScreen3Start <= std_logic_vector(resize(unsigned(s_textScreen2Stop) + resize(unsigned(s_screenBar), 11), 10));
    s_textScreen3Stop  <= std_logic_vector(unsigned(s_textScreen3Start) + unsigned(s_screenHeight(9 downto 0)));
    s_inTextScreen1 <= '1' when unsigned(s_lineIndex) >= unsigned(s_textScreen1Start) and
                                unsigned(s_lineIndex) <  unsigned(s_textScreen1Stop) else '0';
    s_inTextScreen2 <= nrOfScreens(1) when unsigned(s_lineIndex) >= unsigned(s_textScreen2Start) and
                                          unsigned(s_lineIndex) <  unsigned(s_textScreen2Stop) else '0';
    s_inTextScreen3 <= nrOfScreens(1) and nrOfScreens(0) when unsigned(s_lineIndex) >= unsigned(s_textScreen3Start) and
                                                           unsigned(s_lineIndex) <  unsigned(s_textScreen3Stop) else '0';

    syncScreenIndices : process (CLK_I)
    begin
        if rising_edge(CLK_I) then
            s_delayedNrOfScreensReg <= nrOfScreens;
            s_screen1LineIndexReg   <= s_screen1LineIndex;
            s_screen2LineIndexReg   <= s_screen2LineIndex;
            s_screen3LineIndexReg   <= s_screen3LineIndex;
        end if;
    end process syncScreenIndices;

    s_screen3LineIndex <= std_logic_vector(unsigned(s_lineIndex) - unsigned(s_textScreen3Start));
    s_screen2LineIndex <= std_logic_vector(unsigned(s_lineIndex) - unsigned(s_textScreen2Start));
    s_screen1LineIndex <= std_logic_vector(unsigned(s_lineIndex) - unsigned(s_textScreen1Start));
    s_modeChange <= '1' when s_delayedNrOfScreensReg /= nrOfScreens else '0';
    s_resetText <= RST_I or s_modeChange;

    -- here the screen controllers are defined
    textC1 : entity work.textController(rtl)
        generic map (defaultForeGroundColor => "1111111111100000",
                     defaultBackGroundColor => "0000000000011111",
                     customIntructionNr     => customInstructionId,
                     defaultSmallChars      => true)
        port map (
            clock     => CLK_I,
            pixelClock => pixelClockIn,
            reset     => s_resetText,
            nrOfScreens  => nrOfScreens,
            pixelIndex   => s_pixelIndex,
            lineIndex    => s_screen1LineIndexReg,
            screenOffset => s_screenOffset,
            screenBar    => s_screenBar,
            screenHeight => s_screenHeight,
            -- here we define the custom instruction interface
            ciN     => ci1N,
            ciDataA => ci1DataA,
            ciDataB => ci1DataB,
            ciStart  => ci1Start,
            ciDone   => ci1Done,
            ciResult => ci1Result,
            -- here we define the interface to the ram and screen controller
            ramWe            => s_text1RamWe,
            ramData          => s_text1RamData,
            ramAddress       => s_text1RamAddress,
            ramLookupAddress => s_text1RamLookupAddress,
            asciiBitSelector => s_text1BitSelector,
            asciiLineIndex   => s_text1LineIndex,
            foreGroundColor => s_text1ForeGroundColor,
            backGroundColor => s_text1BackGroundColor,
            cursorVisible   => s_text1CursorVisible
        );

    textC2 : entity work.textController(rtl)
        generic map (defaultForeGroundColor => "1111111111111111",
                     defaultBackGroundColor => "0000000000000000",
                     customIntructionNr     => customInstructionId,
                     defaultSmallChars      => true)
        port map (
            clock     => CLK_I,
            pixelClock => pixelClockIn,
            reset     => s_resetText,
            nrOfScreens  => nrOfScreens,
            pixelIndex   => s_pixelIndex,
            lineIndex    => s_screen2LineIndexReg,
            screenOffset => open,
            screenBar    => open,
            screenHeight => open,
            -- here we define the custom instruction interface
            ciN     => ci2N,
            ciDataA => ci2DataA,
            ciDataB => ci2DataB,
            ciStart  => ci2Start,
            ciDone   => ci2Done,
            ciResult => ci2Result,
            -- here we define the interface to the ram and screen controller
            ramWe            => s_text2RamWe,
            ramData          => s_text2RamData,
            ramAddress       => s_text2RamAddress,
            ramLookupAddress => s_text2RamLookupAddress,
            asciiBitSelector => s_text2BitSelector,
            asciiLineIndex   => s_text2LineIndex,
            foreGroundColor => s_text2ForeGroundColor,
            backGroundColor => s_text2BackGroundColor,
            cursorVisible   => s_text2CursorVisible
        );

    textC3 : entity work.textController(rtl)
        generic map (defaultForeGroundColor => "0000000000000000",
                     defaultBackGroundColor => "1111111111111111",
                     customIntructionNr     => customInstructionId,
                     defaultSmallChars      => true)
        port map (
            clock     => CLK_I,
            pixelClock => pixelClockIn,
            reset     => s_resetText,
            nrOfScreens  => nrOfScreens,
            pixelIndex   => s_pixelIndex,
            lineIndex    => s_screen3LineIndexReg,
            screenOffset => open,
            screenBar    => open,
            screenHeight => open,
            -- here we define the custom instruction interface
            ciN     => ci3N,
            ciDataA => ci3DataA,
            ciDataB => ci3DataB,
            ciStart  => ci3Start,
            ciDone   => ci3Done,
            ciResult => ci3Result,
            -- here we define the interface to the ram and screen controller
            ramWe            => s_text3RamWe,
            ramData          => s_text3RamData,
            ramAddress       => s_text3RamAddress,
            ramLookupAddress => s_text3RamLookupAddress,
            asciiBitSelector => s_text3BitSelector,
            asciiLineIndex   => s_text3LineIndex,
            foreGroundColor => s_text3ForeGroundColor,
            backGroundColor => s_text3BackGroundColor,
            cursorVisible   => s_text3CursorVisible
        );

    -- here the text buffers are defined
    s_ram1We <= s_text1RamWe when ?? nrOfScreens(1) else s_text1RamWe and not s_text1RamAddress(12);
    s_ram2LookupAddress <= s_text2RamLookupAddress(11 downto 0) when ?? nrOfScreens(1) else s_text1RamLookupAddress(11 downto 0);
    s_ram2WriteAddress  <= s_text2RamAddress(11 downto 0) when ?? nrOfScreens(1) else s_text1RamAddress(11 downto 0);
    s_ram2We   <= s_text2RamWe when ?? nrOfScreens(1) else s_text1RamWe and s_text1RamAddress(12);
    s_ram2Data <= s_text2RamData when ?? nrOfScreens(1) else s_text1RamData;

    syncBufferAccess : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_screen2Reg(2 downto 1)   <= s_screen2Reg(1 downto 0);
            s_screen2Reg(0)            <= s_inTextScreen2;
            s_screen3Reg(2 downto 1)   <= s_screen3Reg(1 downto 0);
            s_screen3Reg(0)            <= s_inTextScreen3;
            s_asciiSelector(1 downto 0) <= s_asciiSelector(0) & (s_text1RamLookupAddress(12) and not nrOfScreens(1));
            s_ram1LookupAddrReg <= s_text1RamLookupAddress(11 downto 0);
            s_ram2LookupAddrReg <= s_ram2LookupAddress;
            s_ram3LookupAddrReg <= s_text3RamLookupAddress(11 downto 0);
        end if;
    end process syncBufferAccess;

    asciiRam1 : entity work.dualPortRam4k(rtl) port map (
        address2 => s_ram1LookupAddrReg,
        clock2   => pixelClockIn,
        dataOut2 => s_asciiChar1,
        address1 => s_text1RamAddress(11 downto 0),
        clock1   => CLK_I,
        writeEnable => s_ram1We,
        dataIn1  => s_text1RamData
    );

    asciiRam2 : entity work.dualPortRam4k(rtl) port map (
        address2 => s_ram2LookupAddrReg,
        clock2   => pixelClockIn,
        dataOut2 => s_asciiChar2,
        address1 => s_ram2WriteAddress,
        clock1   => CLK_I,
        writeEnable => s_ram2We,
        dataIn1  => s_ram2Data
    );

    asciiRam3 : entity work.dualPortRam4k(rtl) port map (
        address2 => s_ram3LookupAddrReg,
        clock2   => pixelClockIn,
        dataOut2 => s_asciiChar3,
        address1 => s_text3RamAddress(11 downto 0),
        clock1   => CLK_I,
        writeEnable => s_text3RamWe,
        dataIn1  => s_text3RamData
    );

    -- lookup the bit pattern
    s_asciiChar <= s_asciiChar3(6 downto 0) when ?? s_screen3Reg(1) else
                   s_asciiChar2(6 downto 0) when s_screen2Reg(1) = '1' or s_asciiSelector(1) = '1' else
                   s_asciiChar1(6 downto 0);
    s_asciiLineIndex <= s_text3LineIndex when ?? s_screen3Reg(0) else
                        s_text2LineIndex when ?? s_screen2Reg(0) else s_text1LineIndex;
    s_aciiBitSelector <= s_text3BitSelector when ?? s_screen3Reg(0) else
                         s_text2BitSelector when ?? s_screen2Reg(0) else s_text1BitSelector;
    s_asciiBit <= s_asciiBits(to_integer(unsigned(s_aciiBitSelectorReg)));

    selectAsciiLine : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_asciiLineIndexReg  <= s_asciiLineIndex;
            s_aciiBitSelectorReg <= s_aciiBitSelector;
        end if;
    end process selectAsciiLine;

    asciiRom : entity work.charRom(rtl) port map (
        clock   => pixelClockIn,
        address => s_asciiChar & s_asciiLineIndexReg,
        data    => s_asciiBits
    );

    -- here the cursor related signals are defined
    cursorBlink : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_cursorBlinkCounterReg <= cursorBlinkReloadValue when RST_I = '1' or unsigned(s_cursorBlinkCounterReg) = 0
                                      else std_logic_vector(unsigned(s_cursorBlinkCounterReg) - 1);
            s_cursorOnReg <= '0' when ?? RST_I else
                             not s_cursorOnReg when unsigned(s_cursorBlinkCounterReg) = 0 else s_cursorOnReg;
            s_drawCursorReg(2 downto 1) <= s_drawCursorReg(1 downto 0);
            s_drawCursorReg(0) <= s_cursorOnReg and ((s_text1CursorVisible and s_inTextScreen1) or
                                                     (s_text2CursorVisible and s_inTextScreen2) or
                                                     (s_text3CursorVisible and s_inTextScreen3));
        end if;
    end process cursorBlink;

    -- here the text RGB colors are defined
    s_textOnColor <= s_text3ForeGroundColor when ?? s_screen3Reg(2) else
                     s_text2ForeGroundColor when ?? s_screen2Reg(2) else s_text1ForeGroundColor;
    s_textOffColor <= s_text3BackGroundColor when ?? s_screen3Reg(2) else
                      s_text2BackGroundColor when ?? s_screen2Reg(2) else s_text1BackGroundColor;
    s_textRed <= s_textOnColor(15 downto 11) when s_drawCursorReg(2) = '1' or s_asciiBit = '1'
                 else s_textOffColor(15 downto 11);
    s_textGreen <= s_textOnColor(10 downto 5) when s_drawCursorReg(2) = '1' or s_asciiBit = '1'
                   else s_textOffColor(10 downto 5);
    s_textBlue <= s_textOnColor(4 downto 0) when s_drawCursorReg(2) = '1' or s_asciiBit = '1'
                  else s_textOffColor(4 downto 0);

    -- here the graphics line buffer is defined
    s_readPixelCounterNext <= (others => '0') when ?? s_nextLine else
                              std_logic_vector(unsigned(s_readPixelCounterReg) + 1) when ?? s_isInGraphicRegion(0) else
                              s_readPixelCounterReg;
    s_dualPixelData <= s_dualPixelData1 when ?? s_writeIndex else s_dualPixelData2;
    s_grayPixel <= s_selectedGrayData(7 downto 3) & s_selectedGrayData(7 downto 2) & s_selectedGrayData(7 downto 3);
    s_pixelData <= s_grayPixel when ?? s_grayscale else
                   s_dualPixelData(31 downto 16) when ?? s_selectReg else s_dualPixelData(15 downto 0);
    s_pixelReadAddress <= '0' & s_readPixelCounterReg(9 downto 2)
                          when (s_dualPixel = '1' and s_grayscale = '0') or (s_dualPixel = '0' and s_grayscale = '1') else
                          "00" & s_readPixelCounterReg(9 downto 3) when ?? s_dualPixel else
                          s_readPixelCounterReg(9 downto 1);

    s_selectedGrayData <= s_dualPixelData(7 downto 0)   when s_graySelectReg = "00" else
                          s_dualPixelData(15 downto 8)  when s_graySelectReg = "01" else
                          s_dualPixelData(23 downto 16) when s_graySelectReg = "10" else
                          s_dualPixelData(31 downto 24);

    syncGraphicsPixels : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_pixelDataReg        <= s_pixelData;
            s_readPixelCounterReg <= s_readPixelCounterNext;
            s_selectReg           <= s_readPixelCounterReg(1) when ?? s_dualPixel else s_readPixelCounterReg(0);
            s_graySelectReg       <= s_readPixelCounterReg(2 downto 1) when ?? s_dualPixel else s_readPixelCounterReg(1 downto 0);
            s_nextGraphicLineReg  <= '0' when ?? RST_I else s_isInGraphicRegion(1) and not s_isInGraphicRegion(0);
        end if;
    end process syncGraphicsPixels;

    LineBuffer1 : entity work.dualPortRam2k(behave) port map (
        address1 => s_pixelWriteAddress,
        address2 => s_pixelReadAddress,
        clock1   => CLK_I,
        clock2   => pixelClockIn,
        writeEnable => s_pixelWe and not s_writeIndex,
        dataIn1  => s_pixelWriteData,
        dataOut2 => s_dualPixelData1
    );

    LineBuffer2 : entity work.dualPortRam2k(behave) port map (
        address1 => s_pixelWriteAddress,
        address2 => s_pixelReadAddress,
        clock1   => CLK_I,
        clock2   => pixelClockIn,
        writeEnable => s_pixelWe and s_writeIndex,
        dataIn1  => s_pixelWriteData,
        dataOut2 => s_dualPixelData2
    );

    syncNewScreen : entity work.synchroFlop(platformIndependant) port map (
        clockIn  => pixelClockIn,
        clockOut => CLK_I,
        reset    => RST_I,
        D        => s_newScreen,
        Q        => s_newScreenSlow
    );

    syncNewLine : entity work.synchroFlop(platformIndependant) port map (
        clockIn  => pixelClockIn,
        clockOut => CLK_I,
        reset    => RST_I,
        D        => s_nextGraphicLineReg,
        Q        => s_newLineSlow
    );

    graphics : entity work.graphicsController(rtl)
        generic map (DataBits    => DataBits,
                     AddrBits    => AddrBits,
                     BaseAddress => baseAddress)
        port map (
            CLK_I => CLK_I,
            RST_I => RST_I,
            graphicsWidth  => s_graphicsWidth,
            graphicsHeight => s_graphicsHeight,
            newScreen => s_newScreenSlow,
            newLine   => s_newLineSlow,
            bufferWe      => s_pixelWe,
            bufferAddress => s_pixelWriteAddress,
            bufferData    => s_pixelWriteData,
            writeIndex    => s_writeIndex,
            dualPixel     => s_dualPixel,
            grayscale     => s_grayscale,
            master_DAT_I  => master_DAT_I,
            master_DAT_O  => master_DAT_O,
            master_ACK_I  => master_ACK_I,
            master_ADDR_O => master_ADDR_O,
            master_CYC_O  => master_CYC_O,
            master_ERR_I  => master_ERR_I,
            master_SEL_O  => master_SEL_O,
            master_STB_O  => master_STB_O,
            master_WE_O   => master_WE_O,
            master_CTI_O  => master_CTI_O,
            master_BTE_O  => master_BTE_O,
            slave_DAT_I  => slave_DAT_I,
            slave_DAT_O  => slave_DAT_O,
            slave_ACK_O  => slave_ACK_O,
            slave_ADDR_I => slave_ADDR_I,
            slave_CYC_I  => slave_CYC_I,
            slave_ERR_O  => slave_ERR_O,
            slave_SEL_I  => slave_SEL_I,
            slave_STB_I  => slave_STB_I,
            slave_WE_I   => slave_WE_I,
            slave_CTI_I  => slave_CTI_I
        );

    -- finally we build up the screen
    buildScreen : process (pixelClockIn)
    begin
        if rising_edge(pixelClockIn) then
            s_greenPixel <= "001111" when s_textContent(2) = '0' and s_isInGraphicRegion(2) = '0' else
                            s_textGreen when ?? s_textContent(2) else s_pixelDataReg(10 downto 5);
            s_BluePixel <= "00111" when s_textContent(2) = '0' and s_isInGraphicRegion(2) = '0' else
                           s_textBlue when ?? s_textContent(2) else s_pixelDataReg(4 downto 0);
            s_redPixel <= "00111" when s_textContent(2) = '0' and s_isInGraphicRegion(2) = '0' else
                          s_textRed when ?? s_textContent(2) else s_pixelDataReg(15 downto 11);
        end if;
    end process buildScreen;

end architecture;
