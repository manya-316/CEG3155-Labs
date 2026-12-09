--------------------------------------------------------------------------------
-- uart_fsm
-- The "microcontroller" of the project (UART FSM of figure 9). It sits between
-- the traffic light controller and the UART and works by polling:
--   * it sends the 6-byte debug message of the traffic light state every time
--     that state changes (and once after reset)
--   * it reads the bytes the UART receives and uses them to switch the debug
--     messages between normal and inverted (upper/lower case swapped)
--
-- Like TX_FSM and RX_FSM it is not only an FSM. Built structurally from 3 state
-- flip-flops (enARdFF_2) plus what is needed to simplify its inputs/outputs:
--   * a 4-bit counter (counter4bit) and a comparator: which byte of the message
--   * a 2-bit register (regN) and a flip-flop: the state of the traffic light
--     the message in progress belongs to, and "a message was already started"
--   * a message ROM (boolean equations): state of the light + byte -> ASCII
--   * a flip-flop for the invert flag, and the case swap that goes with it
--
-- States (y2 y1 y0):             bus cycle that the state does
--   A = 000 : init_sccr            write SCCR (addr 11), value 0x00 = no
--                                  interrupts (polling), SEL = 000 = 38400 baud
--   B = 001 : idle_poll            read SCSR  (addr 01), look at RDRF and at
--                                  the traffic light state
--   C = 010 : wait_tdre            read SCSR  (addr 01), look at TDRE
--   D = 011 : write_tdr            write TDR  (addr 00) with the next byte
--   E = 100 : read_rdr             read RDR   (addr 00), toggles the invert flag
--
-- Transitions:
--   A -> B  always
--   B -> E  RDRF = 1                      (received bytes have priority)
--   B -> C  RDRF = 0 and the traffic light state changed
--   B -> B  otherwise
--   C -> D  TDRE = 1, C -> C otherwise
--   D -> B  that was the 6th byte, D -> C otherwise
--   E -> B  always
--   The 3 unused codes (101, 110, 111) go to A.
--
-- Inputs:
--   i_state_info : traffic light state, 2 bits
--                    00 = Mg_Sr, 01 = My_Sr, 10 = Mr_Sg, 11 = Mr_Sy
--   i_data_in    : data bus coming from the UART. The UART must answer the
--                  address of the current state in the SAME clock cycle (read
--                  mux, no wait states). Bit 7 is TDRE and bit 6 is RDRF
--                  when SCSR is read (figure 3).
--
-- Outputs (the bus cycle, given by the state):
--   o_select     : UARTSelect, '1' in every valid state
--   o_addr       : ADDR[1:0]
--   o_rw         : '1' = read, '0' = write
--   o_data_out   : byte to write: the message byte in D, 0x00 (SCCR) in A
--   o_invert     : invert flag, only used for simulation and debugging
--   o_y2..o_y0   : current state, only used for simulation and debugging
--
-- The IRQ signal is not used, this is the polling-mode of section 6.2.2.
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY uart_fsm IS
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
END uart_fsm;

ARCHITECTURE struct OF uart_fsm IS
    COMPONENT enARdFF_2
        PORT (i_resetBar, i_d, i_enable, i_clock : IN STD_LOGIC;
              o_q, o_qBar : OUT STD_LOGIC);
    END COMPONENT;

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

    COMPONENT comparatorN_gte
        GENERIC (N : INTEGER := 4);
        PORT (
            i_a   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            i_b   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            o_gte : OUT STD_LOGIC
        );
    END COMPONENT;

    COMPONENT counter4bit
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_set      : IN  STD_LOGIC;
            i_enable   : IN  STD_LOGIC;
            o_count    : OUT STD_LOGIC_VECTOR(3 DOWNTO 0)
        );
    END COMPONENT;

    SIGNAL y2, y1, y0, y2b, y1b, y0b  : STD_LOGIC;   -- present state and its complement
    SIGNAL int_Y2, int_Y1, int_Y0     : STD_LOGIC;   -- next state
    SIGNAL st_A, st_B, st_C, st_D, st_E : STD_LOGIC; -- one line per state
    SIGNAL td, rd, chg, last          : STD_LOGIC;   -- FSM inputs: TDRE, RDRF, light state changed, 6th byte

    -- message in progress
    SIGNAL msg_sel                   : STD_LOGIC_VECTOR(1 DOWNTO 0);   -- light state of the message being sent
    SIGNAL msg_valid                 : STD_LOGIC;                      -- a message was started since reset
    SIGNAL start_msg                 : STD_LOGIC;                      -- B -> C: starts a message
    SIGNAL byte_ctr                  : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL ctr_set                   : STD_LOGIC;

    -- message ROM
    SIGNAL s0, s1, s2, s3            : STD_LOGIC;                      -- decoded msg_sel
    SIGNAL k0, k1, k2, k3, k4, k5    : STD_LOGIC;                      -- decoded byte number
    SIGNAL s0v, s1v, s2v, s3v        : STD_LOGIC_VECTOR(7 DOWNTO 0);   -- the same, repeated on 8 bits
    SIGNAL k0v, k1v, k2v, k3v, k4v, k5v : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL ch1, ch4                  : STD_LOGIC_VECTOR(7 DOWNTO 0);   -- bytes that depend on the light state
    SIGNAL rom_byte, send_byte       : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL st_Dv                     : STD_LOGIC_VECTOR(7 DOWNTO 0);   -- st_D repeated on 8 bits

    -- invert flag
    SIGNAL inv, invBar               : STD_LOGIC;
    SIGNAL is_letter, swap_case      : STD_LOGIC;
        SIGNAL is_enter, inv_en          : STD_LOGIC;

    -- ASCII of the debug messages "Mg_Sr", "My_Sr", "Mr_Sg", "Mr_Sy" + CR
    CONSTANT CH_M  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"4D";   -- 'M'
    CONSTANT CH_S  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"53";   -- 'S'
    CONSTANT CH_US : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"5F";   -- '_'
    CONSTANT CH_CR : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"0D";   -- carriage return
    CONSTANT CH_g  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"67";   -- 'g'
    CONSTANT CH_y  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"79";   -- 'y'
    CONSTANT CH_r  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"72";   -- 'r'
