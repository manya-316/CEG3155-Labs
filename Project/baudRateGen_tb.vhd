-- baudRateGen_tb

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY baudRateGen_tb IS
END baudRateGen_tb;

ARCHITECTURE testbench OF baudRateGen_tb IS
    COMPONENT baudRateGen
        PORT (
            i_clock     : IN  STD_LOGIC;
            i_resetBar  : IN  STD_LOGIC;
            i_sel       : IN  STD_LOGIC_VECTOR(2 DOWNTO 0);
            o_bclkx8    : OUT STD_LOGIC;
            o_bclkx8_en : OUT STD_LOGIC;
            o_bclk_en   : OUT STD_LOGIC
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME := 10 ns;

    TYPE int_array IS ARRAY (0 TO 7) OF INTEGER;
    CONSTANT DIVISOR : int_array := (163, 325, 651, 1302, 2604, 5208, 10417, 20833);

    SIGNAL clk       : STD_LOGIC := '0';
    SIGNAL resetBar  : STD_LOGIC := '0';
    SIGNAL sel       : STD_LOGIC_VECTOR(2 DOWNTO 0) := "000";
    SIGNAL bclkx8    : STD_LOGIC;
    SIGNAL bclkx8_en : STD_LOGIC;
    SIGNAL bclk_en   : STD_LOGIC;
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : baudRateGen
        PORT MAP (
            i_clock     => clk,
            i_resetBar  => resetBar,
            i_sel       => sel,
            o_bclkx8    => bclkx8,
            o_bclkx8_en => bclkx8_en,
            o_bclk_en   => bclk_en
        );

    -- 100 MHz clock
    clock_gen : PROCESS
    BEGIN
        WHILE NOT sim_done LOOP
            clk <= '0';
            WAIT FOR CLK_PERIOD / 2;
            clk <= '1';
            WAIT FOR CLK_PERIOD / 2;
        END LOOP;
        WAIT;
    END PROCESS clock_gen;

    -- stimulus and checks
    stimulus : PROCESS
        VARIABLE errors   : INTEGER := 0;
        VARIABLE t_start  : TIME;
        VARIABLE clocks   : INTEGER;
        VARIABLE x8_count : INTEGER;

        PROCEDURE wait_x8 IS
        BEGIN
            LOOP
                WAIT UNTIL rising_edge(clk);
                EXIT WHEN bclkx8_en = '1';
            END LOOP;
        END PROCEDURE wait_x8;
    BEGIN
        resetBar <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        FOR s IN 0 TO 7 LOOP
            WAIT UNTIL falling_edge(clk);
            sel <= STD_LOGIC_VECTOR(to_unsigned(s, 3));

            wait_x8;
            wait_x8;
            t_start := NOW;
            wait_x8;
            clocks := (NOW - t_start) / CLK_PERIOD;

            IF clocks = 2 * DIVISOR(s) THEN
                REPORT "SEL = " & INTEGER'IMAGE(s) & " OK: BClkx8 period = "
                       & INTEGER'IMAGE(clocks) & " clocks, baud = "
                       & INTEGER'IMAGE((100000000 + 4 * clocks) / (8 * clocks));
            ELSE
                errors := errors + 1;
                REPORT "SEL = " & INTEGER'IMAGE(s) & ": BClkx8 period is "
                       & INTEGER'IMAGE(clocks) & " clocks, expected "
                       & INTEGER'IMAGE(2 * DIVISOR(s))
                    SEVERITY ERROR;
            END IF;
        END LOOP;

        WAIT UNTIL falling_edge(clk);
        sel <= "000";
        wait_x8;
        wait_x8;

        LOOP
            WAIT UNTIL rising_edge(clk);
            EXIT WHEN bclk_en = '1';
        END LOOP;
        t_start  := NOW;
        x8_count := 0;
        LOOP
            WAIT UNTIL rising_edge(clk);
            IF bclkx8_en = '1' THEN
                x8_count := x8_count + 1;
            END IF;
            EXIT WHEN bclk_en = '1';
        END LOOP;
        clocks := (NOW - t_start) / CLK_PERIOD;

        IF x8_count = 8 AND clocks = 16 * DIVISOR(0) THEN
            REPORT "1x pulse OK: one every " & INTEGER'IMAGE(x8_count)
                   & " x8 pulses, bit time = " & INTEGER'IMAGE(clocks) & " clocks";
        ELSE
            errors := errors + 1;
            REPORT "1x pulse: " & INTEGER'IMAGE(x8_count) & " x8 pulses and "
                   & INTEGER'IMAGE(clocks) & " clocks between two pulses, expected 8 and "
                   & INTEGER'IMAGE(16 * DIVISOR(0))
                SEVERITY ERROR;
        END IF;

        IF errors = 0 THEN
            REPORT "baudRateGen_tb PASSED: all 8 baud rates and the 1x pulse are correct";
        ELSE
            REPORT "baudRateGen_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;