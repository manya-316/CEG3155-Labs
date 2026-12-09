-- RX_FSM_tb

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY RX_FSM_tb IS
END RX_FSM_tb;

ARCHITECTURE testbench OF RX_FSM_tb IS
    COMPONENT RX_FSM
        PORT (
            i_clock          : IN  STD_LOGIC;
            i_bclkx8_en      : IN  STD_LOGIC;
            i_resetBar       : IN  STD_LOGIC;
            RX               : IN  STD_LOGIC;
            o_y2, o_y1, o_y0 : OUT STD_LOGIC;
            o_shift_rsr, o_load_rdr, o_set_rdrf, o_set_fe : OUT STD_LOGIC
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME    := 10 ns;
    CONSTANT TICK_DIV   : INTEGER := 4;
    CONSTANT BIT_TIME   : TIME    := CLK_PERIOD * TICK_DIV * 8;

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

    SIGNAL clk        : STD_LOGIC := '0';
    SIGNAL resetBar   : STD_LOGIC := '0';
    SIGNAL bclkx8_en  : STD_LOGIC := '0';
    SIGNAL rx         : STD_LOGIC := '1';
    SIGNAL y2, y1, y0 : STD_LOGIC;
    SIGNAL shift_rsr, load_rdr, set_rdrf, set_fe : STD_LOGIC;

    SIGNAL rsr, rdr   : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL rdrf, fe   : STD_LOGIC := '0';
    SIGNAL clr_flags  : STD_LOGIC := '0';

    SIGNAL frame_no   : INTEGER := 0;
    SIGNAL sim_done   : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : RX_FSM
        PORT MAP (
            i_clock     => clk,
            i_bclkx8_en => bclkx8_en,
            i_resetBar  => resetBar,
            RX          => rx,
            o_y2        => y2,
            o_y1        => y1,
            o_y0        => y0,
            o_shift_rsr => shift_rsr,
            o_load_rdr  => load_rdr,
            o_set_rdrf  => set_rdrf,
            o_set_fe    => set_fe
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
            count     := 0;
            bclkx8_en <= '0';
        ELSIF rising_edge(clk) THEN
            IF count = TICK_DIV-1 THEN
                count     := 0;
                bclkx8_en <= '1';
            ELSE
                count     := count + 1;
                bclkx8_en <= '0';
            END IF;
        END IF;
    END PROCESS tick_gen;

    -- model of RSR, RDR, RDRF and FE
    datapath_model : PROCESS (clk, resetBar)
    BEGIN
        IF resetBar = '0' THEN
            rsr  <= (OTHERS => '0');
            rdr  <= (OTHERS => '0');
            rdrf <= '0';
            fe   <= '0';
        ELSIF rising_edge(clk) THEN
            IF shift_rsr = '1' THEN
                rsr <= rx & rsr(7 DOWNTO 1);
            END IF;

            IF load_rdr = '1' THEN
                rdr <= rsr;
            END IF;

            IF clr_flags = '1' THEN
                rdrf <= '0';
                fe   <= '0';
            ELSE
                IF set_rdrf = '1' THEN
                    rdrf <= '1';
                END IF;
                IF set_fe = '1' THEN
                    fe <= '1';
                END IF;
            END IF;
        END IF;
    END PROCESS datapath_model;

    -- stimulus and checks
    stimulus : PROCESS
        VARIABLE errors : INTEGER := 0;

        PROCEDURE send_and_check (
            data     : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
            stop_bit : IN STD_LOGIC;
            n        : IN INTEGER
        ) IS
        BEGIN
            frame_no <= n;

            WAIT UNTIL falling_edge(clk);
            clr_flags <= '1';
            WAIT UNTIL falling_edge(clk);
            clr_flags <= '0';
            WAIT FOR 3 ns;

            rx <= '0';
            WAIT FOR BIT_TIME;
            FOR b IN 0 TO 7 LOOP
                rx <= data(b);
                WAIT FOR BIT_TIME;
            END LOOP;
            rx <= stop_bit;
            WAIT FOR BIT_TIME;
            rx <= '1';

            IF rdrf /= '1' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(n) & ": RDRF was not set" SEVERITY ERROR;
            END IF;

            IF rdr /= data THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(n) & ": sent "
                       & INTEGER'IMAGE(to_integer(unsigned(data)))
                       & " but RDR holds "
                       & INTEGER'IMAGE(to_integer(unsigned(rdr)))
                    SEVERITY ERROR;
            END IF;

            IF fe /= NOT stop_bit THEN
                errors := errors + 1;
                IF stop_bit = '1' THEN
                    REPORT "Frame " & INTEGER'IMAGE(n)
                           & ": FE was set although the stop bit was good" SEVERITY ERROR;
                ELSE
                    REPORT "Frame " & INTEGER'IMAGE(n)
                           & ": FE was not set although the stop bit was low" SEVERITY ERROR;
                END IF;
            END IF;

            IF rdrf = '1' AND rdr = data AND fe = NOT stop_bit THEN
                REPORT "Frame " & INTEGER'IMAGE(n) & " OK, byte = "
                       & INTEGER'IMAGE(to_integer(unsigned(rdr)))
                       & ", FE = " & STD_LOGIC'IMAGE(fe);
            END IF;

            WAIT FOR 2 * BIT_TIME;
        END PROCEDURE send_and_check;
    BEGIN
        rx       <= '1';
        resetBar <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';
        WAIT FOR 2 * BIT_TIME;

        IF rdrf /= '0' THEN
            errors := errors + 1;
            REPORT "RDRF was set while the line was idle" SEVERITY ERROR;
        END IF;

        FOR i IN 0 TO N_BYTES-1 LOOP
            send_and_check(MESSAGE(i), '1', i);
        END LOOP;

        send_and_check(x"55", '0', N_BYTES);

        IF errors = 0 THEN
            REPORT "RX_FSM_tb PASSED: all " & INTEGER'IMAGE(N_BYTES + 1) & " frames behaved correctly";
        ELSE
            REPORT "RX_FSM_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;