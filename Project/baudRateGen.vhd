-- baudRateGen : baud rate generator, o_bclkx8_en: 8 enables per bit (RX), o_bclk_en: 1 per bit (TX)

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY baudRateGen IS
    PORT (
        i_clock     : IN  STD_LOGIC;
        i_resetBar  : IN  STD_LOGIC;
        i_sel       : IN  STD_LOGIC_VECTOR(2 DOWNTO 0);
        o_bclkx8    : OUT STD_LOGIC;
        o_bclkx8_en : OUT STD_LOGIC;
        o_bclk_en   : OUT STD_LOGIC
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

    CONSTANT DIV_38400 : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000000010100010";
    CONSTANT DIV_19200 : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000000101000100";
    CONSTANT DIV_9600  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000001010001010";
    CONSTANT DIV_4800  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000010100010101";
    CONSTANT DIV_2400  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "000101000101011";
    CONSTANT DIV_1200  : STD_LOGIC_VECTOR(14 DOWNTO 0) := "001010001010111";
    CONSTANT DIV_600   : STD_LOGIC_VECTOR(14 DOWNTO 0) := "010100010110000";
    CONSTANT DIV_300   : STD_LOGIC_VECTOR(14 DOWNTO 0) := "101000101100000";

    SIGNAL int_m01, int_m23, int_m45, int_m67 : STD_LOGIC_VECTOR(14 DOWNTO 0);
    SIGNAL int_m0123, int_m4567               : STD_LOGIC_VECTOR(14 DOWNTO 0);
    SIGNAL int_divMax                         : STD_LOGIC_VECTOR(14 DOWNTO 0);

    SIGNAL int_count      : STD_LOGIC_VECTOR(14 DOWNTO 0);
    SIGNAL int_divTick    : STD_LOGIC;
    SIGNAL int_bclkx8     : STD_LOGIC;
    SIGNAL int_bclkx8Bar  : STD_LOGIC;
    SIGNAL int_x8En       : STD_LOGIC;
    SIGNAL int_count8     : STD_LOGIC_VECTOR(2 DOWNTO 0);
BEGIN

    -- divisor select by SEL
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

    -- divTick once every div clocks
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

    -- BClkx8 toggles on divTick
    toggleFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_bclkx8Bar,
            i_enable   => int_divTick,
            i_clock    => i_clock,
            o_q        => int_bclkx8,
            o_qBar     => int_bclkx8Bar
        );

    -- one enable per BClkx8 period
    int_x8En <= int_divTick AND int_bclkx8Bar;

    -- every 8th x8 enable is the bit enable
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