-- receiver_tb : self-checking testbench for receiver

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY receiver_tb IS
END receiver_tb;

ARCHITECTURE testbench OF receiver_tb IS
    COMPONENT receiver
        PORT (
            i_clock     : IN  STD_LOGIC;
            i_resetBar  : IN  STD_LOGIC;
            i_bclkx8_en : IN  STD_LOGIC;
            i_rxd       : IN  STD_LOGIC;
            i_readRDR   : IN  STD_LOGIC;
            o_data      : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_rdrf      : OUT STD_LOGIC;
            o_oe        : OUT STD_LOGIC;
            o_fe        : OUT STD_LOGIC
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME    := 10 ns;
    CONSTANT TICK_DIV   : INTEGER := 4;
    CONSTANT BIT_TIME   : TIME    := CLK_PERIOD * TICK_DIV * 8;

    CONSTANT N_BYTES : INTEGER := 9;
    TYPE byte_array IS ARRAY (0 TO N_BYTES-1) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    CONSTANT MESSAGE : byte_array := (
        x"55", x"00", x"FF",
        x"4D", x"67", x"5F", x"53", x"72", x"0D"
    );

    SIGNAL clk       : STD_LOGIC := '0';
    SIGNAL resetBar  : STD_LOGIC := '0';
    SIGNAL bclkx8_en : STD_LOGIC := '0';
    SIGNAL rxd       : STD_LOGIC := '1';
    SIGNAL readRDR   : STD_LOGIC := '0';
    SIGNAL rdr       : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL rdrf, oe, fe : STD_LOGIC;
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : receiver
        PORT MAP (
            i_clock     => clk,
            i_resetBar  => resetBar,
            i_bclkx8_en => bclkx8_en,
            i_rxd       => rxd,
            i_readRDR   => readRDR,
            o_data      => rdr,
            o_rdrf      => rdrf,
            o_oe        => oe,
            o_fe        => fe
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

    -- stimulus and checks
    stimulus : PROCESS
        VARIABLE errors : INTEGER := 0;

        -- PC: one frame on RxD
        PROCEDURE send_frame (
            data     : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
            stop_bit : IN STD_LOGIC
        ) IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            WAIT FOR 3 ns;
            rxd <= '0';
            WAIT FOR BIT_TIME;
            FOR b IN 0 TO 7 LOOP
                rxd <= data(b);
                WAIT FOR BIT_TIME;
            END LOOP;
            rxd <= stop_bit;
            WAIT FOR BIT_TIME;
            rxd <= '1';
        END PROCEDURE send_frame;

        -- CPU: read RDR, clears the flags
        PROCEDURE read_rdr IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            readRDR <= '1';
            WAIT UNTIL falling_edge(clk);
            readRDR <= '0';
        END PROCEDURE read_rdr;

        -- compare RDR and the flags
        PROCEDURE check (
            what    : IN STRING;
            e_data  : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
            e_rdrf  : IN STD_LOGIC;
            e_oe    : IN STD_LOGIC;
            e_fe    : IN STD_LOGIC
        ) IS
        BEGIN
            IF rdr = e_data AND rdrf = e_rdrf AND oe = e_oe AND fe = e_fe THEN
                REPORT what & " OK: RDR = " & INTEGER'IMAGE(to_integer(unsigned(rdr)))
                       & ", RDRF = " & STD_LOGIC'IMAGE(rdrf)
                       & ", OE = " & STD_LOGIC'IMAGE(oe)
                       & ", FE = " & STD_LOGIC'IMAGE(fe);
            ELSE
                errors := errors + 1;
                REPORT what & " WRONG: RDR = " & INTEGER'IMAGE(to_integer(unsigned(rdr)))
                       & " (expected " & INTEGER'IMAGE(to_integer(unsigned(e_data))) & ")"
                       & ", RDRF = " & STD_LOGIC'IMAGE(rdrf) & " (expected " & STD_LOGIC'IMAGE(e_rdrf) & ")"
                       & ", OE = " & STD_LOGIC'IMAGE(oe) & " (expected " & STD_LOGIC'IMAGE(e_oe) & ")"
                       & ", FE = " & STD_LOGIC'IMAGE(fe) & " (expected " & STD_LOGIC'IMAGE(e_fe) & ")"
                    SEVERITY ERROR;
            END IF;
        END PROCEDURE check;
    BEGIN
        rxd      <= '1';
        resetBar <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';
        WAIT FOR 2 * BIT_TIME;

        IF rdrf /= '0' OR oe /= '0' OR fe /= '0' THEN
            errors := errors + 1;
            REPORT "A flag was set while the line was idle" SEVERITY ERROR;
        END IF;

        FOR i IN 0 TO N_BYTES-1 LOOP
            send_frame(MESSAGE(i), '1');
            check("Frame " & INTEGER'IMAGE(i), MESSAGE(i), '1', '0', '0');
            read_rdr;
            IF rdrf /= '0' THEN
                errors := errors + 1;
                REPORT "Frame " & INTEGER'IMAGE(i) & ": RDRF was not cleared by reading RDR" SEVERITY ERROR;
            END IF;
            WAIT FOR 2 * BIT_TIME;
        END LOOP;

        send_frame(x"41", '1');
        WAIT FOR 2 * BIT_TIME;
        send_frame(x"42", '1');
        check("Overrun", x"42", '1', '1', '0');
        read_rdr;
        IF rdrf /= '0' OR oe /= '0' THEN
            errors := errors + 1;
            REPORT "Overrun: flags were not cleared by reading RDR" SEVERITY ERROR;
        END IF;
        WAIT FOR 2 * BIT_TIME;

        send_frame(x"55", '0');
        check("Framing error", x"55", '1', '0', '1');

        IF errors = 0 THEN
            REPORT "receiver_tb PASSED: good frames, overrun and framing error all behaved correctly";
        ELSE
            REPORT "receiver_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;