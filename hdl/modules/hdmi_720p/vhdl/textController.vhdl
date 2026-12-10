library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity textController is
    generic (
        defaultForeGroundColor : std_logic_vector(15 downto 0) := x"FFFF";
        defaultBackGroundColor : std_logic_vector(15 downto 0) := x"0000";
        customIntructionNr     : std_logic_vector(6 downto 0) := "0000000";
        defaultSmallChars      : boolean := true
    );
    port (
        clock      : in std_logic;
        pixelClock : in std_logic;
        reset      : in std_logic;
        nrOfScreens  : in std_logic_vector(1 downto 0);
        pixelIndex   : in std_logic_vector(10 downto 0);
        lineIndex    : in std_logic_vector(9 downto 0);
        screenOffset : out std_logic_vector(10 downto 0);
        screenBar    : out std_logic_vector(10 downto 0);
        screenHeight : out std_logic_vector(10 downto 0);
        -- here we define the custom instruction interface
        ciN     : in std_logic_vector(6 downto 0);
        ciDataA : in std_logic_vector(31 downto 0);
        ciDataB : in std_logic_vector(31 downto 0);
        ciStart  : in std_logic;
        ciDone   : out std_logic;
        ciResult : out std_logic_vector(31 downto 0);
        -- here we define the interface to the ram and screen controller
        ramWe            : out std_logic;
        ramData          : out std_logic_vector(7 downto 0);
        ramAddress       : out std_logic_vector(12 downto 0);
        ramLookupAddress : out std_logic_vector(12 downto 0);
        asciiBitSelector : out std_logic_vector(2 downto 0);
        asciiLineIndex   : out std_logic_vector(2 downto 0);
        foreGroundColor : out std_logic_vector(15 downto 0);
        backGroundColor : out std_logic_vector(15 downto 0);
        cursorVisible   : out std_logic
    );
end entity;

--
-- This is the text controller that supports following resolutions:
--
-- nrOfScreens  SmallChars   nrOfCharsPerLine  nrOfLines   CharResolution:
--     0/1          0             40              45         16x16
--     0/1          1             80              90          8x8
--     2            0             40              22         16x16
--     2            1             80              44          8x8
--     3            0             40              14         16x16
--     3            1             80              29          8x8
--
-- For the custom Intruction Interface:
--
-- DataA[3..0]  DataB                 DataC               Remark:
--   0000       ForeGroundColor       --                  Write new Color on 16Bits RGB565
--   1000       --                    ForeGroundColor     Read current Color on 16 bits RGB565
--   0001       BackGoundColor        --                  Write new Color on 16Bits RGB565
--   1001       --                    BackGoundColor      Read current Color on 16 bits RGB565
--   0010       Char ASCII            --                  Write a character (7 bits) at the
--                                                        current cursor position
--   0011       --                    --                  Clear Screen
--   0100       bit0:SmallChars       --                  Set the smallChars parameter (changing
--                                                        this value will force a clear screen)
--   0101       bit0:CursorVisible    --                  Enable or disable the visible cursor
--   0110       bit1-0 TextCorrection --                  Set the text correction for Televisions
--                                                        (0-3 Chars/lines)
--   1110       --                    TextCorrection      Read the text correction for
--                                                        Televisions (0-3 Chars/lines)
--   1111       --                    Screen Info         Read bits[31:16] the number of lines
--                                                        and bits[15:0] number of characters
--                                                        each line
--  others                                                No function
--
architecture rtl of textController is

    signal s_busy                          : std_logic;
    -- here the custom instruction interface is defined
    signal s_foreGroundColorReg, s_backGroundColorReg : std_logic_vector(15 downto 0);
    signal s_TextCorrectionReg             : std_logic_vector(1 downto 0);
    signal s_delayedCharToBeWrittenReg     : std_logic_vector(6 downto 0);
    signal s_cursorVisibleReg              : std_logic;
    signal s_delayWeCharReg                : std_logic;
    signal s_smallCharsReg                 : std_logic;

    signal s_isMyCustomInstruction : std_logic;
    signal s_weForeGroudColor      : std_logic;
    signal s_weBackGroudColor      : std_logic;
    signal s_weSmallChars          : std_logic;
    signal s_SmallCharsChanged     : std_logic;
    signal s_weTextCorrection      : std_logic;
    signal s_textCorrectionChanged : std_logic;
    signal s_clearScreen           : std_logic;
    signal s_weCursor              : std_logic;
    signal s_delayWeChar           : std_logic;
    signal s_delayWeCharTaken      : std_logic;
    signal s_weChar                : std_logic;
    signal s_nextLine              : std_logic;

    -- here we define the screen parameters
    signal s_maxLines          : std_logic_vector(6 downto 0);
    signal s_maxCharsPerLine   : std_logic_vector(6 downto 0);
    signal s_lineSelect        : std_logic_vector(2 downto 0);

    -- here the output is defined
    signal s_ciResult : std_logic_vector(31 downto 0);

    -- here the clear screen is handeled
    signal s_clearScreenCounterReg : std_logic_vector(13 downto 0);

    -- here the line cleaning is handeled
    signal s_clearLineCounterReg : std_logic_vector(7 downto 0);
    signal s_clearLine           : std_logic;

    -- here we define the cursor
    signal s_cursorXPos, s_cursorYPos : std_logic_vector(6 downto 0);
    signal s_screenOffsetReg          : std_logic_vector(12 downto 0);
    signal s_isOnCursorXPos           : std_logic;
    signal s_isOnCursorYPos           : std_logic;

    -- here the ram interface is defined
    signal s_asciiBitIndex  : std_logic_vector(2 downto 0);
    signal s_yposOffset     : std_logic_vector(12 downto 0);
    signal s_lookupOffset1  : std_logic_vector(12 downto 0);
    signal s_lookupOffset2  : std_logic_vector(12 downto 0);

