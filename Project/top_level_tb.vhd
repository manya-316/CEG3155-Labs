--------------------------------------------------------------------------------
-- top_level_tb : self-checking testbench for the whole design (top_level)
--
-- The testbench plays the board and the PC:
--   * 100 MHz clock, active-low reset, switches and the car sensor button
--   * "PC receive": watches TxD at 38400 baud, rebuilds every byte and groups
--     the bytes into 6-byte messages
--   * "PC send": puts one byte on RxD to test the invert function
--
-- The two generics of top_level are made much smaller so that one "second"
-- of the traffic light lasts 2 ms. Only the traffic light timing is shortened,
-- the UART still runs at the real 38400 baud.
--
-- Checks:
--   1. The first message after reset is "Mg_Sr"
--   2. Every message is one of the four valid ones, and they come in the
--      order Mg_Sr, My_Sr, Mr_Sg, Mr_Sy, Mg_Sr, ...
--   3. Each message agrees with what MSTL and SSTL show at that moment
--   4. After one byte is received on RxD, the next message has its letters
--      in the other case (for example "mY_sR")
--
-- About 35 ms of simulated time, so it takes a little while. Use "run all".
-- The run ends by itself and prints PASSED or FAILED in the console.
--
-- If your light outputs are ordered differently, change GREEN, YELLOW, RED.
--------------------------------------------------------------------------------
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

    CONSTANT CLK_PERIOD : TIME := 10 ns;                      -- 100 MHz
    CONSTANT BIT_TIME   : TIME := CLK_PERIOD * 16 * 163;      -- one bit at 38400 baud (divisor 163)

    CONSTANT SIM_SECOND : POSITIVE := 200_000;                -- clocks in one traffic light "second" (2 ms)
    CONSTANT SIM_SAMPLE : POSITIVE := 1_000;                  -- clocks between debouncer samples

    CONSTANT SEP : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"5F";     -- '_' (third character of a message)

    -- one-hot light outputs: bit 0 = green, bit 1 = yellow, bit 2 = red
    CONSTANT GREEN  : STD_LOGIC_VECTOR(2 DOWNTO 0) := "001";
    CONSTANT YELLOW : STD_LOGIC_VECTOR(2 DOWNTO 0) := "010";
    CONSTANT RED    : STD_LOGIC_VECTOR(2 DOWNTO 0) := "100";

    CONSTANT N_NORMAL : INTEGER := 6;                         -- messages checked before the invert test

    SUBTYPE byte IS STD_LOGIC_VECTOR(7 DOWNTO 0);
    TYPE byte_array IS ARRAY (0 TO 255) OF byte;

    SIGNAL clk      : STD_LOGIC := '0';
    SIGNAL resetBar : STD_LOGIC := '0';
    SIGNAL sscs     : STD_LOGIC := '0';
    SIGNAL sw1, sw2 : STD_LOGIC_VECTOR(3 DOWNTO 0) := "0010";
    SIGNAL rxd      : STD_LOGIC := '1';                       -- PC -> board, idles high
    SIGNAL txd      : STD_LOGIC;                              -- board -> PC
    SIGNAL mstl, sstl : STD_LOGIC_VECTOR(2 DOWNTO 0);
    SIGNAL seg      : STD_LOGIC_VECTOR(6 DOWNTO 0);
    SIGNAL an       : STD_LOGIC_VECTOR(7 DOWNTO 0);

    SIGNAL pc_log    : byte_array := (OTHERS => (OTHERS => '0'));   -- bytes the "PC" received
    SIGNAL pc_count  : INTEGER := 0;
    SIGNAL pc_errors : INTEGER := 0;                          -- bad start or stop bits
    SIGNAL sim_done  : BOOLEAN := FALSE;
