-- uart_fsm_tb : self-checking testbench for uart_fsm, with a model of the UART bus

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY uart_fsm_tb IS
END uart_fsm_tb;

ARCHITECTURE testbench OF uart_fsm_tb IS
    COMPONENT uart_fsm
        PORT (
            i_clock          : IN  STD_LOGIC;
            i_resetBar       : IN  STD_LOGIC;
            i_state_info     : IN  STD_LOGIC_VECTOR(1 DOWNTO 0);
            i_data_in        : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_select         : OUT STD_LOGIC;
            o_addr           : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
            o_rw             : OUT STD_LOGIC;
            o_data_out       : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_invert         : OUT STD_LOGIC;
            o_y2, o_y1, o_y0 : OUT STD_LOGIC
        );
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME    := 10 ns;
    CONSTANT TDRE_DELAY : INTEGER := 12;

    CONSTANT SEP : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"5F";

    SUBTYPE byte IS STD_LOGIC_VECTOR(7 DOWNTO 0);
    TYPE byte_array IS ARRAY (0 TO 127) OF byte;

    SIGNAL clk        : STD_LOGIC := '0';
    SIGNAL resetBar   : STD_LOGIC := '0';
    SIGNAL state_info : STD_LOGIC_VECTOR(1 DOWNTO 0) := "00";
    SIGNAL bus_rd     : byte;
    SIGNAL bus_wr     : byte;
    SIGNAL sel, rw    : STD_LOGIC;
    SIGNAL addr       : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL invert     : STD_LOGIC;
    SIGNAL y2, y1, y0 : STD_LOGIC;

    SIGNAL tdre       : STD_LOGIC := '1';
    SIGNAL rdrf       : STD_LOGIC := '0';
    SIGNAL rdr        : byte := (OTHERS => '0');
    SIGNAL scsr       : byte;
    SIGNAL rx_arrive  : STD_LOGIC := '0';
    SIGNAL rx_value   : byte := (OTHERS => '0');

    SIGNAL tx_log       : byte_array := (OTHERS => (OTHERS => '0'));
    SIGNAL tx_count     : INTEGER := 0;
    SIGNAL sccr_writes  : INTEGER := 0;
    SIGNAL sccr_value   : byte := (OTHERS => '1');
    SIGNAL rdr_reads    : INTEGER := 0;
    SIGNAL busy_writes  : INTEGER := 0;

    SIGNAL sim_done   : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : uart_fsm
        PORT MAP (
            i_clock      => clk,
            i_resetBar   => resetBar,
            i_state_info => state_info,
            i_data_in    => bus_rd,
            o_select     => sel,
            o_addr       => addr,
            o_rw         => rw,
            o_data_out   => bus_wr,
            o_invert     => invert,
            o_y2         => y2,
            o_y1         => y1,
            o_y0         => y0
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

    -- UART model, read side
    scsr <= tdre & rdrf & "000000";

    bus_rd <= scsr WHEN (sel = '1' AND rw = '1' AND addr = "01") ELSE
              rdr  WHEN (sel = '1' AND rw = '1' AND addr = "00") ELSE
              x"00";

    -- UART model, write side and flags
    uart_model : PROCESS (clk, resetBar)
        VARIABLE busy : INTEGER := 0;
    BEGIN
        IF resetBar = '0' THEN
            tdre <= '1';
            rdrf <= '0';
            busy := 0;
        ELSIF rising_edge(clk) THEN

            IF busy > 0 THEN
                busy := busy - 1;
                IF busy = 0 THEN
                    tdre <= '1';
                END IF;
            END IF;

            IF sel = '1' AND rw = '0' AND addr = "00" THEN
                IF tdre = '0' THEN
                    busy_writes <= busy_writes + 1;
                END IF;
                tx_log(tx_count) <= bus_wr;
                tx_count <= tx_count + 1;
                tdre <= '0';
                busy := TDRE_DELAY;
            END IF;

            IF sel = '1' AND rw = '0' AND addr(1) = '1' THEN
                sccr_writes <= sccr_writes + 1;
                sccr_value  <= bus_wr;
            END IF;

            IF sel = '1' AND rw = '1' AND addr = "00" THEN
                rdr_reads <= rdr_reads + 1;
                rdrf <= '0';
            END IF;

            IF rx_arrive = '1' THEN
                rdr  <= rx_value;
                rdrf <= '1';
            END IF;
        END IF;
    END PROCESS uart_model;

    -- stimulus and checks
    stimulus : PROCESS
        VARIABLE errors   : INTEGER := 0;
        VARIABLE checked  : INTEGER := 0;
        VARIABLE n_before : INTEGER;

        FUNCTION msg_byte (st : STD_LOGIC_VECTOR(1 DOWNTO 0); k : INTEGER; inv : BOOLEAN)
            RETURN STD_LOGIC_VECTOR IS
            VARIABLE b : byte;
        BEGIN
            CASE k IS
                WHEN 0 => b := x"4D";
                WHEN 1 =>
                    IF    st = "00" THEN b := x"67";
                    ELSIF st = "01" THEN b := x"79";
                    ELSE                 b := x"72";
                    END IF;
                WHEN 2 => b := SEP;
                WHEN 3 => b := x"53";
                WHEN 4 =>
                    IF    st = "10" THEN b := x"67";
                    ELSIF st = "11" THEN b := x"79";
                    ELSE                 b := x"72";
                    END IF;
                WHEN OTHERS => b := x"0D";
            END CASE;
            IF inv AND k /= 2 AND k /= 5 THEN
                b := b XOR x"20";
            END IF;
            RETURN b;
        END FUNCTION msg_byte;

        PROCEDURE expect_message (
            st   : IN STD_LOGIC_VECTOR(1 DOWNTO 0);
            inv  : IN BOOLEAN;
            what : IN STRING
        ) IS
            VARIABLE ok : BOOLEAN := TRUE;
        BEGIN
            IF tx_count < checked + 6 THEN
                WAIT UNTIL tx_count >= checked + 6 FOR 2000 * CLK_PERIOD;
            END IF;
            IF tx_count < checked + 6 THEN
                errors := errors + 1;
                REPORT what & ": message not sent (only "
                       & INTEGER'IMAGE(tx_count - checked) & " of 6 bytes)" SEVERITY ERROR;
                checked := tx_count;
            ELSE
                FOR k IN 0 TO 5 LOOP
                    IF tx_log(checked + k) /= msg_byte(st, k, inv) THEN
                        ok := FALSE;
                        REPORT what & ": byte " & INTEGER'IMAGE(k) & " is "
                               & INTEGER'IMAGE(to_integer(unsigned(tx_log(checked + k))))
                               & ", expected "
                               & INTEGER'IMAGE(to_integer(unsigned(msg_byte(st, k, inv))))
                            SEVERITY ERROR;
                    END IF;
                END LOOP;
                checked := checked + 6;
                IF ok THEN
                    REPORT what & " OK";
                ELSE
                    errors := errors + 1;
                END IF;
            END IF;
        END PROCEDURE expect_message;

        PROCEDURE expect (ok : IN BOOLEAN; what : IN STRING) IS
        BEGIN
            IF ok THEN
                REPORT what & " OK";
            ELSE
                errors := errors + 1;
                REPORT what & " WRONG" SEVERITY ERROR;
            END IF;
        END PROCEDURE expect;

        PROCEDURE receive_byte (b : IN STD_LOGIC_VECTOR(7 DOWNTO 0)) IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            rx_value  <= b;
            rx_arrive <= '1';
            WAIT UNTIL falling_edge(clk);
            rx_arrive <= '0';
            WAIT UNTIL rdrf = '0' FOR 200 * CLK_PERIOD;
            WAIT UNTIL falling_edge(clk);
        END PROCEDURE receive_byte;
    BEGIN

        state_info <= "00";
        resetBar   <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        expect_message("00", FALSE, "After reset, message for state 00 (Mg_Sr)");
        expect(sccr_writes = 1 AND sccr_value = x"00", "SCCR written once with 0x00");

        n_before := tx_count;
        WAIT FOR 300 * CLK_PERIOD;
        expect(tx_count = n_before, "No message while the light state is unchanged");

        WAIT UNTIL falling_edge(clk);
        state_info <= "01";
        expect_message("01", FALSE, "Message for state 01 (My_Sr)");
        WAIT UNTIL falling_edge(clk);
        state_info <= "10";
        expect_message("10", FALSE, "Message for state 10 (Mr_Sg)");
        WAIT UNTIL falling_edge(clk);
        state_info <= "11";
        expect_message("11", FALSE, "Message for state 11 (Mr_Sy)");

        WAIT UNTIL falling_edge(clk);
        state_info <= "00";
        WAIT UNTIL tx_count >= checked + 2 FOR 2000 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        state_info <= "01";
        expect_message("00", FALSE, "Change during a message: old message is finished");
        expect_message("01", FALSE, "Change during a message: new message follows");

        WAIT FOR 100 * CLK_PERIOD;
        receive_byte(x"69");                                         -- 'i' is not Enter
        expect(rdr_reads = 1, "Received byte was read from RDR");
        expect(invert = '0', "Invert flag stays '0' after a byte that is not Enter");
        receive_byte(x"0D");                                         -- Enter
        expect(rdr_reads = 2, "Enter was read from RDR");
        expect(invert = '1', "Invert flag is '1' after Enter");
        WAIT UNTIL falling_edge(clk);
        state_info <= "10";
        expect_message("10", TRUE, "Inverted message for state 10 (mR_sG)");

        receive_byte(x"0D");
        expect(invert = '0', "Invert flag is back to '0' after a second Enter");
        WAIT UNTIL falling_edge(clk);
        state_info <= "11";
        expect_message("11", FALSE, "Normal message again for state 11 (Mr_Sy)");

        expect(busy_writes = 0, "TDR never written while TDRE = '0'");
        WAIT FOR 300 * CLK_PERIOD;
        expect(tx_count = checked, "No extra bytes were sent");

        IF errors = 0 THEN
            REPORT "uart_fsm_tb PASSED";
        ELSE
            REPORT "uart_fsm_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;