begin

    foreGroundColor <= s_foreGroundColorReg;
    backGroundColor <= s_backGroundColorReg;

    screenParams : process (clock)
    begin
        if rising_edge(clock) then
            screenOffset <= (5 downto 0 => '0') & s_TextCorrectionReg & "000";
            screenBar <= std_logic_vector(to_unsigned(12, 11)) when nrOfScreens = "11" else
                         std_logic_vector(to_unsigned(16, 11));
            screenHeight <= '0' & s_maxLines & "000" when ?? s_smallCharsReg else
                            s_maxLines & "0000";
        end if;
    end process screenParams;

    s_isMyCustomInstruction <= ciStart when ciN = customIntructionNr else '0';
    s_weForeGroudColor <= s_isMyCustomInstruction when ciDataA(3 downto 0) = x"0" else '0';
    s_weBackGroudColor <= s_isMyCustomInstruction when ciDataA(3 downto 0) = x"1" else '0';
    s_weSmallChars     <= s_isMyCustomInstruction when ciDataA(3 downto 0) = x"4" else '0';
    s_weCursor         <= s_isMyCustomInstruction when ciDataA(3 downto 0) = x"5" else '0';
    s_weTextCorrection <= s_isMyCustomInstruction when ciDataA(3 downto 0) = x"6" else '0';
    s_SmallCharsChanged <= '1' when s_weSmallChars = '1' and ciDataB(0) /= s_smallCharsReg else '0';
    s_textCorrectionChanged <= '1' when s_weTextCorrection = '1' and
                                       ciDataB(1 downto 0) /= s_TextCorrectionReg else '0';
    s_clearScreen <= '1' when reset = '1' or
                             (ciDataA(3 downto 0) = x"3" and s_isMyCustomInstruction = '1') or
                             s_SmallCharsChanged = '1' or s_textCorrectionChanged = '1' else '0';
    s_delayWeChar <= s_busy and not s_delayWeCharReg when
        ciDataA(3 downto 0) = x"2" and s_isMyCustomInstruction = '1' else '0';
    s_delayWeCharTaken <= s_delayWeCharReg and not s_busy;
    s_weChar <= '1' when (ciDataA(3 downto 0) = x"2" and s_isMyCustomInstruction = '1' and
                          s_busy = '0' and ciDataB(6 downto 0) /= "0001010") or
                         (s_delayWeCharTaken = '1' and s_busy = '0' and
                          s_delayedCharToBeWrittenReg /= "0001010") else '0';
    s_nextLine <= '1' when (ciDataA(3 downto 0) = x"2" and s_isMyCustomInstruction = '1' and
                            ciDataB(6 downto 0) = "0001010" and s_busy = '0') or
                           (s_delayWeCharTaken = '1' and s_delayedCharToBeWrittenReg = "0001010" and
                            s_busy = '0') else '0';

    colorRegs : process (clock)
    begin
        if rising_edge(clock) then
            s_foreGroundColorReg <= defaultForeGroundColor when ?? reset else
                                    ciDataB(15 downto 0) when ?? s_weForeGroudColor else s_foreGroundColorReg;
            s_backGroundColorReg <= defaultBackGroundColor when ?? reset else
                                    ciDataB(15 downto 0) when ?? s_weBackGroudColor else s_backGroundColorReg;
            if ?? reset then
                s_smallCharsReg <= '1' when defaultSmallChars else '0';
            elsif ?? s_weSmallChars then
                s_smallCharsReg <= ciDataB(0);
            else
                s_smallCharsReg <= s_smallCharsReg;
            end if;
            s_cursorVisibleReg <= '1' when ?? reset else
                                  ciDataB(0) when ?? s_weCursor else s_cursorVisibleReg;
            s_delayWeCharReg <= '0' when reset = '1' or s_delayWeCharTaken = '1' else
                                s_delayWeCharReg or s_delayWeChar;
            s_delayedCharToBeWrittenReg <= ciDataB(6 downto 0) when ?? s_delayWeCharReg else
                                           s_delayedCharToBeWrittenReg;
            s_TextCorrectionReg <= "11" when ?? reset else
                                   ciDataB(1 downto 0) when ?? s_weTextCorrection else s_TextCorrectionReg;
        end if;
    end process colorRegs;

    -- here we define the screen parameters
    s_lineSelect <= nrOfScreens & s_smallCharsReg;
    s_maxCharsPerLine <= std_logic_vector(to_unsigned(80 - to_integer(unsigned(s_TextCorrectionReg)), 7)) when
                             ?? s_smallCharsReg else
                         std_logic_vector(to_unsigned(40 - to_integer(unsigned(s_TextCorrectionReg)), 7));

    computeMaxLines : process (s_lineSelect, s_TextCorrectionReg)
    begin
        case s_lineSelect is
            when "000" | "010" =>
                s_maxLines <= std_logic_vector(to_unsigned(45 - 4 * to_integer(unsigned(s_TextCorrectionReg)), 7));
            when "001" | "011" =>
                s_maxLines <= std_logic_vector(to_unsigned(90 - 2 * to_integer(unsigned(s_TextCorrectionReg)), 7));
            when "100" =>
                s_maxLines <= std_logic_vector(to_unsigned(22 - 2 * to_integer(unsigned(s_TextCorrectionReg)), 7));
            when "101" =>
                s_maxLines <= std_logic_vector(to_unsigned(44 - to_integer(unsigned(s_TextCorrectionReg)), 7));
            when "110" =>
                s_maxLines <= std_logic_vector(to_unsigned(14 - 2 * to_integer(unsigned(s_TextCorrectionReg)), 7));
            when others =>
                s_maxLines <= std_logic_vector(to_unsigned(29 - to_integer(unsigned(s_TextCorrectionReg)), 7));
        end case;
    end process computeMaxLines;

    -- here the output is defined
    ciResult <= s_ciResult when s_isMyCustomInstruction = '1' and ciDataA(3) = '1' else (others => '0');

    computeCiResult : process (ciDataA, s_foreGroundColorReg, s_backGroundColorReg,
                               s_smallCharsReg, s_cursorVisibleReg, s_TextCorrectionReg,
                               s_maxLines, s_maxCharsPerLine)
    begin
        case ciDataA(2 downto 0) is
            when "000" => s_ciResult <= x"0000" & s_foreGroundColorReg;
            when "001" => s_ciResult <= x"0000" & s_backGroundColorReg;
            when "100" => s_ciResult <= (31 downto 1 => '0') & s_smallCharsReg;
            when "101" => s_ciResult <= (31 downto 1 => '0') & s_cursorVisibleReg;
            when "110" => s_ciResult <= (31 downto 2 => '0') & s_TextCorrectionReg;
            when "111" => s_ciResult <= "00" & x"00" & s_maxLines & x"00" & s_maxCharsPerLine;
            when others => s_ciResult <= (others => '0');
        end case;
    end process computeCiResult;

    -- here the clear screen is handeled
    clearScreen : process (clock)
    begin
        if rising_edge(clock) then
            s_clearScreenCounterReg <= (others => '0') when ?? s_clearScreen else
                std_logic_vector(unsigned(s_clearScreenCounterReg) + 1) when
                    s_clearScreenCounterReg(13) = '0' else s_clearScreenCounterReg;
        end if;
    end process clearScreen;

    -- here the line cleaning is handeled
    clearLineCounter : process (clock)
    begin
        if rising_edge(clock) then
            s_clearLineCounterReg <= x"FF" when ?? reset else
                (others => '0') when ?? s_clearLine else
                std_logic_vector(unsigned(s_clearLineCounterReg) + 1) when
                    s_clearLineCounterReg(7) = '0' else s_clearLineCounterReg;
        end if;
    end process clearLineCounter;

    -- here the busy signal is defined, and the done for the ci-interface
    s_busy <= not (s_clearScreenCounterReg(13) and s_clearLineCounterReg(7));
    ciDone <= s_isMyCustomInstruction when s_delayWeChar = '0' and s_delayWeCharReg = '0' else
              s_delayWeCharTaken;

    -- here we define the cursor
    s_isOnCursorXPos <= '1' when
            (s_smallCharsReg = '1' and unsigned(pixelIndex(10 downto 3)) -
                 resize(unsigned(s_TextCorrectionReg), 8) = resize(unsigned(s_cursorXPos), 8)) or
            (s_smallCharsReg = '0' and unsigned(pixelIndex(10 downto 4)) -
                 resize(unsigned(s_TextCorrectionReg), 7) = unsigned(s_cursorXPos))
        else '0';
    s_isOnCursorYPos <= '1' when (s_smallCharsReg = '1' and lineIndex = s_cursorYPos & "111") or
                                 (s_smallCharsReg = '0' and lineIndex(9 downto 1) =
                                      s_cursorYPos(5 downto 0) & "111") else '0';

    cursorVisible <= s_isOnCursorXPos and s_isOnCursorYPos and s_cursorVisibleReg;

    cursor : process (clock)
    begin
        if rising_edge(clock) then
            if ?? s_clearScreen then
                s_cursorXPos <= (others => '0');
                s_cursorYPos <= (others => '0');
                s_screenOffsetReg <= (others => '0');
                s_clearLine <= '0';
            elsif ?? s_nextLine then
                s_cursorXPos <= (others => '0');
                if unsigned(s_cursorYPos) = unsigned(s_maxLines) - 1 then
                    s_screenOffsetReg <= std_logic_vector(unsigned(s_screenOffsetReg) +
                                                          resize(unsigned(s_maxCharsPerLine), 13));
                    s_clearLine <= '1';
                else
                    s_cursorYPos <= std_logic_vector(unsigned(s_cursorYPos) + 1);
                    s_clearLine <= '0';
                end if;
            elsif ?? s_weChar then
                if unsigned(s_cursorXPos) = unsigned(s_maxCharsPerLine) - 1 then
                    s_cursorXPos <= (others => '0');
                    if unsigned(s_cursorYPos) = unsigned(s_maxLines) - 1 then
                        s_screenOffsetReg <= std_logic_vector(unsigned(s_screenOffsetReg) +
                                                              resize(unsigned(s_maxCharsPerLine), 13));
                        s_clearLine <= '1';
                    else
                        s_clearLine <= '0';
                        s_cursorYPos <= std_logic_vector(unsigned(s_cursorYPos) + 1);
                    end if;
                else
                    s_cursorXPos <= std_logic_vector(unsigned(s_cursorXPos) + 1);
                    s_clearLine <= '0';
                end if;
            else
                s_clearLine <= '0';
            end if;
        end if;
    end process cursor;

    -- here the ram interface is defined
    s_yposOffset <= std_logic_vector(resize(resize(unsigned(s_cursorYPos), 13) *
                                            resize(unsigned(s_maxCharsPerLine), 13), 13));
    s_lookupOffset1 <= std_logic_vector(resize(resize(unsigned(lineIndex(9 downto 3)), 13) *
                                                resize(unsigned(s_maxCharsPerLine), 13), 13)) when
                           ?? s_smallCharsReg else
                       std_logic_vector(resize(resize(unsigned(lineIndex(9 downto 4)), 13) *
                                                resize(unsigned(s_maxCharsPerLine), 13), 13));
    s_lookupOffset2 <= std_logic_vector(resize(unsigned(pixelIndex(9 downto 3)), 13) -
                                        resize(unsigned(s_TextCorrectionReg), 13)) when
                           ?? s_smallCharsReg else
                       std_logic_vector(resize(unsigned(pixelIndex(9 downto 4)), 13) -
                                        resize(unsigned(s_TextCorrectionReg), 13));

    ramWe <= s_busy or s_weChar;
    ramData <= x"20" when ?? s_busy else
               '0' & s_delayedCharToBeWrittenReg when ?? s_delayWeCharReg else
               '0' & ciDataB(6 downto 0);
    ramAddress <= s_clearScreenCounterReg(12 downto 0) when s_clearScreenCounterReg(13) = '0' else
                  std_logic_vector(unsigned(s_screenOffsetReg) + unsigned(s_yposOffset) +
                      resize(unsigned(s_clearLineCounterReg(6 downto 0)), 13)) when
                      s_clearLineCounterReg(7) = '0' else
                  std_logic_vector(unsigned(s_screenOffsetReg) + unsigned(s_yposOffset) +
                      resize(unsigned(s_cursorXPos), 13));
    ramLookupAddress <= std_logic_vector(unsigned(s_screenOffsetReg) + unsigned(s_lookupOffset1) +
                                         unsigned(s_lookupOffset2));

    pixelDomain : process (pixelClock)
    begin
        if rising_edge(pixelClock) then
            s_asciiBitIndex <= std_logic_vector(to_unsigned(7, 3) - unsigned(pixelIndex(2 downto 0))) when
                                   ?? s_smallCharsReg else
                               std_logic_vector(to_unsigned(7, 3) - unsigned(pixelIndex(3 downto 1)));
            asciiBitSelector <= s_asciiBitIndex;
            asciiLineIndex <= lineIndex(2 downto 0) when ?? s_smallCharsReg else lineIndex(3 downto 1);
        end if;
    end process pixelDomain;

end architecture;
