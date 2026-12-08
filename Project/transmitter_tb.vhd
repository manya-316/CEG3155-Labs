-- transmitter_tb : self-checking testbench for transmitter

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY transmitter_tb IS
END transmitter_tb;

ARCHITECTURE testbench OF transmitter_tb IS
    COMPONENT transmitter
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_bclk_en  : IN  STD_LOGIC;
            i_loadTDR  : IN  STD_LOGIC;
            i_data     : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_tdre     : OUT STD_LOGIC;
            o_txd      : OUT STD_LOGIC
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME    := 10 ns;
    CONSTANT TICK_DIV   : INTEGER := 16;
    CONSTANT BIT_TIME   : TIME    := CLK_PERIOD * TICK_DIV;

    CONSTANT N_BYTES : INTEGER := 9;
    TYPE byte_array IS ARRAY (0 TO N_BYTES-1) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    CONSTANT MESSAGE : byte_array := (
        x"55", x"00", x"FF",
        x"4D", x"67", x"5F", x"53", x"72", x"0D"
    );

    SIGNAL clk       : STD_LOGIC := '0';
    SIGNAL resetBar  : STD_LOGIC := '0';
    SIGNAL bclk_en   : STD_LOGIC := '0';
    SIGNAL loadTDR   : STD_LOGIC := '0';
    SIGNAL data      : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL tdre      : STD_LOGIC;
    SIGNAL txd       : STD_LOGIC;

    SIGNAL rx_byte   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL cpu_errors : INTEGER := 0;
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : transmitter
        PORT MAP (
            i_clock    => clk,
            i_resetBar => resetBar,
            i_bclk_en  => bclk_en,
            i_loadTDR  => loadTDR,
            i_data     => data,
            o_tdre     => tdre,
            o_txd      => txd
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

    -- enable pulse, one clock wide
    tick_gen : PROCESS (clk, resetBar)
        VARIABLE count : INTEGER RANGE 0 TO TICK_DIV-1 := 0;
    BEGIN
        IF resetBar = '0' THEN
            count   := 0;
            bclk_en <= '0';
        ELSIF rising_edge(clk) THEN
            IF count = TICK_DIV-1 THEN
                count   := 0;
                bclk_en <= '1';
            ELSE
                count   := count + 1;
                bclk_en <= '0';
            END IF;
        END IF;
    END PROCESS tick_gen;

    -- CPU writes a byte when TDRE = 1
    cpu : PROCESS
        VARIABLE errors : INTEGER := 0;
    BEGIN
        resetBar <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        IF tdre /= '1' THEN
            errors := errors + 1;
            REPORT "TDRE is not '1' after reset" SEVERITY ERROR;
        END IF;
        resetBar <= '1';

        FOR i IN 0 TO N_BYTES-1 LOOP
            WAIT UNTIL falling_edge(clk);
            WHILE tdre /= '1' LOOP
                WAIT UNTIL falling_edge(clk);
            END LOOP;

            data    <= MESSAGE(i);
            loadTDR <= '1';
            WAIT UNTIL falling_edge(clk);
            loadTDR <= '0';

            IF tdre /= '0' THEN
                errors := errors + 1;
                REPORT "TDRE did not go to '0' after writing byte " & INTEGER'IMAGE(i) SEVERITY ERROR;
            END IF;
        END LOOP;

        cpu_errors <= errors;
        WAIT;
    END PROCESS cpu;

    -- PC rebuilds each byte from TxD
    pc : PROCESS
        VARIABLE rx     : STD_LOGIC_VECTOR(7 DOWNTO 0);
        VARIABLE errors : INTEGER := 0;
    BEGIN
        WAIT UNTIL resetBar = '1';
        IF txd /= '1' THEN
            errors := errors + 1;
            REPORT "TxD is not idle-high after reset" SEVERITY ERROR;
        END IF;

        FOR i IN 0 TO N_BYTES-1 LOOP
            WAIT UNTIL falling_edge(txd);
            WAIT FOR BIT_TIME / 2;
            IF txd /= '0' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": start bit is not low" SEVERITY ERROR;
            END IF;

            FOR b IN 0 TO 7 LOOP
                WAIT FOR BIT_TIME;
                rx(b) := txd;
            END LOOP;

            WAIT FOR BIT_TIME;
            IF txd /= '1' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": stop bit is not high" SEVERITY ERROR;
            END IF;

            rx_byte <= rx;

            IF rx = MESSAGE(i) THEN
                REPORT "Frame " & INTEGER'IMAGE(i) & " OK, byte = "
                       & INTEGER'IMAGE(to_integer(unsigned(rx)));
            ELSE
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": wrote "
                       & INTEGER'IMAGE(to_integer(unsigned(MESSAGE(i))))
                       & " but TxD carried "
                       & INTEGER'IMAGE(to_integer(unsigned(rx)))
                    SEVERITY ERROR;
            END IF;
        END LOOP;

        WAIT FOR 3 * BIT_TIME;
        IF txd /= '1' THEN
            errors := errors + 1;
            REPORT "TxD did not return to idle" SEVERITY ERROR;
        END IF;
        IF tdre /= '1' THEN
            errors := errors + 1;
            REPORT "TDRE is not '1' once everything has been sent" SEVERITY ERROR;
        END IF;

        errors := errors + cpu_errors;
        IF errors = 0 THEN
            REPORT "transmitter_tb PASSED: all " & INTEGER'IMAGE(N_BYTES) & " frames matched";
        ELSE
            REPORT "transmitter_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS pc;

END testbench;