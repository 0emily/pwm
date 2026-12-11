----------------------------------------------------------------------------
--
--  CORDIC Calculator for EE 119a
--
--  This file contains a design for a 16-bit fixed point Q1.14 CORDIC calculator
--  It synthesizes in a Xilinx Spartan III XC3S1200EFGG3204C. 
--  The design is fully parallel and takes non-negative values, which is a 16-
--  bit binary format that has 1 sign bit and 14 fractional bits after the
--  binary point.
-- 
-- +-----------------------------+-----------+-----+-----------+
-- | Function Code f(4 downto 0) | Operation |  m  | Mode      |
-- +-----------------------------+-----------+-----+-----------+
-- | 00001                       | cos(x)    |  1  | Rotation  |
-- | 00101                       | sin(x)    |  1  | Rotation  |
-- | 00100                       | x*y       |  0  | Rotation  |
-- | 00010                       | cosh(x)   |  -1 | Rotation  |
-- | 00110                       | sinh(x)   |  -1 | Rotation  |
-- | 01100                       | y/x       |  0  | Vectoring |
-- +-----------------------------+-----------+-----+-----------+
--
--  Rotation mode  : d = +1 if z >= 0, else -1   (forces z to 0)
--  Vectoring mode : d = -1 if y >= 0, else +1   (force y to 0)
--  This system of equations was used, where i is the iteration number:
--     x(i+1) = x(i) - m * d(i) * (y(i) >> i)
--     y(i+1) = y(i) +     d(i) * (x(i) >> i)
--     z(i+1) = z(i) -     d(i) * a(i)
--  
-- 
--  Revision History:
--     04 Dec 26  Emily Wu          Updated header, set up cordic entity
--     06 Dec 26  Emily Wu          Wrote pseudocode
--     09 Dec 26  Emily Wu          Modified "d" direction signal logic
--     10 Dec 26  Emily Wu          set up LUT arrays for angles & add/sub func
--     11 Dec 26  Emily Wu          Converted remaining pseudocode to VHDL
----------------------------------------------------------------------------

-- libraries
library  ieee;
use  ieee.std_logic_1164.all;
use  ieee.numeric_std.all;


--
--  cordic entity declaration
--
--  The entity takes two 16-bit calculation values and a 5 bit function 
--  selection value as input. Based on the function selection, a calculation 
--  is performed.
--
--  Inputs:
--     x              - primary input used for cos, sin, cosh, and sinh
--     y              - secondary input used for multiplication and division
--     f              - function input selecting what operation to perform
--     CLK            - the clock
--
--  Outputs:
--     r    		  - result of the selected operation on x and/or y

entity  CORDIC  is

    port (
        x       : in  std_logic_vector(15 downto 0);
        y       : in  std_logic_vector(15 downto 0);
        f       : in  std_logic_vector(4 downto 0);
        r       : out std_logic_vector(15 downto 0);
        CLK     : in  std_logic
        );

end  CORDIC;

-- 
-- CORDIC architecture
-- 

