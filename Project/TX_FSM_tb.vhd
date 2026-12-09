-- TX_FSM_tb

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

    CONSTANT CLK_PERIOD : TIME    := 10 ns;
    CONSTANT TICK_DIV   : INTEGER := 16;
    CONSTANT BIT_TIME   : TIME    := CLK_PERIOD * TICK_DIV;

    CONSTANT N_BYTES : INTEGER := 9;
    TYPE byte_array IS ARRAY (0 TO N_BYTES-1) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    CONSTANT MESSAGE : byte_array := (
        x"55",
        x"00",
        x"FF",
        x"4D",
        x"67",
        x"5F",
        x"53",
        x"72",
        x"0D"
    );

    SIGNAL clk       : STD_LOGIC := '0';
    SIGNAL resetBar  : STD_LOGIC := '0';
    SIGNAL bclk_en   : STD_LOGIC := '0';
    SIGNAL tdre      : STD_LOGIC := '1';
    SIGNAL tdr, tsr  : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '1');
    SIGNAL y2, y1, y0 : STD_LOGIC;
    SIGNAL load_tsr, shift_tsr, set_tdre : STD_LOGIC;
    SIGNAL tx        : STD_LOGIC;

    SIGNAL wr        : STD_LOGIC := '0';
    SIGNAL wr_data   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');

    SIGNAL rx_byte   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL rx_count  : INTEGER := 0;
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

    -- device under test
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

    -- model of TDR, TSR and TDRE
    datapath_model : PROCESS (clk, resetBar)
    BEGIN
        IF resetBar = '0' THEN
            tdr  <= (OTHERS => '0');
            tsr  <= (OTHERS => '1');
            tdre <= '1';
        ELSIF rising_edge(clk) THEN
            IF load_tsr = '1' THEN
                tsr <= tdr;
            ELSIF shift_tsr = '1' THEN
                tsr <= '1' & tsr(7 DOWNTO 1);
            END IF;

            IF set_tdre = '1' THEN
                tdre <= '1';
            END IF;

            IF wr = '1' THEN
                tdr  <= wr_data;
                tdre <= '0';
            END IF;
        END IF;
    END PROCESS datapath_model;

    -- CPU writes a byte when TDRE = 1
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

    -- PC decodes TX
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
            WAIT UNTIL falling_edge(tx);
            WAIT FOR BIT_TIME / 2;
            IF tx /= '0' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": start bit is not low" SEVERITY ERROR;
            END IF;

            FOR b IN 0 TO 7 LOOP
                WAIT FOR BIT_TIME;
                data(b) := tx;
            END LOOP;

            WAIT FOR BIT_TIME;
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

        WAIT FOR 3 * BIT_TIME;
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