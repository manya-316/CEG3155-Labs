--------------------------------------------------------------------------------
-- uart_fsm_tb
-- The testbench plays the role of everything around the UART FSM:
--   * a 100 MHz clock and an active-low reset
--   * a model of the UART seen from the bus: address decoding (table 3),
--     TDR, RDR, SCCR and the TDRE / RDRF flags. TDRE is '1' after reset, goes
--     to '0' when TDR is written, and comes back to '1' TX_DELAY clocks later
--     (the transmitter taking the byte). Every byte that leaves TDR is logged.
--   * the traffic light, driving state_info
--   * a "sender" that gives the UART a received byte (RDR loaded, RDRF = 1)
--
-- The testbench checks that
--   * SCCR is written once, with 0x00
--   * after reset, and after every change of state_info, the right 6-byte
--     message is sent, and nothing is sent while the state stays the same
--   * a received byte is read (RDRF cleared) and toggles the invert flag, and
--     the messages that follow have the case of their letters swapped
--   * a change of state_info in the middle of a message does not corrupt it:
--     that message is finished, then the new one is sent
--------------------------------------------------------------------------------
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

    CONSTANT CLK_PERIOD : TIME    := 10 ns;      -- 100 MHz
    CONSTANT TX_DELAY   : INTEGER := 20;         -- clocks the transmitter model needs per byte
    CONSTANT MSG_TIMEOUT : TIME   := 20 us;      -- plenty for 6 bytes

    TYPE byte_array IS ARRAY (0 TO 63) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    TYPE msg_array  IS ARRAY (0 TO 3) OF STRING(1 TO 6);
    CONSTANT MESSAGES : msg_array := (
        "Mg Sr" & CR,       -- state_info = 00
        "My Sr" & CR,       -- state_info = 01
        "Mr Sg" & CR,       -- state_info = 10
        "Mr Sy" & CR        -- state_info = 11
    );

    SIGNAL clk        : STD_LOGIC := '0';
    SIGNAL resetBar   : STD_LOGIC := '0';
    SIGNAL state_info : STD_LOGIC_VECTOR(1 DOWNTO 0) := "00";
    SIGNAL data_in    : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL sel        : STD_LOGIC;
    SIGNAL addr       : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL rw         : STD_LOGIC;
    SIGNAL data_out   : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL invert     : STD_LOGIC;
    SIGNAL y2, y1, y0 : STD_LOGIC;

    -- UART model
    SIGNAL tdr, rdr, sccr : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL tdre, rdrf     : STD_LOGIC := '1';
    SIGNAL tx_cnt         : INTEGER := 0;                  -- clocks since TDR was written
    SIGNAL tx_log         : byte_array := (OTHERS => (OTHERS => '0'));
    SIGNAL tx_count       : INTEGER := 0;                  -- bytes sent so far
    SIGNAL sccr_writes    : INTEGER := 0;
    SIGNAL rx_push        : STD_LOGIC := '0';              -- gives the UART a received byte
    SIGNAL rx_byte        : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');

    SIGNAL sim_done   : BOOLEAN := FALSE;
