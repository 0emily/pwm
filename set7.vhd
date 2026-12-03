
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity SerialDivider is
    port (
        clk          : in  std_logic;
        nCalculate   : in  std_logic;
        Divisor      : in  std_logic;
        KeypadRdy    : in  std_logic;
        Keypad       : in  std_logic_vector(3 downto 0);
        HexDigit     : out std_logic_vector(3 downto 0);
        DecoderEn    : out std_logic;
        DecoderBits  : out std_logic_vector(3 downto 0)
    );
end SerialDivider;

architecture DividerOperation of SerialDivider is

    -- Keypad signals
    signal HaveKey    : std_logic := '0';
    signal KeypadRdyS : std_logic_vector(2 downto 0) := "000";

    -- LED multiplexing signals
    signal MuxCntr    : unsigned(9 downto 0) := (others => '0');
    signal DigitClkEn : std_logic;
    signal CalcInEn   : std_logic;

    signal CurDigit : std_logic_vector(3 downto 0) := "0011";

    -- Shift register operation
    signal ShiftOp : std_logic_vector(1 downto 0);

    constant ShiftOpHOLD  : std_logic_vector(1 downto 0) := "00";
    constant ShiftOpCALC  : std_logic_vector(1 downto 0) := "01";
    constant ShiftOpKEYIN : std_logic_vector(1 downto 0) := "10";
    constant ShiftOpSHIFT : std_logic_vector(1 downto 0) := "11";

    -- 12 stored hexadecimal digits
    signal DigitBits : std_logic_vector(47 downto 0) := (others => '0');

    -- Divider signals
    signal CalcResultBit : std_logic;
    signal QStrobe       : std_logic := '0'; --QuotientReady

    -- Non-restoring division
    signal total_cycles : unsigned(4 downto 0) := (others => '0'); --divcyclectr

    signal A : std_logic_vector(16 downto 0) := (others => '0');
    signal Q : std_logic_vector(15 downto 0); -- tempQuotient

    signal Carry : std_logic := '0'; --CarryIn

    signal internal_Clk_cycles : unsigned(4 downto 0); -- bitctr

    signal AddFlag : std_logic; --currentlyAdding
    signal Bbit    : std_logic; --divisorMSB
    signal Cout    : std_logic; --CarryOut