architecture  cordicArchitecture  of  CORDIC  is
    -- signals, constants, and LUTs
    signal  x_input : signed(15 downto 0);            -- copy of x input
    signal  y_input : signed(15 downto 0);            -- copy of y input
    signal  f_input : std_logic_vector(4 downto 0);   -- copy of function input
    signal  x_en    : signed(15 downto 0);       -- all 1s unless linear (m = 0)

    signal circ   : std_logic;             -- high when circular   (m =  1)
    signal hyp    : std_logic;             -- high wehn hyperbolic (m = -1)
    signal vec    : std_logic;             -- high = vectoring, low = rotation

    constant ITERATIONS : integer := 16;   -- number of total iterations
    -- array containing xyz values throughout all iterations
    type iterInputs  is array (0 to ITERATIONS) of signed(15 downto 0);
    signal x_arr    : iterInputs;      -- x, y, z at the input of each iteration
    signal y_arr    : iterInputs;      -- index 0 = starting values
    signal z_arr    : iterInputs;
    ----------------------------------------------------------------------------
    -- LUTs for the fixed amount to shift by in each iteration
    type iterTable is array (1 to ITERATIONS) of integer range 0 to 14;
    -- shift amount (i) used by each iteration
    -- CIRCULAR and LINEAR:
    constant CL_ITERATIONS : iterTable :=
        (0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 14);
    -- HYPERBOLIC: iterations 4 and 13 are repeated to ensure convergence
    -- iteration 0 is skipped because it has an undefined value (arctanh(1))
    constant H_ITERATIONS  : iterTable :=
        (1, 2, 3, 4, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 13, 14);
    ----------------------------------------------------------------------------
    -- LUT arrays with angles, one for each of the coordinate systems
    type angleTable is array (0 to 14) of integer range 0 to 16384;
    -- round(arctan(2^-i) * 2^14)
    -- multipled by 2^14 and rounding converts to Q1.14 format
    constant CIRC_ANGLES : angleTable :=
        (12868, 7596, 4014, 2037, 1023, 512, 256, 128, 64, 32, 16, 8, 4, 2, 1);
    -- round(2^-i * 2^14)
    constant LIN_ANGLES : angleTable :=
        (16384, 8192, 4096, 2048, 1024, 512, 256, 128, 64, 32, 16, 8, 4, 2, 1);
    -- round(arctanh(2^-i) * 2^14). 0 is a placeholder (unused)
    constant HYP_ANGLES : angleTable :=
        (0, 9000, 4185, 2059, 1025, 512, 256, 128, 64, 32, 16, 8, 4, 2, 1);
    ----------------------------------------------------------------------------
    -- Corrective K factor. Every iteration contributes a factor of:
    --    circular   : sqrt(1 + 2^-i)
    --    linear     : 1
    --    hyperbolic : sqrt(1 - 2^-i)
    -- Thus, we can set the initial value of x to 1/K to correct the result.
    constant K_CIRC : signed(15 downto 0) := to_signed(9949, 16);  --1/K = 0.607
    constant K_HYP  : signed(15 downto 0) := to_signed(19784, 16); --1/K = 1.21
    ----------------------------------------------------------------------------
    -- add/sub function (when the sub signal is high, subtraction is performed)
    -- Full adder equations: 
    -- Sum = A ^ B ^ C
    -- Cout = AB + Cin & (A ^ B)
    function addsub(A, B: signed; sub: std_logic) return signed is 
        variable sum    : signed(A'range); -- sum
        variable C      : std_logic;       -- carry
        variable B_inv  : std_logic;       -- b may be inverted if subbing
    begin
        C := sub;                       -- carry high when subbing
        for i in 0 to 15 loop           -- will be "unrolled" when synthesized
            B_inv   := sub xor B(i);    -- invert B when subbing
            sum(i)  := A(i) xor B_inv xor C;
            C       := (A(i) and B_inv) or (C and (A(i) xor B_inv));
        end loop;
        return sum;
    end function addsub;
    ----------------------------------------------------------------------------
begin
    circ    <= f_input(0); -- circular funcs (sin, cos)     when LSB is high
    hyp     <= f_input(1); -- hyperbolic funcs (cosh, sinh) when bit 1 is high
    vec     <= f_input(3); -- vectoring mode (y/x)          when bit 3 is high
    -- x_en is a mask of all 1s when either bit0 or bit1 are high
    -- x_en is a mask of all 0s when both bit0 and bit1 are low (linear mode)
    -- x never updates in linear mode since m=0
    x_en <= (others => (f_input(0) or f_input(1)));

    -- set initial values of (x, y, z) based on the function
    x_arr(0) <= K_CIRC when circ = '1' else
                K_HYP  when hyp  = '1' else
                x_input;
    y_arr(0) <= y_input when vec = '1' else -- y/x
                (others => '0');
    z_arr(0) <= x_input         when (circ or hyp) = '1' else
                (others => '0') when vec = '1'           else -- y/x
                y_input; -- x*y

    iteration: for i in 1 to ITERATIONS generate -------------------------------
        signal x_shift : signed(15 downto 0);        -- x >> i
        signal y_shift : signed(15 downto 0);        -- y >> i
        signal angle   : signed(15 downto 0);        -- a(i) for this iteration
        signal d       : std_logic;   --direction to proceed in (adding/subbing) 
                                      --1 means d=-1, 0 means d=1
    begin
        -- Assign directional const
        --  Vectoring mode: d = -1 if y >= 0, else +1 (check y[MSB]==0 for d=-1)
        --  Rotation mode : d = +1 if z >= 0, else -1 (check z[MSB]==1 for d=-1)
        d <= (vec      and not(y_arr(i-1)(15))) or 
             (not(vec) and z_arr(i-1)(15));

        -- Assign shifts: shifts are fixed so it's just wires
        -- hyperbolic utilizes 2 different shifts (repeating 4 and 13) compared
        --      to circular and linear (CL)
        x_shift <= shift_right(x_arr(i-1), H_ITERATIONS(i))  when hyp = '1' else
                   shift_right(x_arr(i-1), CL_ITERATIONS(i));
        y_shift <= shift_right(y_arr(i-1), H_ITERATIONS(i))  when hyp = '1' else
                   shift_right(y_arr(i-1), CL_ITERATIONS(i));

        -- Assign angle
        angle <= to_signed(CIRC_ANGLES(CL_ITERATIONS(i)), 16) when circ = '1' else
                 to_signed(HYP_ANGLES(H_ITERATIONS(i)), 16)   when hyp  = '1' else
                 to_signed(LIN_ANGLES(CL_ITERATIONS(i)), 16);

        -- Assign (x, y, z) for all iterations
        -- x(i+1) = x(i) - m * d(i) * (y(i) >> i)
        x_arr(i) <= addsub(x_arr(i-1), y_shift and x_en, d xnor hyp);
        -- y(i+1) = y(i) +     d(i) * (x(i) >> i)
        y_arr(i) <= addsub(y_arr(i-1), x_shift, d);
        -- z(i+1) = z(i) -     d(i) * a(i)
        z_arr(i) <= addsub(z_arr(i-1), angle, not d);
    end generate; --------------------------------------------------------------

    process(CLK)
    begin
        if rising_edge(CLK) then
            x_input <= signed(x);
            y_input <= signed(y);
            f_input <= f;

            -- assign the RESULT associated w/ this function
            if f_input(3) = '1' then                        -- y/x
                r <= std_logic_vector(z_arr(ITERATIONS));
            elsif f_input(2) = '1' then                     -- sin, x*y, sinh
                r <= std_logic_vector(y_arr(ITERATIONS));
            else                                            -- cos, cosh:
                r <= std_logic_vector(x_arr(ITERATIONS));
            end if;

        end if;
    end process;

end cordicArchitecture;
