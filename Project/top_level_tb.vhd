-- top_level_tb : self-checking testbench for the whole design (top_level)

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY top_level_tb IS
END top_level_tb;

ARCHITECTURE testbench OF top_level_tb IS
    COMPONENT top_level
        GENERIC (
            G_ONE_SECOND : POSITIVE := 100_000_000;
            G_SAMPLE     : POSITIVE := 1_000_000
        );
        PORT (
            GClock : IN  STD_LOGIC;
            GReset : IN  STD_LOGIC;
            SSCS   : IN  STD_LOGIC;
            SW1    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
            SW2    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
            RxD    : IN  STD_LOGIC;
            TxD    : OUT STD_LOGIC;
            MSTL   : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
            SSTL   : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
            SEG    : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
            AN     : OUT STD_LOGIC_VECTOR(7 DOWNTO 0)
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME := 10 ns;
    CONSTANT BIT_TIME   : TIME := CLK_PERIOD * 16 * 163;

    CONSTANT SIM_SECOND : POSITIVE := 200_000;
    CONSTANT SIM_SAMPLE : POSITIVE := 1_000;

    CONSTANT SEP : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"5F";

    CONSTANT GREEN  : STD_LOGIC_VECTOR(2 DOWNTO 0) := "001";
    CONSTANT YELLOW : STD_LOGIC_VECTOR(2 DOWNTO 0) := "010";
    CONSTANT RED    : STD_LOGIC_VECTOR(2 DOWNTO 0) := "100";

    CONSTANT N_NORMAL : INTEGER := 6;

    SUBTYPE byte IS STD_LOGIC_VECTOR(7 DOWNTO 0);
    TYPE byte_array IS ARRAY (0 TO 255) OF byte;

    SIGNAL clk      : STD_LOGIC := '0';
    SIGNAL resetBar : STD_LOGIC := '0';
    SIGNAL sscs     : STD_LOGIC := '0';
    SIGNAL sw1, sw2 : STD_LOGIC_VECTOR(3 DOWNTO 0) := "0010";
    SIGNAL rxd      : STD_LOGIC := '1';
    SIGNAL txd      : STD_LOGIC;
    SIGNAL mstl, sstl : STD_LOGIC_VECTOR(2 DOWNTO 0);
    SIGNAL seg      : STD_LOGIC_VECTOR(6 DOWNTO 0);
    SIGNAL an       : STD_LOGIC_VECTOR(7 DOWNTO 0);

    SIGNAL pc_log    : byte_array := (OTHERS => (OTHERS => '0'));
    SIGNAL pc_count  : INTEGER := 0;
    SIGNAL pc_errors : INTEGER := 0;
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : top_level
        GENERIC MAP (
            G_ONE_SECOND => SIM_SECOND,
            G_SAMPLE     => SIM_SAMPLE
        )
        PORT MAP (
            GClock => clk,
            GReset => resetBar,
            SSCS   => sscs,
            SW1    => sw1,
            SW2    => sw2,
            RxD    => rxd,
            TxD    => txd,
            MSTL   => mstl,
            SSTL   => sstl,
            SEG    => seg,
            AN     => an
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

    -- PC decodes TxD
    pc_receive : PROCESS
        VARIABLE data : byte;
    BEGIN
        WAIT UNTIL resetBar = '1';
        LOOP
            WAIT UNTIL falling_edge(txd);
            WAIT FOR BIT_TIME / 2;
            IF txd /= '0' THEN
                pc_errors <= pc_errors + 1;
            END IF;
            FOR b IN 0 TO 7 LOOP
                WAIT FOR BIT_TIME;
                data(b) := txd;
            END LOOP;
            WAIT FOR BIT_TIME;
            IF txd /= '1' THEN
                pc_errors <= pc_errors + 1;
            END IF;
            pc_log(pc_count) <= data;
            pc_count <= pc_count + 1;
        END LOOP;
    END PROCESS pc_receive;

    -- stimulus and checks
    stimulus : PROCESS
        VARIABLE errors  : INTEGER := 0;
        VARIABLE checked : INTEGER := 0;
        VARIABLE st      : INTEGER;
        VARIABLE prev_st : INTEGER := -1;

        FUNCTION colour (c : CHARACTER; inv : BOOLEAN) RETURN STD_LOGIC_VECTOR IS
            VARIABLE b : byte;
        BEGIN
            b := STD_LOGIC_VECTOR(to_unsigned(CHARACTER'POS(c), 8));
            IF inv THEN
                b := b XOR x"20";
            END IF;
            RETURN b;
        END FUNCTION colour;

        PROCEDURE check_message (inv : IN BOOLEAN; what : IN STRING) IS
            VARIABLE m0, m1, m2, m3, m4, m5 : byte;
            VARIABLE ok : BOOLEAN := TRUE;
            VARIABLE e_mstl, e_sstl : STD_LOGIC_VECTOR(2 DOWNTO 0);
        BEGIN
            st := -1;
            IF pc_count < checked + 6 THEN
                WAIT UNTIL pc_count >= checked + 6 FOR 60 ms;
            END IF;
            IF pc_count < checked + 6 THEN
                errors := errors + 1;
                REPORT what & ": no complete message arrived within 60 ms" SEVERITY ERROR;
                checked := pc_count;
                RETURN;
            END IF;

            m0 := pc_log(checked);     m1 := pc_log(checked + 1); m2 := pc_log(checked + 2);
            m3 := pc_log(checked + 3); m4 := pc_log(checked + 4); m5 := pc_log(checked + 5);
            checked := checked + 6;

            IF    m1 = colour('g', inv) AND m4 = colour('r', inv) THEN st := 0;
            ELSIF m1 = colour('y', inv) AND m4 = colour('r', inv) THEN st := 1;
            ELSIF m1 = colour('r', inv) AND m4 = colour('g', inv) THEN st := 2;
            ELSIF m1 = colour('r', inv) AND m4 = colour('y', inv) THEN st := 3;
            END IF;

            IF st = -1 OR m0 /= colour('M', inv) OR m2 /= SEP OR m3 /= colour('S', inv) OR m5 /= x"0D" THEN
                ok := FALSE;
                REPORT what & ": not a valid message, bytes = "
                       & INTEGER'IMAGE(to_integer(unsigned(m0))) & " "
                       & INTEGER'IMAGE(to_integer(unsigned(m1))) & " "
                       & INTEGER'IMAGE(to_integer(unsigned(m2))) & " "
                       & INTEGER'IMAGE(to_integer(unsigned(m3))) & " "
                       & INTEGER'IMAGE(to_integer(unsigned(m4))) & " "
                       & INTEGER'IMAGE(to_integer(unsigned(m5)))
                    SEVERITY ERROR;
            END IF;

            IF st /= -1 THEN
                CASE st IS
                    WHEN 0      => e_mstl := GREEN;  e_sstl := RED;
                    WHEN 1      => e_mstl := YELLOW; e_sstl := RED;
                    WHEN 2      => e_mstl := RED;    e_sstl := GREEN;
                    WHEN OTHERS => e_mstl := RED;    e_sstl := YELLOW;
                END CASE;
                IF mstl /= e_mstl OR sstl /= e_sstl THEN
                    ok := FALSE;
                    REPORT what & ": message is for state " & INTEGER'IMAGE(st + 1)
                           & " but the lights show something else" SEVERITY ERROR;
                END IF;

                IF prev_st = -1 THEN
                    IF st /= 0 THEN
                        ok := FALSE;
                        REPORT what & ": first message after reset is not Mg_Sr" SEVERITY ERROR;
                    END IF;
                ELSIF st /= (prev_st + 1) MOD 4 THEN
                    ok := FALSE;
                    REPORT what & ": state " & INTEGER'IMAGE(st + 1) & " came after state "
                           & INTEGER'IMAGE(prev_st + 1) SEVERITY ERROR;
                END IF;
                prev_st := st;
            END IF;

            IF ok THEN
                REPORT what & " OK: state " & INTEGER'IMAGE(st + 1) & " at " & TIME'IMAGE(NOW);
            ELSE
                errors := errors + 1;
            END IF;
        END PROCEDURE check_message;

        -- PC sends a byte on RxD
        PROCEDURE pc_send (b : IN STD_LOGIC_VECTOR(7 DOWNTO 0)) IS
        BEGIN
            rxd <= '0';
            WAIT FOR BIT_TIME;
            FOR i IN 0 TO 7 LOOP
                rxd <= b(i);
                WAIT FOR BIT_TIME;
            END LOOP;
            rxd <= '1';
            WAIT FOR BIT_TIME;
        END PROCEDURE pc_send;
    BEGIN
        sw1  <= "0010";
        sw2  <= "0010";
        sscs <= '1';
        rxd  <= '1';

        resetBar <= '0';
        WAIT FOR 20 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        FOR n IN 1 TO N_NORMAL LOOP
            check_message(FALSE, "Message " & INTEGER'IMAGE(n));
        END LOOP;

        WAIT FOR 3 * BIT_TIME;
        pc_send(x"69");                              -- 'i' is not Enter
        check_message(FALSE, "Message after a byte that is not Enter");

        WAIT FOR 3 * BIT_TIME;
        pc_send(x"0D");                              -- Enter
        check_message(TRUE, "Inverted message after Enter");

        IF pc_errors /= 0 THEN
            errors := errors + 1;
            REPORT INTEGER'IMAGE(pc_errors) & " bad start or stop bit(s) seen on TxD" SEVERITY ERROR;
        END IF;

        IF errors = 0 THEN
            REPORT "top_level_tb PASSED: " & INTEGER'IMAGE(N_NORMAL + 2)
                   & " messages correct, in order, matching the lights, and Enter inverts them";
        ELSE
            REPORT "top_level_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;