--------------------------------------------------------------------------------
-- TX_FSM_tb--
-- The testbench plays the role of everything around the FSM:
--   * a 100 MHz clock and an active-low reset
--   * a baud tick (one clock wide) every TICK_DIV clocks. A small divider is
--     used so a whole frame fits in a few microseconds of simulation.
--   * a simple model of TDR, TSR and the TDRE flag
--   * a "CPU" that writes a byte into TDR whenever TDRE = '1'
--   * a "receiver" that watches TX, samples the middle of every bit and
--     compares the byte it rebuilds with the byte that was sent
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY TX_FSM_tb IS
END TX_FSM_tb;

ARCHITECTURE testbench OF TX_FSM_tb IS
    COMPONENT TX_FSM
        PORT (
            i_clock          : IN  STD_LOGIC;
            i_bclk_en        : IN  STD_LOGIC;
            i_resetBar       : IN  STD_LOGIC;
            i_tdre           : IN  STD_LOGIC;
            i_tsr0           : IN  STD_LOGIC;
            o_y2, o_y1, o_y0 : OUT STD_LOGIC;
            o_load_tsr, o_shift_tsr, o_set_tdre : OUT STD_LOGIC;
            TX               : OUT STD_LOGIC
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME    := 10 ns;                  -- 100 MHz
    CONSTANT TICK_DIV   : INTEGER := 16;                     -- clocks per baud tick
    CONSTANT BIT_TIME   : TIME    := CLK_PERIOD * TICK_DIV;  -- one bit on TX

    CONSTANT N_BYTES : INTEGER := 9;
    TYPE byte_array IS ARRAY (0 TO N_BYTES-1) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    CONSTANT MESSAGE : byte_array := (
        x"55",          -- 'U', alternating bits (figure 2 of the project)
        x"00",          -- only the stop bit is high
        x"FF",          -- only the start bit is low
        x"4D",          -- 'M'
        x"67",          -- 'g'
        x"5F",          -- '_'
        x"53",          -- 'S'
        x"72",          -- 'r'
        x"0D"           -- carriage return
    );

    SIGNAL clk       : STD_LOGIC := '0';
    SIGNAL resetBar  : STD_LOGIC := '0';
    SIGNAL bclk_en   : STD_LOGIC := '0';
    SIGNAL tdre      : STD_LOGIC := '1';
    SIGNAL tdr, tsr  : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '1');
    SIGNAL y2, y1, y0 : STD_LOGIC;
    SIGNAL load_tsr, shift_tsr, set_tdre : STD_LOGIC;
    SIGNAL tx        : STD_LOGIC;

    SIGNAL wr        : STD_LOGIC := '0';                      -- CPU writes TDR
    SIGNAL wr_data   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');

    SIGNAL rx_byte   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');  -- last byte decoded from TX
    SIGNAL rx_count  : INTEGER := 0;                          -- frames decoded so far
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

    dut : TX_FSM
        PORT MAP (
            i_clock     => clk,
            i_bclk_en   => bclk_en,
            i_resetBar  => resetBar,
            i_tdre      => tdre,
            i_tsr0      => tsr(0),
            o_y2        => y2,
            o_y1        => y1,
            o_y0        => y0,
            o_load_tsr  => load_tsr,
            o_shift_tsr => shift_tsr,
            o_set_tdre  => set_tdre,
            TX          => tx
        );

    -- 100 MHz clock, stops when the test is finished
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

    -- Baud tick: high for one clock out of every TICK_DIV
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

    -- Model of TDR, TSR and TDRE (the transmitter datapath and status flag)
    datapath_model : PROCESS (clk, resetBar)
    BEGIN
        IF resetBar = '0' THEN
            tdr  <= (OTHERS => '0');
            tsr  <= (OTHERS => '1');
            tdre <= '1';
        ELSIF rising_edge(clk) THEN
            IF load_tsr = '1' THEN
                tsr <= tdr;                          -- TSR <- TDR
            ELSIF shift_tsr = '1' THEN
                tsr <= '1' & tsr(7 DOWNTO 1);        -- shift right, fill with '1'
            END IF;

            IF set_tdre = '1' THEN
                tdre <= '1';                         -- TDR is free again
            END IF;

            IF wr = '1' THEN
                tdr  <= wr_data;                     -- CPU writes a byte
                tdre <= '0';                         -- TDR is now full
            END IF;
        END IF;
    END PROCESS datapath_model;

    -- "CPU": wait for TDRE = '1', then write the next byte into TDR
    cpu : PROCESS
    BEGIN
        resetBar <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        FOR i IN 0 TO N_BYTES-1 LOOP
            WAIT UNTIL falling_edge(clk);
            WHILE tdre /= '1' LOOP
                WAIT UNTIL falling_edge(clk);
            END LOOP;
            wr_data <= MESSAGE(i);
            wr      <= '1';
            WAIT UNTIL falling_edge(clk);
            wr      <= '0';
        END LOOP;
        WAIT;
    END PROCESS cpu;

    -- "Receiver": rebuild each byte from the TX line and check it
    receiver : PROCESS
        VARIABLE data   : STD_LOGIC_VECTOR(7 DOWNTO 0);
        VARIABLE errors : INTEGER := 0;
    BEGIN
        WAIT UNTIL resetBar = '1';
        IF tx /= '1' THEN
            errors := errors + 1;
            REPORT "TX is not idle-high after reset" SEVERITY ERROR;
        END IF;

        FOR i IN 0 TO N_BYTES-1 LOOP
            WAIT UNTIL falling_edge(tx);             -- start bit begins
            WAIT FOR BIT_TIME / 2;                   -- middle of the start bit
            IF tx /= '0' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": start bit is not low" SEVERITY ERROR;
            END IF;

            FOR b IN 0 TO 7 LOOP                     -- eight data bits, LSB first
                WAIT FOR BIT_TIME;
                data(b) := tx;
            END LOOP;

            WAIT FOR BIT_TIME;                       -- middle of the stop bit
            IF tx /= '1' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": stop bit is not high" SEVERITY ERROR;
            END IF;

            rx_byte  <= data;
            rx_count <= i + 1;

            IF data = MESSAGE(i) THEN
                REPORT "Frame " & INTEGER'IMAGE(i) & " OK, byte = "
                       & INTEGER'IMAGE(to_integer(unsigned(data)));
            ELSE
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": sent "
                       & INTEGER'IMAGE(to_integer(unsigned(MESSAGE(i))))
                       & " but TX carried "
                       & INTEGER'IMAGE(to_integer(unsigned(data)))
                    SEVERITY ERROR;
            END IF;
        END LOOP;

        WAIT FOR 3 * BIT_TIME;                       -- line must stay idle afterwards
        IF tx /= '1' THEN
            errors := errors + 1;
            REPORT "TX did not return to idle" SEVERITY ERROR;
        END IF;

        IF errors = 0 THEN
            REPORT "TX_FSM_tb PASSED: all " & INTEGER'IMAGE(N_BYTES) & " frames matched";
        ELSE
            REPORT "TX_FSM_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS receiver;

END testbench;