--------------------------------------------------------------------------------
-- TX_FSM
-- Controller for the UART transmitter. It decides when to load the TSR,
-- when to shift it, and what goes out on the TX line.
--
-- Built structurally from 3 state flip-flops (enARdFF_2), a 4-bit counter to
-- count the data bits, a comparator to tell when we are on the last bit, and
-- one extra flip-flop on the TX output.
--
-- States (y2 y1 y0):
--   A = 000 : idle, TX stays high
--   B = 001 : load TSR from TDR and set TDRE (only lasts one clock)
--   C = 010 : send the start bit (TX = 0)
--   D = 011 : send the 8 data bits, LSB first (TX = TSR(0))
--   E = 100 : send the stop bit (TX = 1) and reset the bit counter
--
-- Inputs:
--   i_bclk_en : baud rate tick, one pulse per bit (not the x8 one RX uses)
--   i_tdre    : TDRE flag, 0 means there is a byte waiting in TDR
--   i_tsr0    : bit 0 of the TSR, which is the bit being sent
--
-- Outputs:
--   o_load_tsr  : loads TSR with TDR
--   o_set_tdre  : sets TDRE back to 1
--   o_shift_tsr : shifts TSR right by one, once per bit
--   TX          : the serial output
--   o_y2..o_y0  : current state, only used for simulation and debugging
--------------------------------------------------------------------------------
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

    SIGNAL y2, y1, y0, y2b, y1b, y0b : STD_LOGIC;   -- present state and its complement
    SIGNAL int_Y2, int_Y1, int_Y0    : STD_LOGIC;   -- next state
    SIGNAL B, td, bit7               : STD_LOGIC;   -- FSM inputs: baud tick, TDRE, last data bit
    SIGNAL load_tsr, shift_tsr, set_tdre, inc_ctr, rst_ctr : STD_LOGIC;   -- FSM outputs (per state)
    SIGNAL tx_next, tx_nextBar       : STD_LOGIC;   -- TX before the output flip-flop

    SIGNAL bit_ctr    : STD_LOGIC_VECTOR(3 DOWNTO 0);
    SIGNAL bit_ctr_en : STD_LOGIC;
BEGIN
    B  <= i_bclk_en;
    td <= i_tdre;

    ----------------------------------------------------------------------------
    -- Next-state equations (B = baud tick, bit7 = bit_ctr >= 7, td = TDRE)
    ----------------------------------------------------------------------------
    int_Y2 <= (y2 AND (NOT B)) OR (y1 AND y0 AND B AND bit7);
    int_Y1 <= (y1 XOR y0) OR (y0 AND ((NOT B) OR (NOT bit7)));
    int_Y0 <= (y2b AND y0b AND B AND (NOT td)) OR (y1 AND y0b AND B)
              OR (y1 AND y0 AND (NOT B)) OR (y1 AND B AND (NOT bit7));

    ----------------------------------------------------------------------------
    -- Output equations (Moore, one row of the state table per state)
    ----------------------------------------------------------------------------
    load_tsr  <= y1b AND y0;                   -- state B
    set_tdre  <= y1b AND y0;                   -- state B
    shift_tsr <= y1 AND y0;                    -- state D
    inc_ctr   <= y1 AND y0;                    -- state D
    rst_ctr   <= y2;                           -- state E
    tx_next   <= y1b OR (y0 AND i_tsr0);       -- '1' in A, B, E / '0' in C / TSR(0) in D

    -- State B lasts exactly one clock, so its two outputs are already
    -- one-clock pulses and must NOT be gated with the baud tick (the tick is
    -- low during state B, gating would block the load).
    o_load_tsr <= load_tsr;
    o_set_tdre <= set_tdre;

    -- State D lasts a whole bit period, so its actions are gated with the
    -- baud tick to happen once per bit.
    o_shift_tsr <= shift_tsr AND B;
    bit_ctr_en  <= inc_ctr AND B;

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
    -- Data-bit counter and "last data bit" flag
    ----------------------------------------------------------------------------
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

    ----------------------------------------------------------------------------
    -- TX output register
    ----------------------------------------------------------------------------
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