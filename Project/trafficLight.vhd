-- trafficLight : Lab 3 traffic light controller with state_info output
-- state_info: 00 Mg_Sr, 01 My_Sr, 10 Mr_Sg, 11 Mr_Sy

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY trafficLight IS
    GENERIC (
        G_ONE_SECOND : POSITIVE := 100_000_000;
        G_SAMPLE     : POSITIVE := 1_000_000;
        G_MT         : STD_LOGIC_VECTOR(3 DOWNTO 0) := "0011";
        G_ST         : STD_LOGIC_VECTOR(3 DOWNTO 0) := "0010"
    );
    PORT (
        i_clock      : IN  STD_LOGIC;
        i_resetBar   : IN  STD_LOGIC;
        i_msc_max    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
        i_ssc_max    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
        i_sscs       : IN  STD_LOGIC;
        o_MSTL       : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
        o_SSTL       : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
        o_state_info : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
        o_seg        : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
        o_an         : OUT STD_LOGIC_VECTOR(7 DOWNTO 0)
    );
END trafficLight;

ARCHITECTURE structural OF trafficLight IS

    COMPONENT clk_div
        GENERIC (G_COUNT : POSITIVE := 100_000_000);
        PORT (i_clock, i_resetBar : IN STD_LOGIC; o_tick : OUT STD_LOGIC);
    END COMPONENT;

    COMPONENT debouncer
        PORT (i_clock, i_resetBar, i_sampleTick, i_raw : IN STD_LOGIC;
              o_clean : OUT STD_LOGIC);
    END COMPONENT;

    COMPONENT counterN
        GENERIC (N : INTEGER := 4);
        PORT (i_clock, i_resetBar, i_enable, i_clear : IN STD_LOGIC;
              o_count : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0));
    END COMPONENT;

    COMPONENT comparatorN
        GENERIC (N : INTEGER := 4);
        PORT (i_a, i_b : IN STD_LOGIC_VECTOR(N-1 DOWNTO 0);
              o_eq : OUT STD_LOGIC);
    END COMPONENT;

    COMPONENT mux2to1N
        GENERIC (N : INTEGER := 4);
        PORT (i_a, i_b : IN STD_LOGIC_VECTOR(N-1 DOWNTO 0);
              i_sel : IN STD_LOGIC;
              o_y : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0));
    END COMPONENT;

    COMPONENT fsmController
        PORT (i_clock, i_resetBar, i_enable, i_greenDone, i_sscs,
              i_mtDone, i_stDone : IN STD_LOGIC;
              o_MSTL, o_SSTL : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
              o_y1, o_y0, o_s0, o_s1, o_s2, o_s3 : OUT STD_LOGIC);
    END COMPONENT;

    COMPONENT binToBCD
        PORT (i_bin : IN STD_LOGIC_VECTOR(3 DOWNTO 0);
              o_tens, o_ones : OUT STD_LOGIC_VECTOR(3 DOWNTO 0));
    END COMPONENT;

    COMPONENT displayController
        PORT (i_clock, i_resetBar : IN STD_LOGIC;
              i_left, i_right : IN STD_LOGIC_VECTOR(3 DOWNTO 0);
              o_seg : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
              o_an  : OUT STD_LOGIC_VECTOR(7 DOWNTO 0));
    END COMPONENT;

    SIGNAL int_tick1Hz, int_tick100Hz, int_runTick, int_sscs : STD_LOGIC;

    SIGNAL int_y1, int_y0, int_s0, int_s1, int_s2, int_s3 : STD_LOGIC;

    SIGNAL int_msCount, int_ssCount, int_mtCount, int_stCount : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL int_msEn, int_ssEn, int_mtEn, int_stEn             : STD_LOGIC;
    SIGNAL int_msClr, int_ssClr, int_mtClr, int_stClr         : STD_LOGIC;

    SIGNAL int_curCount, int_curMax : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL int_greenDone, int_mtDone, int_stDone : STD_LOGIC;

    SIGNAL int_bcd1, int_bcd2 : STD_LOGIC_VECTOR(3 DOWNTO 0);

BEGIN
    -- 1 Hz and 100 Hz enables
    div1Hz : clk_div GENERIC MAP (G_COUNT => G_ONE_SECOND)
                     PORT MAP (i_clock, i_resetBar, int_tick1Hz);
    div100Hz : clk_div GENERIC MAP (G_COUNT => G_SAMPLE)
                       PORT MAP (i_clock, i_resetBar, int_tick100Hz);

    int_runTick <= int_tick1Hz;

    -- debounced car sensor
    carSensor : debouncer PORT MAP (i_clock, i_resetBar, int_tick100Hz, i_sscs, int_sscs);

    -- state machine
    controller : fsmController
        PORT MAP (i_clock     => i_clock,
                  i_resetBar  => i_resetBar,
                  i_enable    => '1',
                  i_greenDone => int_greenDone,
                  i_sscs      => int_sscs,
                  i_mtDone    => int_mtDone,
                  i_stDone    => int_stDone,
                  o_MSTL      => o_MSTL,
                  o_SSTL      => o_SSTL,
                  o_y1 => int_y1, o_y0 => int_y0,
                  o_s0 => int_s0, o_s1 => int_s1, o_s2 => int_s2, o_s3 => int_s3);

    -- Gray code to binary for the UART FSM
    o_state_info(1) <= int_s2 OR int_s3;
    o_state_info(0) <= int_s1 OR int_s3;

    -- each counter runs in its own state and clears otherwise
    int_msEn  <= int_runTick AND int_s0 AND (NOT int_greenDone);
    int_msClr <= NOT int_s0;
    int_ssEn  <= int_runTick AND int_s2 AND (NOT int_greenDone);
    int_ssClr <= NOT int_s2;
    int_mtEn  <= int_runTick AND int_s1 AND (NOT int_mtDone);
    int_mtClr <= NOT int_s1;
    int_stEn  <= int_runTick AND int_s3 AND (NOT int_stDone);
    int_stClr <= NOT int_s3;

    msCounter : counterN GENERIC MAP (4) PORT MAP (i_clock, i_resetBar, int_msEn, int_msClr, int_msCount);
    ssCounter : counterN GENERIC MAP (4) PORT MAP (i_clock, i_resetBar, int_ssEn, int_ssClr, int_ssCount);
    mtTimer   : counterN GENERIC MAP (4) PORT MAP (i_clock, i_resetBar, int_mtEn, int_mtClr, int_mtCount);
    stTimer   : counterN GENERIC MAP (4) PORT MAP (i_clock, i_resetBar, int_stEn, int_stClr, int_stCount);

    -- shared green time comparator
    countMux : mux2to1N GENERIC MAP (4) PORT MAP (int_msCount, int_ssCount, int_y1, int_curCount);
    maxMux   : mux2to1N GENERIC MAP (4) PORT MAP (i_msc_max, i_ssc_max, int_y1, int_curMax);
    greenCmp : comparatorN GENERIC MAP (4) PORT MAP (int_curCount, int_curMax, int_greenDone);

    -- yellow time comparators
    mtCmp : comparatorN GENERIC MAP (4) PORT MAP (int_mtCount, G_MT, int_mtDone);
    stCmp : comparatorN GENERIC MAP (4) PORT MAP (int_stCount, G_ST, int_stDone);

    -- display
    bcdConv : binToBCD PORT MAP (int_curCount, int_bcd1, int_bcd2);
    display : displayController PORT MAP (i_clock, i_resetBar, int_bcd1, int_bcd2, o_seg, o_an);

END structural;
