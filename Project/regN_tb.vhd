--------------------------------------------------------------------------------
-- regN_tb
-- Checks that the register is 0 after reset, takes a new value only when
-- i_load = '1', keeps its value when i_load = '0', and clears again on reset.
-- The run ends by itself and prints PASSED or FAILED in the console.
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY regN_tb IS
END regN_tb;

ARCHITECTURE testbench OF regN_tb IS
    COMPONENT regN
        GENERIC (N : INTEGER := 8);
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_load     : IN  STD_LOGIC;
            i_d        : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            o_q        : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME := 10 ns;

    SIGNAL clk      : STD_LOGIC := '0';
    SIGNAL resetBar : STD_LOGIC := '0';
    SIGNAL load     : STD_LOGIC := '0';
    SIGNAL d, q     : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL sim_done : BOOLEAN := FALSE;
BEGIN

    dut : regN
        GENERIC MAP (N => 8)
        PORT MAP (
            i_clock    => clk,
            i_resetBar => resetBar,
            i_load     => load,
            i_d        => d,
            o_q        => q
        );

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

    stimulus : PROCESS
        VARIABLE errors : INTEGER := 0;

        PROCEDURE check (expected : IN STD_LOGIC_VECTOR(7 DOWNTO 0); what : IN STRING) IS
        BEGIN
            IF q /= expected THEN
                errors := errors + 1;
                REPORT "Wrong value " & what SEVERITY ERROR;
            END IF;
        END PROCEDURE check;
    BEGIN
        -- reset
        resetBar <= '0';
        WAIT FOR 3 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        check(x"00", "after reset");
        resetBar <= '1';

        -- load A5
        d    <= x"A5";
        load <= '1';
        WAIT UNTIL falling_edge(clk);
        check(x"A5", "after loading A5");

        -- hold: the input changes but i_load is low
        load <= '0';
        d    <= x"3C";
        WAIT UNTIL falling_edge(clk);
        WAIT UNTIL falling_edge(clk);
        check(x"A5", "while holding (i_load = 0)");

        -- load 3C
        load <= '1';
        WAIT UNTIL falling_edge(clk);
        check(x"3C", "after loading 3C");
        load <= '0';

        -- reset clears it again
        resetBar <= '0';
        WAIT FOR CLK_PERIOD;
        check(x"00", "after the second reset");
        resetBar <= '1';

        IF errors = 0 THEN
            REPORT "regN_tb PASSED";
        ELSE
            REPORT "regN_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;