BEGIN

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

    ----------------------------------------------------------------------------
    -- "PC receive": rebuild every byte that comes out on TxD
    ----------------------------------------------------------------------------
    pc_receive : PROCESS
        VARIABLE data : byte;
    BEGIN
        WAIT UNTIL resetBar = '1';
        LOOP
            WAIT UNTIL falling_edge(txd);            -- start bit begins
            WAIT FOR BIT_TIME / 2;                   -- middle of the start bit
            IF txd /= '0' THEN
                pc_errors <= pc_errors + 1;
            END IF;
            FOR b IN 0 TO 7 LOOP                     -- eight data bits, LSB first
                WAIT FOR BIT_TIME;
                data(b) := txd;
            END LOOP;
            WAIT FOR BIT_TIME;                       -- middle of the stop bit
            IF txd /= '1' THEN
                pc_errors <= pc_errors + 1;
            END IF;
            pc_log(pc_count) <= data;
            pc_count <= pc_count + 1;
        END LOOP;
    END PROCESS pc_receive;

    ----------------------------------------------------------------------------
    -- Stimulus and checks
    ----------------------------------------------------------------------------
    stimulus : PROCESS
        VARIABLE errors  : INTEGER := 0;
        VARIABLE checked : INTEGER := 0;             -- bytes of pc_log already checked
        VARIABLE st      : INTEGER;                  -- state the message stands for (0 to 3)
        VARIABLE prev_st : INTEGER := -1;

        -- colour letter: 'g', 'y' or 'r', upper case when inverted
        FUNCTION colour (c : CHARACTER; inv : BOOLEAN) RETURN STD_LOGIC_VECTOR IS
            VARIABLE b : byte;
        BEGIN
            b := STD_LOGIC_VECTOR(to_unsigned(CHARACTER'POS(c), 8));
            IF inv THEN
                b := b XOR x"20";
            END IF;
            RETURN b;
        END FUNCTION colour;

        -- wait for the next 6 bytes, work out which state they stand for and
        -- check the message against the lights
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

            -- which of the four messages is it?
            IF    m1 = colour('g', inv) AND m4 = colour('r', inv) THEN st := 0;   -- Mg_Sr
            ELSIF m1 = colour('y', inv) AND m4 = colour('r', inv) THEN st := 1;   -- My_Sr
            ELSIF m1 = colour('r', inv) AND m4 = colour('g', inv) THEN st := 2;   -- Mr_Sg
            ELSIF m1 = colour('r', inv) AND m4 = colour('y', inv) THEN st := 3;   -- Mr_Sy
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

            -- the lights must show the same state as the message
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

                -- the states must come in order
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

        -- "PC send": one byte on RxD at 38400 baud
        PROCEDURE pc_send (b : IN STD_LOGIC_VECTOR(7 DOWNTO 0)) IS
        BEGIN
            rxd <= '0';                              -- start bit
            WAIT FOR BIT_TIME;
            FOR i IN 0 TO 7 LOOP                     -- eight data bits, LSB first
                rxd <= b(i);
                WAIT FOR BIT_TIME;
            END LOOP;
            rxd <= '1';                              -- stop bit, then idle
            WAIT FOR BIT_TIME;
        END PROCEDURE pc_send;
    BEGIN
        sw1  <= "0010";                              -- shortest useful times
        sw2  <= "0010";
        sscs <= '1';                                 -- a car is always waiting on the side street
        rxd  <= '1';

        resetBar <= '0';
        WAIT FOR 20 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        -- Checks 1 to 3: normal messages, a bit more than one full cycle
        FOR n IN 1 TO N_NORMAL LOOP
            check_message(FALSE, "Message " & INTEGER'IMAGE(n));
        END LOOP;

        -- Check 4: one received byte inverts the next message
        WAIT FOR 3 * BIT_TIME;
        pc_send(x"69");                              -- 'i'
        check_message(TRUE, "Inverted message");

        IF pc_errors /= 0 THEN
            errors := errors + 1;
            REPORT INTEGER'IMAGE(pc_errors) & " bad start or stop bit(s) seen on TxD" SEVERITY ERROR;
        END IF;

        IF errors = 0 THEN
            REPORT "top_level_tb PASSED: " & INTEGER'IMAGE(N_NORMAL + 1)
                   & " messages correct, in order, matching the lights, and the invert works";
        ELSE
            REPORT "top_level_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;