BEGIN
    td <= i_data_in(7);     -- TDRE, valid when SCSR is read (states B and C)
    rd <= i_data_in(6);     -- RDRF

    ----------------------------------------------------------------------------
    -- State decoding
    ----------------------------------------------------------------------------
    st_A <= y2b AND y1b AND y0b;
    st_B <= y2b AND y1b AND y0;
    st_C <= y2b AND y1  AND y0b;
    st_D <= y2b AND y1  AND y0;
    st_E <= y2  AND y1b AND y0b;

    ----------------------------------------------------------------------------
    -- Next-state equations (td = TDRE, rd = RDRF, chg = light state changed,
    -- last = byte 6 is being written)
    ----------------------------------------------------------------------------
    int_Y2 <= st_B AND rd;                                         -- B -> E
    int_Y1 <= (st_B AND (NOT rd) AND chg)                          -- B -> C
              OR (st_C)                                            -- C -> C, D
              OR (st_D AND (NOT last));                            -- D -> C
    int_Y0 <= st_A                                                 -- A -> B
              OR (st_B AND (NOT rd) AND (NOT chg))                 -- B -> B
              OR (st_C AND td)                                     -- C -> D
              OR (st_D AND last)                                   -- D -> B
              OR st_E;                                             -- E -> B

    ----------------------------------------------------------------------------
    -- Output equations (Moore): bus cycle of each state
    --              select  addr  rw
    --   A init       1      11    0
    --   B idle       1      01    1
    --   C wait       1      01    1
    --   D write      1      00    0
    --   E read       1      00    1
    ----------------------------------------------------------------------------
    o_select    <= NOT (y2 AND (y1 OR y0));                        -- 0 only in the unused codes
    o_addr(1)   <= st_A;
    o_addr(0)   <= NOT (y2 OR (y1 AND y0));                        -- 0 in D and E
    o_rw        <= y2 OR (y1 XOR y0);                              -- 1 in B, C and E

    -- TDR gets the message byte in D. In A the same output is 0x00, which is
    -- the value written to SCCR.
    st_Dv       <= (OTHERS => st_D);
    o_data_out  <= send_byte AND st_Dv;

    o_invert <= inv;
    o_y2 <= y2;
    o_y1 <= y1;
    o_y0 <= y0;

    ----------------------------------------------------------------------------
    -- State register
    ----------------------------------------------------------------------------
    stateFF2 : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_Y2,
            i_enable   => '1',
            i_clock    => i_clock,
            o_q        => y2,
            o_qBar     => y2b
        );

    stateFF1 : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_Y1,
            i_enable   => '1',
            i_clock    => i_clock,
            o_q        => y1,
            o_qBar     => y1b
        );

    stateFF0 : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_Y0,
            i_enable   => '1',
            i_clock    => i_clock,
            o_q        => y0,
            o_qBar     => y0b
        );

    ----------------------------------------------------------------------------
    -- Traffic light state change detection
    -- msg_sel keeps the light state of the message being sent, so the 6 bytes
    -- always belong together even if the light changes in the middle. It is
    -- loaded when a message starts (B -> C). msg_valid is 0 after reset, which
    -- makes the first message go out without a state change.
    ----------------------------------------------------------------------------
    chg <= (NOT msg_valid)
           OR (i_state_info(1) XOR msg_sel(1))
           OR (i_state_info(0) XOR msg_sel(0));

    start_msg <= st_B AND (NOT rd) AND chg;

    u_msg_sel : regN
        GENERIC MAP (N => 2)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_load     => start_msg,
            i_d        => i_state_info,
            o_q        => msg_sel
        );

    validFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => '1',
            i_enable   => start_msg,
            i_clock    => i_clock,
            o_q        => msg_valid,
            o_qBar     => OPEN
        );

    ----------------------------------------------------------------------------
    -- Byte counter and "last byte" flag
    -- State D lasts one clock, so the counter goes up once per byte written.
    -- On the 6th byte (index 5) it is cleared instead, ready for the next message.
    ----------------------------------------------------------------------------
    ctr_set <= st_D AND last;

    u_byte_ctr : counter4bit
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_set      => ctr_set,
            i_enable   => st_D,
            o_count    => byte_ctr
        );

    u_byte_comp5 : comparatorN_gte
        GENERIC MAP (N => 4)
        PORT MAP (
            i_a   => byte_ctr,
            i_b   => "0101",
            o_gte => last
        );

    ----------------------------------------------------------------------------
    -- Message ROM: msg_sel (which message) and byte_ctr (which byte) -> ASCII
    --   byte   0    1        2    3    4        5
    --   00     M    g        _    S    r        CR
    --   01     M    y        _    S    r        CR
    --   10     M    r        _    S    g        CR
    --   11     M    r        _    S    y        CR
    ----------------------------------------------------------------------------
    s0 <= (NOT msg_sel(1)) AND (NOT msg_sel(0));
    s1 <= (NOT msg_sel(1)) AND msg_sel(0);
    s2 <= msg_sel(1) AND (NOT msg_sel(0));
    s3 <= msg_sel(1) AND msg_sel(0);

    k0 <= (NOT byte_ctr(2)) AND (NOT byte_ctr(1)) AND (NOT byte_ctr(0));
    k1 <= (NOT byte_ctr(2)) AND (NOT byte_ctr(1)) AND byte_ctr(0);
    k2 <= (NOT byte_ctr(2)) AND byte_ctr(1) AND (NOT byte_ctr(0));
    k3 <= (NOT byte_ctr(2)) AND byte_ctr(1) AND byte_ctr(0);
    k4 <= byte_ctr(2) AND (NOT byte_ctr(1)) AND (NOT byte_ctr(0));
    k5 <= byte_ctr(2) AND (NOT byte_ctr(1)) AND byte_ctr(0);

    s0v <= (OTHERS => s0);
    s1v <= (OTHERS => s1);
    s2v <= (OTHERS => s2);
    s3v <= (OTHERS => s3);
    k0v <= (OTHERS => k0);
    k1v <= (OTHERS => k1);
    k2v <= (OTHERS => k2);
    k3v <= (OTHERS => k3);
    k4v <= (OTHERS => k4);
    k5v <= (OTHERS => k5);

    ch1 <= (s0v AND CH_g) OR (s1v AND CH_y) OR (s2v AND CH_r) OR (s3v AND CH_r);   -- main street colour
    ch4 <= (s0v AND CH_r) OR (s1v AND CH_r) OR (s2v AND CH_g) OR (s3v AND CH_y);   -- side street colour

    rom_byte <= (k0v AND CH_M) OR (k1v AND ch1) OR (k2v AND CH_US)
                OR (k3v AND CH_S) OR (k4v AND ch4) OR (k5v AND CH_CR);

    ----------------------------------------------------------------------------
    -- Invert flag: every byte read from RDR (state E) toggles it.
    -- When set, the letters of the message get the case swapped (bit 5 of the
    -- ASCII code); the underscore and the carriage return are left alone.
    ----------------------------------------------------------------------------
    is_enter <= (NOT i_data_in(7)) AND (NOT i_data_in(6)) AND (NOT i_data_in(5))
                AND (NOT i_data_in(4)) AND i_data_in(3) AND i_data_in(2)
                AND (NOT i_data_in(1)) AND i_data_in(0);
    inv_en   <= st_E AND is_enter;
    invBar <= NOT inv;

    invFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => invBar,
            i_enable   => inv_en,
            i_clock    => i_clock,
            o_q        => inv,
            o_qBar     => OPEN
        );

    is_letter <= NOT (k2 OR k5);
    swap_case <= inv AND is_letter;

    send_byte(7 DOWNTO 6) <= rom_byte(7 DOWNTO 6);
    send_byte(5)          <= rom_byte(5) XOR swap_case;
    send_byte(4 DOWNTO 0) <= rom_byte(4 DOWNTO 0);

END struct;