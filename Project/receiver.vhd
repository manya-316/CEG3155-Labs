--------------------------------------------------------------------------------
-- receiver : UART receiver (RSR + RDR + receiver control)
--
-- Puts together the three parts of the receiver from figure 3:
--   RSR    : shiftRegister (from Lab 4), the bits from RxD are shifted in here
--   RDR    : regN, holds the last byte that was received
--   RX_FSM : the controller, finds the start bit and samples the middle of
--            every bit using the x8 pulse
-- It also holds the three receiver flags that go into SCSR.
--
-- RxD goes straight into RX_FSM and RSR, as in figure 3. It is not
-- synchronized with our clock, which is why it is sampled 8 times per bit
-- and read in the middle of each bit (section 5.3 of the project). The
-- two-flip-flop synchronizer that protects against metastability is in front
-- of this module, in uart.vhd.
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY receiver IS
    PORT (
        i_clock     : IN  STD_LOGIC;
        i_resetBar  : IN  STD_LOGIC;
        i_bclkx8_en : IN  STD_LOGIC; -- 8 pulses per bit, from baudRateGen
        i_rxd       : IN  STD_LOGIC;
        i_readRDR   : IN  STD_LOGIC;   -- CPU reads RDR
        o_data      : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
        o_rdrf      : OUT STD_LOGIC;
        o_oe        : OUT STD_LOGIC;
        o_fe        : OUT STD_LOGIC
    );
END receiver;

ARCHITECTURE structural OF receiver IS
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

    COMPONENT shiftRegister
        GENERIC (N : INTEGER := 8);
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_shift    : IN  STD_LOGIC;
            i_d        : IN  STD_LOGIC;
            o_q        : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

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

    SIGNAL int_rsr : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL int_shift_rsr, int_load_rdr, int_set_rdrf, int_set_fe : STD_LOGIC;
    SIGNAL int_rdrf, int_set_oe : STD_LOGIC;
    SIGNAL int_rdrfEnable, int_oeEnable, int_feEnable : STD_LOGIC;
BEGIN

    -- Receiver control
    u_fsm : RX_FSM
        PORT MAP (
            i_clock     => i_clock,
            i_bclkx8_en => i_bclkx8_en,
            i_resetBar  => i_resetBar,
            RX          => i_rxd,
            o_y2        => OPEN,
            o_y1        => OPEN,
            o_y0        => OPEN,
            o_shift_rsr => int_shift_rsr,
            o_load_rdr  => int_load_rdr,
            o_set_rdrf  => int_set_rdrf,
            o_set_fe    => int_set_fe
        );

    -- RSR: RxD enters at the MSB. The start bit and the 8 data bits are shifted in (9 shifts), so the start bit falls off the end and the register holds the data byte.
    u_rsr : shiftRegister
        GENERIC MAP (N => 8)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_shift    => int_shift_rsr,
            i_d        => i_rxd,
            o_q        => int_rsr
        );

    -- RDR: takes the byte from RSR when the frame is complete
    u_rdr : regN
        GENERIC MAP (N => 8)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_load     => int_load_rdr,
            i_d        => int_rsr,
            o_q        => o_data
        );

    -- RDRF
    int_rdrfEnable <= int_set_rdrf OR i_readRDR;

    rdrfFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_set_rdrf,
            i_enable   => int_rdrfEnable,
            i_clock    => i_clock,
            o_q        => int_rdrf,
            o_qBar     => OPEN
        );

    -- OE: a new byte arrives, the old one is still there and is not being read on this very clock
    int_set_oe   <= int_set_rdrf AND int_rdrf AND (NOT i_readRDR);
    int_oeEnable <= int_set_oe OR i_readRDR;

    oeFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_set_oe,
            i_enable   => int_oeEnable,
            i_clock    => i_clock,
            o_q        => o_oe,
            o_qBar     => OPEN
        );

    -- FE
    int_feEnable <= int_set_fe OR i_readRDR;

    feFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => int_set_fe,
            i_enable   => int_feEnable,
            i_clock    => i_clock,
            o_q        => o_fe,
            o_qBar     => OPEN
        );

    o_rdrf <= int_rdrf;

END structural;