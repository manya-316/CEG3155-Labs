--------------------------------------------------------------------------------
-- baudRateGen : programmable baud rate generator
--
-- Makes the two timing pulses the UART needs from the 100 MHz clock:
--   o_bclkx8_en : one pulse per BClkx8 period (8 pulses per bit), used by RX
--   o_bclk_en   : one pulse per bit, used by TX
-- Both pulses are one clock wide, so they are used as clock enables and the
-- whole design stays on the single 100 MHz clock.
--
-- same idea as section 5.4 of the project
--   1. i_sel picks one of the 8 divisors of table 2 with a tree of 2-to-1
--      muxes.
--   2. A 15-bit counter counts 0, 1, ... div-1 and then clears, so divTick
--      comes once every div clocks.
--   3. A flip-flop toggles on every divTick. That is BClkx8, and its period
--      is 2 x div clocks (frequency = 100 MHz / (2 x div)).
--   4. o_bclkx8_en is the divTick where BClkx8 goes from 0 to 1, so it comes
--      once per BClkx8 period.
--   5. A 3-bit counter counts those pulses and every 8th one is o_bclk_en.
--
-- i_sel = "000" gives 38400 baud, which is also the value after reset.
--
-- Built from counterN, comparatorN_gte, mux2to1N and enARdFF_2.
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY baudRateGen IS
    PORT (
        i_clock     : IN  STD_LOGIC;
        i_resetBar  : IN  STD_LOGIC;
        i_sel       : IN  STD_LOGIC_VECTOR(2 DOWNTO 0);   -- SEL[2:0] from SCCR
        o_bclkx8    : OUT STD_LOGIC;                      -- BClkx8 square wave (for simulation)
        o_bclkx8_en : OUT STD_LOGIC;                      -- 8 pulses per bit (RX)
        o_bclk_en   : OUT STD_LOGIC                       -- 1 pulse per bit (TX)
    );
END baudRateGen;

ARCHITECTURE structural OF baudRateGen IS
    COMPONENT enARdFF_2
        PORT (i_resetBar, i_d, i_enable, i_clock : IN STD_LOGIC;
              o_q, o_qBar : OUT STD_LOGIC);
    END COMPONENT;

    COMPONENT counterN
        GENERIC (N : INTEGER := 4);
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_enable   : IN  STD_LOGIC;
            i_clear    : IN  STD_LOGIC;
            o_count    : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

    COMPONENT comparatorN_gte
        GENERIC (N : INTEGER := 4);
        PORT (
            i_a   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            i_b   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            o_gte : OUT STD_LOGIC
        );
    END COMPONENT;

    COMPONENT mux2to1N
        GENERIC (N : INTEGER := 4);
        PORT (
            i_a   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            i_b   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            i_sel : IN  STD_LOGIC;
            o_y   : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

    -- Divisors from table 2, stored as (divisor - 1) because the counter
    -- starts at 0. The biggest one (20833) needs 15 bits.
    CONSTANT DIV_38400 : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000000010100010";   --   163 - 1
    CONSTANT DIV_19200 : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000000101000100";   --   325 - 1
    CONSTANT DIV_9600  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000001010001010";   --   651 - 1
    CONSTANT DIV_4800  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000010100010101";   --  1302 - 1
    CONSTANT DIV_2400  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000101000101011";   --  2604 - 1
    CONSTANT DIV_1200  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "001010001010111";   --  5208 - 1
    CONSTANT DIV_600   : STD_LOGIC_VECTOR(14 DOWNTO 0) := "010100010110000";   -- 10417 - 1
    CONSTANT DIV_300   : STD_LOGIC_VECTOR(14 DOWNTO 0) := "101000101100000";   -- 20833 - 1

    SIGNAL int_m01, int_m23, int_m45, int_m67 : STD_LOGIC_VECTOR(14 DOWNTO 0);   -- mux level 1
    SIGNAL int_m0123, int_m4567               : STD_LOGIC_VECTOR(14 DOWNTO 0);   -- mux level 2
    SIGNAL int_divMax                         : STD_LOGIC_VECTOR(14 DOWNTO 0);   -- selected divisor - 1

    SIGNAL int_count      : STD_LOGIC_VECTOR(14 DOWNTO 0);   -- divider counter
    SIGNAL int_divTick    : STD_LOGIC;                       -- once every div clocks
    SIGNAL int_bclkx8     : STD_LOGIC;                       -- BClkx8 square wave
    SIGNAL int_bclkx8Bar  : STD_LOGIC;
    SIGNAL int_x8En       : STD_LOGIC;                       -- once per BClkx8 period
    SIGNAL int_count8     : STD_LOGIC_VECTOR(2 DOWNTO 0);    -- counts the x8 pulses
BEGIN

    ----------------------------------------------------------------------------
    -- 8-to-1 divisor select, made of seven 2-to-1 muxes
    -- (i_sel = '0' picks i_a, i_sel = '1' picks i_b)
    ----------------------------------------------------------------------------
    mux01 : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => DIV_38400, i_b => DIV_19200, i_sel => i_sel(0), o_y => int_m01);

    mux23 : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => DIV_9600, i_b => DIV_4800, i_sel => i_sel(0), o_y => int_m23);

    mux45 : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => DIV_2400, i_b => DIV_1200, i_sel => i_sel(0), o_y => int_m45);

    mux67 : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => DIV_600, i_b => DIV_300, i_sel => i_sel(0), o_y => int_m67);

    mux0123 : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => int_m01, i_b => int_m23, i_sel => i_sel(1), o_y => int_m0123);

    mux4567 : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => int_m45, i_b => int_m67, i_sel => i_sel(1), o_y => int_m4567);

    muxFinal : mux2to1N
        GENERIC MAP (N => 15)
        PORT MAP (i_a => int_m0123, i_b => int_m4567, i_sel => i_sel(2), o_y => int_divMax);

    ----------------------------------------------------------------------------
    -- Divider: counts every clock, clears when it reaches divisor - 1.
    -- A >= comparator is used (instead of =) so the counter still recovers
    -- right away if i_sel is changed to a smaller divisor while it is counting.
    ----------------------------------------------------------------------------
    u_divCounter : counterN
        GENERIC MAP (N => 15)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_enable   => '1',
            i_clear    => int_divTick,
            o_count    => int_count
        );

    u_divComp : comparatorN_gte
        GENERIC MAP (N => 15)
        PORT MAP (
            i_a   => int_count,
            i_b   => int_divMax,
            o_gte => int_divTick
        );

    ----------------------------------------------------------------------------
    -- BClkx8: a flip-flop that toggles every div clocks
    ----------------------------------------------------------------------------
    toggleFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_bclkx8Bar,
            i_enable   => int_divTick,
            i_clock    => i_clock,
            o_q        => int_bclkx8,
            o_qBar     => int_bclkx8Bar
        );

    -- One pulse per BClkx8 period: the divTick where BClkx8 is about to rise
    int_x8En <= int_divTick AND int_bclkx8Bar;

    ----------------------------------------------------------------------------
    -- Divide by 8 for the transmitter: count the x8 pulses (0 to 7, wraps
    -- around by itself) and let the pulse through when the count is 7.
    ----------------------------------------------------------------------------
    u_count8 : counterN
        GENERIC MAP (N => 3)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_enable   => int_x8En,
            i_clear    => '0',
            o_count    => int_count8
        );

    o_bclkx8    <= int_bclkx8;
    o_bclkx8_en <= int_x8En;
    o_bclk_en   <= int_x8En AND int_count8(2) AND int_count8(1) AND int_count8(0);

END structural;