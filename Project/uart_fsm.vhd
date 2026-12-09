-- uart_fsm : polling UART controller, sends a debug message on each light change
-- States (y2 y1 y0): A=000 init_sccr, B=001 idle_poll, C=010 wait_tdre,
--                    D=011 write_tdr, E=100 read_rdr
-- i_state_info: 00 Mg_Sr, 01 My_Sr, 10 Mr_Sg, 11 Mr_Sy

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY uart_fsm IS
    PORT (
        i_clock          : IN  STD_LOGIC;
        i_resetBar       : IN  STD_LOGIC;
        i_state_info     : IN  STD_LOGIC_VECTOR(1 DOWNTO 0);
        i_data_in        : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
        -- bus cycle of each state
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

    SIGNAL y2, y1, y0, y2b, y1b, y0b  : STD_LOGIC;
    SIGNAL int_Y2, int_Y1, int_Y0     : STD_LOGIC;
    SIGNAL st_A, st_B, st_C, st_D, st_E : STD_LOGIC;
    SIGNAL td, rd, chg, last          : STD_LOGIC;

    SIGNAL msg_sel                   : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL msg_valid                 : STD_LOGIC;
    SIGNAL start_msg                 : STD_LOGIC;
    SIGNAL byte_ctr                  : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL ctr_set                   : STD_LOGIC;

    SIGNAL s0, s1, s2, s3            : STD_LOGIC;
    SIGNAL k0, k1, k2, k3, k4, k5    : STD_LOGIC;
    SIGNAL s0v, s1v, s2v, s3v        : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL k0v, k1v, k2v, k3v, k4v, k5v : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL ch1, ch4                  : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL rom_byte, send_byte       : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL st_Dv                     : STD_LOGIC_VECTOR(7 DOWNTO 0);

    SIGNAL inv, invBar               : STD_LOGIC;
    SIGNAL is_letter, swap_case      : STD_LOGIC;
        SIGNAL is_enter, inv_en          : STD_LOGIC;

    CONSTANT CH_M  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"4D";
    CONSTANT CH_S  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"53";
    CONSTANT CH_US : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"5F";
    CONSTANT CH_CR : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"0D";
    CONSTANT CH_g  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"67";
    CONSTANT CH_y  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"79";
    CONSTANT CH_r  : STD_LOGIC_VECTOR(7 DOWNTO 0) := x"72";
BEGIN
    -- TDRE and RDRF from SCSR
    td <= i_data_in(7);
    rd <= i_data_in(6);

    -- state decode
    st_A <= y2b AND y1b AND y0b;
    st_B <= y2b AND y1b AND y0;
    st_C <= y2b AND y1  AND y0b;
    st_D <= y2b AND y1  AND y0;
    st_E <= y2  AND y1b AND y0b;

    -- next state
    int_Y2 <= st_B AND rd;
    int_Y1 <= (st_B AND (NOT rd) AND chg)
              OR (st_C)
              OR (st_D AND (NOT last));
    int_Y0 <= st_A
              OR (st_B AND (NOT rd) AND (NOT chg))
              OR (st_C AND td)
              OR (st_D AND last)
              OR st_E;

    o_select    <= NOT (y2 AND (y1 OR y0));
    o_addr(1)   <= st_A;
    o_addr(0)   <= NOT (y2 OR (y1 AND y0));
    o_rw        <= y2 OR (y1 XOR y0);

    -- message byte in D, 0x00 (the SCCR value) otherwise
    st_Dv       <= (OTHERS => st_D);
    o_data_out  <= send_byte AND st_Dv;

    o_invert <= inv;
    o_y2 <= y2;
    o_y1 <= y1;
    o_y0 <= y0;

    -- state register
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

    -- light state differs from the message sent, or no message sent yet
    chg <= (NOT msg_valid)
           OR (i_state_info(1) XOR msg_sel(1))
           OR (i_state_info(0) XOR msg_sel(0));

    start_msg <= st_B AND (NOT rd) AND chg;

    -- light state of the message in progress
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

    -- byte counter, cleared after the 6th byte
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

    -- message ROM: light state and byte number to ASCII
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

    ch1 <= (s0v AND CH_g) OR (s1v AND CH_y) OR (s2v AND CH_r) OR (s3v AND CH_r);
    ch4 <= (s0v AND CH_r) OR (s1v AND CH_r) OR (s2v AND CH_g) OR (s3v AND CH_y);

    rom_byte <= (k0v AND CH_M) OR (k1v AND ch1) OR (k2v AND CH_US)
                OR (k3v AND CH_S) OR (k4v AND ch4) OR (k5v AND CH_CR);

<<<<<<< HEAD
    ----------------------------------------------------------------------------
    -- Invert flag: every byte read from RDR (state E) toggles it.
    -- When set, the letters of the message get the case swapped (bit 5 of the
    -- ASCII code); the underscore and the carriage return are left alone.
    ----------------------------------------------------------------------------
    is_enter <= (NOT i_data_in(7)) AND (NOT i_data_in(6)) AND (NOT i_data_in(5))
                AND (NOT i_data_in(4)) AND i_data_in(3) AND i_data_in(2)
                AND (NOT i_data_in(1)) AND i_data_in(0);
    inv_en   <= st_E AND is_enter;
=======
    -- invert flag, toggled by each byte read from RDR
>>>>>>> f5059390214f814e616b7dc1791e109f66658f21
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

    -- invert swaps the case of letters
    is_letter <= NOT (k2 OR k5);
    swap_case <= inv AND is_letter;

    send_byte(7 DOWNTO 6) <= rom_byte(7 DOWNTO 6);
    send_byte(5)          <= rom_byte(5) XOR swap_case;
    send_byte(4 DOWNTO 0) <= rom_byte(4 DOWNTO 0);

END struct;