----------------------------------------------------------------------------
--
--  CORDIC Calculator for EE 119a
--
--  This file contains a design for a 16-bit fixed point Q1.14 CORDIC calculator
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

--  EXTRA CREDIT ATTEMPTED:
--  
-- 
--  Revision History:
--     04 Dec 26  Emily Wu          Updated comments, set up cordic entity
--     10 Dec 26  Emily Wu          Wrote LUT arrays and pseudocode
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
--  LEDs.  When the calculate button is pressed, the quotient
--  of the two input 16-bit values is computed.
--  The divisor switch is used to toggle between inputting the dividend and the 
--  divisor. The input values and quotient are displayed
--  in hexadecimal.  For both input values only the last 4 hex digits
--  (16-bits) are used.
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
    -- signals and constants
begin
    process(CLK)
    begin
        if rising_edge(CLK) then

            
        end if;
    end process;

PSEUDOCODE
inputs: f (5 bits), x, y, clk
output: y

signals and constants: 
m indicates the coordinate system that is needed for the operation selected (f)
a is angle change (given by three arrays, for each coord system; will use as a LUT
constant K_CIRCULAR   : signed(...) := ...;
constant K_LINEAR     : signed(...) := ...;
constant K_HYPERBOLIC : signed(...) := ...;

mode = rotation -- (stays this way for most of the operations)
z = 0
range of iterations = [0 to 15] -- (stays this way if circular or linear)
if f0 = 1 (circular): -- cos and sin
    m = 1
    -- we want [K, 0, theta] to map to [cos(theta), sin(theta), 0]
    z = x
    y = 0
    x = K_CIRCULAR
if f(2 downto 0) = 100 (linear): -- x*y or y/x
    m = 0
    if f(3) = 1: -- y/x
        mode = vectoring
    else: -- x*y
        z = y 
        y = 0
if f(1) = 1 (hyperbolic): -- cosh and sinh
    m = -1
    z = x
    x = K_HYPERBOLIC
    y = 0
    range of iterations = 1 to 16, but repeat 4 and repeat 13 (if hyperbolic)
if 

for i in iterations:
    if mode = rotation:
    d(i+1) = +1 if z(i) >= 0
    d(i+1) = -1 if z(i) <0
    if mode = vectoring:
    d(i+1) = -1 if y(i) >= 0
    d(i+1) = +1 if y(i) < 0

    with m select
        a_i(i) <= CIRCULAR_ANGLES(i)   when 1,
                  LINEAR_ANGLES(i)     when 0,
                  HYPERBOLIC_ANGLES(i) when -1;
    -- x_i computation
    if(-m * d(i)) == 1 then do addition:
        x(i+1) = x(i) + shift_by_i(y(i))
    if(-m * d_i) == -1 then do subtraction:
        x(i+1) = x(i) - shift_by_i(y(i))
    -- y_i computation
    if d(i) == 1 then do addition:
        y(i+1) = y(i) + shift_by_i(x(i))
    if d(i) == -1 then do subtraction:
        y(i+1) = y(i) - shift_by_i(x(i))
    -- z_i computation
    if -di == 1 then do addition:
        z(i+1) = z(i) + a(i)
    if -di == -1 then do subtraction:
        z(i+1) = z(i) - a(i)

if f==00001 or 00010 then -- cos, cosh
    r = x
elsif f==00101 or 00100 or 00110 then -- sin, x*y, sinh
    r = y
elsif f==01100 then --y/x
    r = z

-- Full adder equation: Cout = AB + Cin & (A ^ B)


library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

-- LUTs (every entry is a signed 16-bit integer)
type angleTable is array (0 to 15) of signed(15 downto 0);

-- circular (m=1): a_i = arctan(d_i) where d_i = 2^-i
constant CIRC_ANGLES : angleTable := (
    -- all values are arctan(d_i) * 2^14 (rounded), to convert to Q1.14 format
    0 => to_signed(12868, 16), -- i = 0
    1 => to_signed(7596, 16),
    2 => to_signed(4014, 16),
    3 => to_signed(2037, 16),
    4 => to_signed(1023, 16),
    5 => to_signed(512, 16),   
    6 => to_signed(256, 16),
    7 => to_signed(128, 16),
    8 => to_signed(64, 16),
    9 => to_signed(32, 16),
    10 => to_signed(16, 16),
    11 => to_signed(8, 16),
    12 => to_signed(4, 16),
    13 => to_signed(2, 16),
    14 => to_signed(1, 16),
    15 => to_signed(0, 16)
);

-- linear (m=0): a_i = d_i
constant LIN_ANGLES : angleTable := (
    -- all values are (d_i) * 2^14 (rounded), to convert to Q1.14 format
    0 => to_signed(16384, 16),  -- 1.0 (does not fit signed Q1.14)
    1 => to_signed(8192, 16),
    2 => to_signed(4096, 16),
    3 => to_signed(2048, 16),
    4 => to_signed(1024, 16),
    5 => to_signed(512, 16),
    6 => to_signed(256, 16),
    7 => to_signed(128, 16),
    8 => to_signed(64, 16),
    9 => to_signed(32, 16),
    10 => to_signed(16, 16),
    11 => to_signed(8, 16),
    12 => to_signed(4, 16),
    13 => to_signed(2, 16),
    14 => to_signed(1, 16),
    15 => to_signed(0, 16)
);

-- hyperbolic (m=-1): a_i = arctanh(d_i)
constant HYP_ANGLES : angleTable := (
    -- all values are arctanh(d_i) * 2^14 (rounded), to convert to Q1.14 format
    0 => to_signed(0, 16), -- arctanh(d_0) is invalid so this is a placeholder
    1 => to_signed(8995, 16),
    2 => to_signed(4224, 16),
    3 => to_signed(2078, 16),
    4 => to_signed(1033, 16),
    5 => to_signed(515, 16),
    6 => to_signed(256, 16),
    7 => to_signed(128, 16),
    8 => to_signed(64, 16),
    9 => to_signed(32, 16),
    10 => to_signed(16, 16),
    11 => to_signed(8, 16),
    12 => to_signed(4, 16),
    13 => to_signed(2, 16),
    14 => to_signed(1, 16),
    15 => to_signed(0, 16)
);