BEGIN

    dut : uart_fsm
        PORT MAP (
            i_clock      => clk,
            i_resetBar   => resetBar,
            i_state_info => state_info,
            i_data_in    => data_in,
            o_select     => sel,
            o_addr       => addr,
            o_rw         => rw,
            o_data_out   => data_out,
            o_invert     => invert,
            o_y2         => y2,
            o_y1         => y1,
            o_y0         => y0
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

    -- Read side of the address decoder (table 3): data is there in the same
    -- clock cycle as the address
    data_in <= rdr                                  WHEN addr = "00" ELSE   -- DATA BUS <- RDR
               tdre & rdrf & "000000"               WHEN addr = "01" ELSE   -- DATA BUS <- SCSR
               sccr                                 WHEN addr = "11" ELSE   -- DATA BUS <- SCCR
               x"00";

    -- Write side of the address decoder, flags, and the transmitter
    uart_model : PROCESS (clk, resetBar)
    BEGIN
        IF resetBar = '0' THEN
            tdr        <= (OTHERS => '0');
            rdr        <= (OTHERS => '0');
            sccr       <= (OTHERS => '0');
            tdre       <= '1';
            rdrf       <= '0';
            tx_cnt     <= 0;
            tx_count   <= 0;
            sccr_writes <= 0;
        ELSIF rising_edge(clk) THEN
            -- transmitter: TDR -> TSR some clocks after TDR was written
            IF tdre = '0' THEN
                IF tx_cnt = TX_DELAY THEN
                    tx_log(tx_count) <= tdr;
                    tx_count         <= tx_count + 1;
                    tdre             <= '1';
                    tx_cnt           <= 0;
                ELSE
                    tx_cnt <= tx_cnt + 1;
                END IF;
            END IF;

            -- CPU reads RDR: RDRF goes back to 0
            IF sel = '1' AND rw = '1' AND addr = "00" THEN
                rdrf <= '0';
            END IF;

            -- receiver gives a new byte
            IF rx_push = '1' THEN
                rdr  <= rx_byte;
                rdrf <= '1';
            END IF;

            -- CPU writes
            IF sel = '1' AND rw = '0' THEN
                IF addr = "00" THEN                 -- TDR <- DATA BUS, TDRE <- 0
                    tdr    <= data_out;
                    tdre   <= '0';
                    tx_cnt <= 0;
                ELSIF addr = "11" THEN              -- SCCR <- DATA BUS
                    sccr        <= data_out;
                    sccr_writes <= sccr_writes + 1;
                END IF;
            END IF;
        END IF;
    END PROCESS uart_model;

    -- Stimulus and checker
    stimulus : PROCESS
        VARIABLE errors : INTEGER := 0;

        -- ASCII code of one character of an expected message
        FUNCTION expected_byte (
            msg : INTEGER;
            k   : INTEGER;
            inv : BOOLEAN
        ) RETURN STD_LOGIC_VECTOR IS
            VARIABLE c : CHARACTER := MESSAGES(msg)(k + 1);
            VARIABLE b : STD_LOGIC_VECTOR(7 DOWNTO 0);
        BEGIN
            b := STD_LOGIC_VECTOR(TO_UNSIGNED(CHARACTER'POS(c), 8));
            IF inv AND ((c >= 'A' AND c <= 'Z') OR (c >= 'a' AND c <= 'z')) THEN
                b(5) := NOT b(5);                   -- swap the case
            END IF;
            RETURN b;
        END FUNCTION expected_byte;

        -- Wait for the message whose first byte is number first, and check it
        PROCEDURE check_msg (
            first : IN INTEGER;
            msg   : IN INTEGER;
            inv   : IN BOOLEAN;
            name  : IN STRING
        ) IS
            VARIABLE ok : BOOLEAN := TRUE;
        BEGIN
            IF tx_count < first + 6 THEN
                WAIT UNTIL tx_count >= first + 6 FOR MSG_TIMEOUT;
            END IF;

            IF tx_count < first + 6 THEN
                errors := errors + 1;
                REPORT name & ": message was not sent in time" SEVERITY ERROR;
            ELSE
                FOR k IN 0 TO 5 LOOP
                    IF tx_log(first + k) /= expected_byte(msg, k, inv) THEN
                        ok     := FALSE;
                        errors := errors + 1;
                        REPORT name & ": byte " & INTEGER'IMAGE(k) & " is "
                               & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(tx_log(first + k))))
                               & ", expected "
                               & INTEGER'IMAGE(TO_INTEGER(UNSIGNED(expected_byte(msg, k, inv))))
                            SEVERITY ERROR;
                    END IF;
                END LOOP;
                IF ok THEN
                    REPORT name & " OK";
                END IF;
            END IF;
        END PROCEDURE check_msg;

        -- Nothing must be sent for a while
        PROCEDURE check_quiet (
            name : IN STRING
        ) IS
            VARIABLE before : INTEGER := tx_count;
        BEGIN
            WAIT FOR 300 * CLK_PERIOD;
            IF tx_count /= before THEN
                errors := errors + 1;
                REPORT name & ": bytes were sent while the state did not change" SEVERITY ERROR;
            END IF;
        END PROCEDURE check_quiet;

        -- The receiver gives a byte to the UART, the FSM must read it
        PROCEDURE receive_byte (
            data : IN STD_LOGIC_VECTOR(7 DOWNTO 0);
            inv  : IN STD_LOGIC;                    -- expected invert flag afterwards
            name : IN STRING
        ) IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            rx_byte <= data;
            rx_push <= '1';
            WAIT UNTIL falling_edge(clk);
            rx_push <= '0';
            WAIT FOR 20 * CLK_PERIOD;

            IF rdrf /= '0' THEN
                errors := errors + 1;
                REPORT name & ": RDRF was not cleared, RDR was not read" SEVERITY ERROR;
            END IF;
            IF invert /= inv THEN
                errors := errors + 1;
                REPORT name & ": invert flag is wrong" SEVERITY ERROR;
            END IF;
        END PROCEDURE receive_byte;

        PROCEDURE set_state (
            s : IN STD_LOGIC_VECTOR(1 DOWNTO 0)
        ) IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            state_info <= s;
        END PROCEDURE set_state;
    BEGIN
        resetBar   <= '0';
        state_info <= "00";
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        -- 1. after reset: SCCR init, then the first message without any change
        check_msg(0, 0, FALSE, "after reset, Mg Sr");
        IF sccr /= x"00" OR sccr_writes /= 1 THEN
            errors := errors + 1;
            REPORT "SCCR must be written exactly once, with 0x00" SEVERITY ERROR;
        END IF;
        check_quiet("after the first message");

        -- 2. one message per state change
        set_state("01");
        check_msg(6, 1, FALSE, "My Sr");
        check_quiet("after My Sr");

        set_state("10");
        check_msg(12, 2, FALSE, "Mr Sg");
        set_state("11");
        check_msg(18, 3, FALSE, "Mr Sy");
        check_quiet("after Mr Sy");

        -- 3. a received byte switches to inverted messages
        receive_byte(x"41", '1', "first received byte");
        check_quiet("after the first received byte");     -- reading does not send anything
        set_state("00");
        check_msg(24, 0, TRUE, "inverted Mg Sr");

        -- 4. and another one switches back
        receive_byte(x"0D", '0', "second received byte");
        set_state("01");
        check_msg(30, 1, FALSE, "My Sr, not inverted again");

        -- 5. the state changes in the middle of a message: the message that
        --    was started is finished, then the new one follows
        set_state("10");
        WAIT UNTIL tx_count >= 39;                        -- 3 bytes of Mr Sg are out
        set_state("11");
        check_msg(36, 2, FALSE, "Mr Sg interrupted by a change");
        check_msg(42, 3, FALSE, "Mr Sy after the change");
        check_quiet("at the end");

        IF errors = 0 THEN
            REPORT "uart_fsm_tb PASSED: all messages were correct";
        ELSE
            REPORT "uart_fsm_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS stimulus;

END testbench;
