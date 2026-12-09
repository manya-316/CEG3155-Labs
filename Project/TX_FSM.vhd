-- TX_FSM : UART transmitter controller
-- States (y2 y1 y0): A=000 idle, B=001 load_tsr, C=010 start, D=011 data, E=100 stop

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY TX_FSM IS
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
END TX_FSM;

ARCHITECTURE struct OF TX_FSM IS
    COMPONENT enARdFF_2
        PORT (i_resetBar, i_d, i_enable, i_clock : IN STD_LOGIC;
              o_q, o_qBar : OUT STD_LOGIC);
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

    SIGNAL y2, y1, y0, y2b, y1b, y0b : STD_LOGIC;
    SIGNAL int_Y2, int_Y1, int_Y0    : STD_LOGIC;
    SIGNAL B, td, bit7               : STD_LOGIC;
    SIGNAL load_tsr, shift_tsr, set_tdre, inc_ctr, rst_ctr : STD_LOGIC;
    SIGNAL tx_next, tx_nextBar       : STD_LOGIC;

    SIGNAL bit_ctr    : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL bit_ctr_en : STD_LOGIC;
BEGIN
    -- inputs: baud enable, TDRE
    B  <= i_bclk_en;
    td <= i_tdre;

    -- next state
    int_Y2 <= (y2 AND (NOT B)) OR (y1 AND y0 AND B AND bit7);
    int_Y1 <= (y1 XOR y0) OR (y0 AND ((NOT B) OR (NOT bit7)));
    int_Y0 <= (y2b AND y0b AND B AND (NOT td)) OR (y1 AND y0b AND B)
              OR (y1 AND y0 AND (NOT B)) OR (y1 AND B AND (NOT bit7));

    -- outputs
    load_tsr  <= y1b AND y0;
    set_tdre  <= y1b AND y0;
    shift_tsr <= y1 AND y0;
    inc_ctr   <= y1 AND y0;
    rst_ctr   <= y2;
    tx_next   <= y1b OR (y0 AND i_tsr0);

    -- load and set last one clock, shift and count follow the baud enable
    o_load_tsr <= load_tsr;
    o_set_tdre <= set_tdre;

    o_shift_tsr <= shift_tsr AND B;
    bit_ctr_en  <= inc_ctr AND B;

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

    -- data bit counter, last bit at 7
    u_bit_ctr : counter4bit
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_set      => rst_ctr,
            i_enable   => bit_ctr_en,
            o_count    => bit_ctr
        );

    u_bit_comp7 : comparatorN_gte
        GENERIC MAP (N => 4)
        PORT MAP (
            i_a   => bit_ctr,
            i_b   => "0111",
            o_gte => bit7
        );

    -- registered TX output
    tx_nextBar <= NOT tx_next;

    txFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => tx_nextBar,
            i_enable   => '1',
            i_clock    => i_clock,
            o_q        => OPEN,
            o_qBar     => TX
        );

END struct;