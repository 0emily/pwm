-- libraries
library  ieee;
use  ieee.std_logic_1164.all;
use  ieee.numeric_std.all;



--
--  Divider16 entity declaration
--
--  16-bit unsigned serial divider using a nonrestoring algorithm.
--
--  The entity takes input from the keypad and displays it on the 7-segment
--  LEDs.  The Divisor switch selects which value the keypad is entering
--  (0 = dividend, 1 = divisor).  Each new hex digit is shifted into the
--  low end of the selected value (so only the last 4 hex digits entered
--  are kept).  When the calculate button is pressed (and held for at least
--  one display refresh, about 13 ms) the quotient dividend / divisor is
--  computed and displayed.  Dividing by 0 gives the quotient FFFF.
--
--  The display shows (left to right):
--
--      digits 0-3     dividend   (4 hex digits)
--      digits 4-7     divisor    (4 hex digits)
--      digits 8-11    quotient   (4 hex digits)
--
--  Inputs:
--     nReset                  - active low reset signal (for testing only)
--                               tied high in hardware
--     nCalculate              - calculate the quotient (active low)
--     Divisor                 - input the divisor (not the dividend)
--     KeypadRdy               - there is a key available
--     Keypad(3 downto 0)      - keypad input
--     CLK                     - the clock (1 MHz)
--
--  Outputs:
--     HexDigit(3 downto 0)    - hex digit to display (to segment decoder)
--     DecoderEn               - enable for the 4:12 digit decoder
--     DecoderBits(3 downto 0) - digit to display (to 4:12 decoder)
--
--
--  Algorithm (nonrestoring division, N = 16)
--
--     R = 0                                (17-bit two's complement)
--     Q = dividend
--     repeat N times
--         shift (R:Q) left one bit            (R = 2R + MSB of dividend)
--         if R (before the shift) >= 0  then  R = R - Divisor
--                                       else  R = R + Divisor
--         quotient bit = 1 if the new R >= 0, else 0
--
--  The quotient bits produced this way are already correct (no correction
--  of the quotient is needed), only the remainder would need a final
--  "add the divisor back if R < 0" step - and the remainder is not
--  displayed, so that step is omitted.
--
--  R only needs 17 bits: after every iteration -Divisor <= R < Divisor.
--  The value 2R + bit can overflow 17 bits, but the add/subtract result
--  always fits, so doing the arithmetic modulo 2^17 gives the right answer
--  (and the sign of R is never examined before the add/subtract is done).
--
--  The add/subtract is done one bit at a time (bit-serial, LSB first) with
--  a single full adder, as in AddSub16.  Each quotient bit takes 17 clocks
--  for the 17 bits of R.  The dividend is rotated left by one bit each
--  iteration (so after 16 iterations it is back where it started) and the
--  new quotient bit is shifted into the quotient field, so the dividend
--  and divisor are still there (and displayed) after the division.
--
--
--  Shift register / display organization (same idea as AddSub16)
--
--     DigitBits(15 downto 0)    dividend
--     DigitBits(31 downto 16)   divisor
--     DigitBits(47 downto 32)   quotient
--
--  The 48 bits are rotated one nibble every 1024 clocks to multiplex the
--  display.  Digits are displayed in the order 3, 2, 1, 0, 7, 6, 5, 4,
--  11, 10, 9, 8.  While digit 3 is being displayed the register is
--  "aligned" (dividend in bits 15-0) and that is the only time the
--  division is done:  it takes 16 * 32 = 512 clocks (of the 1024 clocks
--  in the digit period).  Within each 32-clock quotient-bit slot (the slot
--  is MuxCntr(9 downto 5), the position in the slot is MuxCntr(4 downto 0)):
--
--     position 0       SETUP  - load RDelay with the next dividend bit,
--                               rotate the dividend left, initialize the
--                               carry and add/subtract flags from the
--                               sign of R
--     positions 1-16   STEP   - serial add/subtract of bits 0-15, the
--                               divisor rotates right one bit per step
--     position 17      SIGN   - serial add/subtract of bit 16 (the sign,
--                               the divisor's bit 16 is 0), shifts the new
--                               quotient bit into the quotient
--     positions 18-31  idle
--
--  While the division is running the low nibble of the register is
--  changing, so digit 3 shows garbage for that one refresh of the display
--  (it is correct again by the end of the digit period).
--


entity  Divider16  is

    port (
        nReset       :  in   std_logic;
        nCalculate   :  in   std_logic;
        Divisor      :  in   std_logic;
        KeypadRdy    :  in   std_logic;
        Keypad       :  in   std_logic_vector(3 downto 0);
        HexDigit     :  out  std_logic_vector(3 downto 0);
        DecoderEn    :  out  std_logic;
        DecoderBits  :  out  std_logic_vector(3 downto 0);
        CLK          :  in   std_logic
    );

end  Divider16;


--
--  Divider16 architecture
--

architecture  nonrestoring  of  Divider16  is

    -- keypad signals
    signal  HaveKey     :  std_logic := '0';    -- have a key from the keypad
    signal  KeypadRdyS  :  std_logic_vector(2 downto 0) := "000";
                                                -- keypad ready synchronization
    signal  KeyInEn     :  std_logic;           -- shift the key into the value

    -- LED multiplexing signals
    signal  MuxCntr  :  unsigned(9 downto 0) := (others => '0');
                                                -- multiplex counter (to
                                                --    divide 1 MHz to 1 KHz)
    signal  DigitClkEn  :  std_logic;           -- enable for the digit clock
    signal  CurDigit  :  std_logic_vector(3 downto 0); -- current mux digit

    --  signals to select shift register operation
    --     ShiftOp = 0  ==>  hold
    --     ShiftOp = 1  ==>  display shift (rotate right one nibble)
    --     ShiftOp = 2  ==>  keypad input shift
    --     ShiftOp = 3  ==>  divide setup (start of a quotient bit)
    --     ShiftOp = 4  ==>  divide step  (serial add/subtract, bits 0-15)
    --     ShiftOp = 5  ==>  divide sign  (serial add/subtract, bit 16)
    signal    ShiftOp       :  std_logic_vector(2 downto 0);
    constant  ShiftOpHOLD   :  std_logic_vector(2 downto 0) := "000";
    constant  ShiftOpSHIFT  :  std_logic_vector(2 downto 0) := "001";
    constant  ShiftOpKEYIN  :  std_logic_vector(2 downto 0) := "010";
    constant  ShiftOpSETUP  :  std_logic_vector(2 downto 0) := "011";
    constant  ShiftOpSTEP   :  std_logic_vector(2 downto 0) := "100";
    constant  ShiftOpSIGN   :  std_logic_vector(2 downto 0) := "101";

    --  12 stored hex digits (48 bits) in a shift register
    signal  DigitBits  :  std_logic_vector(47 downto 0) := (others => '0');

    --  division control signals
    signal  nCalcS       :  std_logic := '1';   -- synchronized nCalculate
    signal  Calculating  :  std_logic := '0';   -- dividing during this digit
    signal  CalcSlot     :  std_logic;          -- in the 512 clocks of the
                                                --   division (Calculating and
                                                --   MuxCntr < 512)
    signal  SerialStep   :  std_logic;          -- doing a serial add/subtract

    --  nonrestoring divider datapath
    signal  R              :  std_logic_vector(16 downto 0) := (others => '0');
                                                -- partial remainder (signed)
    signal  RDelay         :  std_logic := '0'; -- R bit stream is 1 bit late
                                                --   (the shift left of R)
    signal  CarryFlag      :  std_logic := '0'; -- stored carry/borrow flag
    signal  SubFlag        :  std_logic := '0'; -- '1' => R - Divisor
                                                -- '0' => R + Divisor
    signal  DivBit         :  std_logic;        -- current divisor bit
    signal  OperandB       :  std_logic;        -- divisor bit (inverted if sub)
    signal  CalcResultBit  :  std_logic;        -- sum/difference output
    signal  CalcCarryOut   :  std_logic;        -- carry/borrow out


begin

    --  nonrestoring divider datapath (one-bit serial adder/subtracter)

    -- the divisor bit being added/subtracted is the low bit of the divisor
    -- field (bit 16 of the shift register), except for the 17th bit slice
    -- (the sign bit, ShiftOpSIGN) where the (unsigned) divisor has a 0 bit
    DivBit  <=  '0'  when (ShiftOp = ShiftOpSIGN)  else
                DigitBits(16);

    -- subtraction is done by adding the inverted divisor with a carry in
    -- of 1 (SubFlag = 1), addition is done with a carry in of 0
    OperandB  <=  DivBit xor SubFlag;

    -- the full adder: R bit + divisor bit + carry
    CalcResultBit  <=  RDelay xor OperandB xor CarryFlag;
    CalcCarryOut   <=  (RDelay and OperandB) or
                       (RDelay and CarryFlag) or
                       (OperandB and CarryFlag);

    -- the serial adder is running in both the STEP and SIGN operations
    SerialStep  <=  '1'  when ((ShiftOp = ShiftOpSTEP) or
                               (ShiftOp = ShiftOpSIGN))  else
                    '0';


    -- the partial remainder, carry, and add/subtract flags
    process(CLK)
    begin

        if (rising_edge(CLK)) then

            -- R starts at 0 (it is cleared whenever not dividing)
            -- otherwise a serial step shifts the result bit into the top of
            -- R (right shift), after 17 steps R holds the new 17-bit value
            if (Calculating = '0') then
                R <= (others => '0');
            elsif (SerialStep = '1') then
                R <= CalcResultBit & R(16 downto 1);
            end if;

            -- the left shift of R is done by delaying the bit stream one
            -- clock (RDelay), the bit shifted in at the bottom of R is the
            -- next dividend bit
            if (ShiftOp = ShiftOpSETUP) then
                -- bit 0 of the shifted R is the next dividend bit
                RDelay  <=  DigitBits(15);
                -- R >= 0 (sign bit 0) => subtract (carry in 1)
                -- R <  0 (sign bit 1) => add      (carry in 0)
                -- (R(16) is the sign from the previous quotient bit, R is 0
                --  for the first quotient bit)
                CarryFlag  <=  not R(16);
                SubFlag    <=  not R(16);
            elsif (SerialStep = '1') then
                -- R bits come out one clock late
                RDelay     <=  R(0);
                -- carry out of this bit is the carry in to the next bit
                CarryFlag  <=  CalcCarryOut;
            end if;

        end if;

    end process;



    --
    -- ############################ Calculation Control #######################
    --

    -- start the division during digit 3 (the digit period where the shift
    -- register is aligned with the dividend in bits 15-0) if the calculate
    -- button is pressed - this is sampled once per refresh of the display
    -- (at the end of digit 8, just before digit 3 comes around) so a press
    -- must last at least one refresh (12.3 ms), and stop at the end of
    -- the digit 3 period.  The division can safely be repeated (if the
    -- button is held for several refreshes) since the dividend and divisor
    -- are left unchanged and the quotient is completely rewritten.
    process(CLK)
    begin

        if (rising_edge(CLK)) then

            -- synchronize the (asynchronous) calculate button
            nCalcS  <=  nCalculate;

            if (DigitClkEn = '1') then
                if (CurDigit = "1000") then
                    -- digit 8 is ending, next is digit 3
                    Calculating  <=  not nCalcS;
                else
                    -- end of any other digit (including digit 3)
                    Calculating  <=  '0';
                end if;
            end if;

        end if;

    end process;

    -- the division uses the first 16 32-clock slots (MuxCntr < 512) of the
    -- digit 3 period
    CalcSlot  <=  Calculating and (not MuxCntr(9));



    --
    --  ############################ keypad input ############################ 
    --

    -- edge (and key) detection on KeypadRdy
    process(CLK)
    begin

        if rising_edge(CLK) then

            -- shift the keypad ready signal to synchronize and edge detect
            KeypadRdyS  <=  KeypadRdyS(1 downto 0) & KeypadRdy;

            -- have a key if have one already that hasn't been processed or a
            -- new one is coming in (rising edge of KeypadRdy), reset when
            -- the key is shifted into the dividend/divisor (so a key is
            -- never lost or entered twice) and held otherwise
            if (KeyInEn = '1') then
                HaveKey <=  '0';
            elsif (std_match(KeypadRdyS, "01-")) then
                -- set HaveKey on rising edge of synchronized KeypadRdy
                HaveKey <=  '1';
            else
                -- otherwise hold the value
                HaveKey <=  HaveKey;
            end if;

        end if;

    end process;

    -- enter a key near the end of the digit period (MuxCntr = 3F6) when the
    -- shift register is aligned with the value being entered - dividend in
    -- bits 15-0 during digit 3, divisor in bits 15-0 during digit 7 (the
    -- register has rotated by 16 bits by then) - and not while dividing
    KeyInEn  <=  '1'  when ((MuxCntr = "1111110110") and
                            (HaveKey = '1') and
                            (Calculating = '0') and
                            (((CurDigit = "0011") and (Divisor = '0')) or
                             ((CurDigit = "0111") and (Divisor = '1'))))  else
                 '0';



    --
    --  ############################ display multiplexing ##################### 
    --

    -- counter for mux rate of approximately 1 KHz (1 MHz / 1024)
    process(CLK)
    begin

        -- count on the rising edge (clear on reset)
        if rising_edge(CLK) then
            if (nReset = '0') then
                MuxCntr <= (others => '0');
            else
                MuxCntr <= MuxCntr + 1;
            end if;
        end if;

    end process;


    -- the multiplex counter is also used for controlling the operation of
    -- the circuit - DigitClkEn signals the end of a multiplexed digit
    -- (MuxCntr = 3FF)

    DigitClkEn  <=  '1'  when (MuxCntr = "1111111111")  else
                    '0';



    -- create the counter for output the current digit - order is 3, 2, 1, 0,
    --    7, 6, 5, 4, 11, 10, 9, then 8
    -- reset counter to 3, only increment if DigitClkEn is active
    process (CLK)
    begin

        if (rising_edge(CLK)) then

            -- reset the decoder to 3 on reset
            if (nReset = '0') then
                CurDigit <= "0011";

            -- create the appropriate count sequence
            elsif (DigitClkEn = '1') then
                CurDigit(0) <= not CurDigit(0);
                CurDigit(1) <= CurDigit(1) xor not CurDigit(0);
                if (std_match(CurDigit, "0-00")) then
                    CurDigit(2) <= not CurDigit(2);
                end if;
                if (std_match(CurDigit, "-100") or std_match(CurDigit, "1-00")) then
                    CurDigit(3) <= not CurDigit(3);
                end if;

            -- otherwise hold the current value
            else
                CurDigit <= CurDigit;

            end if;
        end if;

    end process;


    -- always enable the digit decoder
    DecoderEn  <=  '1';

    -- output the current digit to the digit decoder
    DecoderBits  <=  CurDigit;


    -- the hex digit to output is just the low nibble of the shift register
    HexDigit  <=  DigitBits(3 downto 0);



    --
    -- ############################ shift register ############################ 
    --

    -- shift register commands (the display shift has priority, the other
    -- operations never happen in the last clock of a digit)
    ShiftOp  <=  ShiftOpSHIFT  when (DigitClkEn = '1')  else
                 ShiftOpKEYIN  when (KeyInEn = '1')  else
                 ShiftOpSETUP  when ((CalcSlot = '1') and
                                     (MuxCntr(4 downto 0) = 0))  else
                 ShiftOpSTEP   when ((CalcSlot = '1') and
                                     (MuxCntr(4 downto 0) >= 1) and
                                     (MuxCntr(4 downto 0) <= 16))  else
                 ShiftOpSIGN   when ((CalcSlot = '1') and
                                     (MuxCntr(4 downto 0) = 17))  else
                 ShiftOpHOLD;



    -- the shift register
    --    bits 15-0    dividend
    --    bits 31-16   divisor
    --    bits 47-32   quotient
    -- operations
    --    ShiftHOLD:   DigitBits(47..0) = DigitBits(47..0)
    --    ShiftSHIFT:  DigitBits(47..0) = DigitBits(3..0) | DigitBits(47..4)
    --    ShiftKEYIN:  DigitBits(47..0) = DigitBits(47..16) |
    --                                    DigitBits(11..0) | Keypad(3..0)
    --    ShiftSETUP:  dividend rotates left one bit
    --                 DigitBits(47..0) = DigitBits(47..16) |
    --                                    DigitBits(14..0) | DigitBits(15)
    --    ShiftSTEP:   divisor rotates right one bit
    --                 DigitBits(47..0) = DigitBits(47..32) | DigitBits(16) |
    --                                    DigitBits(31..17) | DigitBits(15..0)
    --    ShiftSIGN:   quotient shifts left, new quotient bit (1 if the new
    --                 R >= 0, which is the inverse of the sign bit, the
    --                 result of this bit slice) enters at the bottom
    --                 DigitBits(47..0) = DigitBits(46..32) | not Result |
    --                                    DigitBits(31..0)
    process(CLK)
    begin

        -- shift on the rising edge
        if rising_edge(CLK) then
            case  ShiftOp  is
                when ShiftOpHOLD =>
                    DigitBits <= DigitBits;
                when ShiftOpSHIFT =>
                    DigitBits <= DigitBits(3 downto 0) & DigitBits(47 downto 4);
                when ShiftOpKEYIN =>
                    DigitBits <= DigitBits(47 downto 16) &
                                 DigitBits(11 downto 0) & Keypad;
                when ShiftOpSETUP =>
                    DigitBits <= DigitBits(47 downto 16) &
                                 DigitBits(14 downto 0) & DigitBits(15);
                when ShiftOpSTEP =>
                    DigitBits <= DigitBits(47 downto 32) & DigitBits(16) &
                                 DigitBits(31 downto 17) & DigitBits(15 downto 0);
                when ShiftOpSIGN =>
                    DigitBits <= DigitBits(46 downto 32) & (not CalcResultBit) &
                                 DigitBits(31 downto 0);
                when others =>
                    DigitBits <= DigitBits;
            end case;
        end if;

    end process;


end  nonrestoring;