begin
    -- ################ BELOW THIS: FROM ADD SUB #################
    ------------------------------------------------------------
    -- KEYPAD EDGE DETECTION
    ------------------------------------------------------------

    process(clk)
    begin
        if rising_edge(clk) then

            KeypadRdyS <= KeypadRdyS(1 downto 0) & KeypadRdy;

            if std_match(KeypadRdyS, "01-") then

                HaveKey <= '1';

            elsif ((DigitClkEn = '1') and
                   (CurDigit = "0011") and
                   (Divisor = '0')) then

                HaveKey <= '0';

            elsif ((DigitClkEn = '1') and
                   (CurDigit = "0111") and
                   (Divisor = '1')) then

                HaveKey <= '0';

            end if;

        end if;
    end process;


    ------------------------------------------------------------
    -- MULTIPLEX COUNTER
    ------------------------------------------------------------

    process(clk)
    begin
        if rising_edge(clk) then
            MuxCntr <= MuxCntr + 1;
        end if;
    end process;


    DigitClkEn <= '1' when MuxCntr = "1111111111" else '0';

    CalcInEn <= '1' when
        std_match(MuxCntr, "11111----0")
        else '0';


    ------------------------------------------------------------
    -- CURRENT DISPLAY DIGIT
    ------------------------------------------------------------

    process(clk)
    begin
        if rising_edge(clk) then

            if DigitClkEn = '1' then

                CurDigit(0) <= not CurDigit(0);

                CurDigit(1) <= CurDigit(1) xor not CurDigit(0);

                if std_match(CurDigit, "0-00") then
                    CurDigit(2) <= not CurDigit(2);
                end if;

                if std_match(CurDigit, "-100") or
                   std_match(CurDigit, "1-00") then

                    CurDigit(3) <= not CurDigit(3);

                end if;

            end if;

        end if;
    end process;

    ------------------------------------------------------------
    -- SHIFT REGISTER CONTROL
    ------------------------------------------------------------

    ShiftOp <= ShiftOpSHIFT when DigitClkEn = '1' else

               ShiftOpKEYIN when
               ((CalcInEn = '1') and
                (nCalculate = '1') and
                (HaveKey = '1') and
                std_match(MuxCntr, "-----1011-") and
                (((CurDigit = "0011") and (Divisor = '0')) or
                 ((CurDigit = "0111") and (Divisor = '1'))))
               else

               ShiftOpCALC when QStrobe = '1' else

               ShiftOpHOLD;


    ------------------------------------------------------------
    -- 48-BIT SHIFT REGISTER
    ------------------------------------------------------------

    process(clk)
    begin
        if rising_edge(clk) then

            case ShiftOp is

                when ShiftOpHOLD =>
                    DigitBits <= DigitBits;

                when ShiftOpCALC =>
                    DigitBits <= DigitBits(46 downto 32) &
                                 CalcResultBit &
                                 DigitBits(31 downto 0);

                when ShiftOpKEYIN =>
                    DigitBits <= DigitBits(47 downto 16) &
                                 DigitBits(11 downto 0) &
                                 Keypad;

                when ShiftOpSHIFT =>
                    DigitBits <= DigitBits(3 downto 0) &
                                 DigitBits(47 downto 4);

                when others =>
                    DigitBits <= DigitBits(3 downto 0) &
                                 DigitBits(47 downto 4);

            end case;

        end if;
    end process;

    -- ################ ABOVE THIS: FROM ADD SUB #################

    ------------------------------------------------------------
    -- SHARED SERIAL ADDER / SUBTRACTOR
    ------------------------------------------------------------

    -- Select divisor bit directly from DigitBits.
    -- Counter 16 selects bit 16.
    -- Counter 1 selects bit 31.

    Bbit <= DigitBits(32 - to_integer(internal_Clk_cycles))
            xor (not AddFlag);


    -- Full adder carry output

    Cout <= (A(0) and Bbit) or
            (Bbit and Carry) or
            (A(0) and Carry);


    -- NON-RESTORING DIVISION
    process(clk)
    begin

        if rising_edge(clk) then

            QStrobe <= '0';

            if nCalculate = '0' and
               CurDigit = "0011" and
               MuxCntr = 0 then

                -- Load dividend and divisor operation state.
                -- Divisor remains in DigitBits(31 downto 16).

                A <= "0000000000000000" & DigitBits(15);

                Q <= DigitBits(14 downto 0) & "0";

                -- Start with subtraction
                AddFlag <= '0';
                Carry <= '1';

                total_cycles <= to_unsigned(16, 5);

                internal_Clk_cycles <= to_unsigned(16, 5);


            elsif total_cycles /= 0 then

            -- add/sub

                if internal_Clk_cycles /= 0 then

                    -- Shared serial full adder

                    A(15 downto 0) <=
                        (A(0) xor Bbit xor Carry) &
                        A(15 downto 1);


                    -- Update carry

                    Carry <= Cout;

                    -- Calculate sign bit on final serial cycle.
                    -- Divisor is unsigned, so its sign bit is 0.

                    if internal_Clk_cycles = 1 then

                        A(16) <= A(16) xor
                                 (not AddFlag) xor Cout;

                    end if;

                    -- Next serial bit

                    internal_Clk_cycles <=
                        internal_Clk_cycles - 1;


                -- end

                else

                    -- Select next operation using sign bit

                    AddFlag <= A(16);

                    -- Generate quotient bit

                    CalcResultBit <= not A(16);

                    QStrobe <= '1';

                    -- Initialize carry:
                    -- 1 for subtraction
                    -- 0 for addition

                    Carry <= not A(16);

                    -- Shift accumulator and quotient

                    A(16 downto 0) <= A(15 downto 0) & Q(15);

                    Q(15 downto 0) <=
                        Q(14 downto 0) & (not A(16));

                    -- Decrease number of division cycles

                    total_cycles <= total_cycles - 1;

                    -- Start next 16-bit serial operation

                    internal_Clk_cycles <= to_unsigned(16, 5);

                end if;

            end if;

        end if;

    end process;

    HexDigit <= DigitBits(3 downto 0);

    DecoderBits <= CurDigit;

    DecoderEn <= '1';

end DividerOperation;

