-- transmitter : UART transmitter: TDR, TSR, TX_FSM and the TDRE flag (stored as TDR full)

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY transmitter IS
    PORT (
        i_clock    : IN  STD_LOGIC;
        i_resetBar : IN  STD_LOGIC;
        i_bclk_en  : IN  STD_LOGIC;
        i_loadTDR  : IN  STD_LOGIC;
        i_data     : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
        o_tdre     : OUT STD_LOGIC;
        o_txd      : OUT STD_LOGIC
    );
END transmitter;

ARCHITECTURE structural OF transmitter IS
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

    COMPONENT shiftRegisterLoad
        GENERIC (N : INTEGER := 8);
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_load     : IN  STD_LOGIC;
            i_shift    : IN  STD_LOGIC;
            i_d        : IN  STD_LOGIC;
            i_data     : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            o_q        : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

    COMPONENT TX_FSM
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
    END COMPONENT;

    SIGNAL int_tdr, int_tsr : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL int_load_tsr, int_shift_tsr, int_set_tdre : STD_LOGIC;
    SIGNAL int_tdre, int_tdrFull, int_flagEnable     : STD_LOGIC;
BEGIN

    -- TDR
    u_tdr : regN
        GENERIC MAP (N => 8)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_load     => i_loadTDR,
            i_d        => i_data,
            o_q        => int_tdr
        );

    -- TSR, shifts in 1 for the stop bit
    u_tsr : shiftRegisterLoad
        GENERIC MAP (N => 8)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_load     => int_load_tsr,
            i_shift    => int_shift_tsr,
            i_d        => '1',
            i_data     => int_tdr,
            o_q        => int_tsr
        );

    -- transmitter control
    u_fsm : TX_FSM
        PORT MAP (
            i_clock     => i_clock,
            i_bclk_en   => i_bclk_en,
            i_resetBar  => i_resetBar,
            i_tdre      => int_tdre,
            i_tsr0      => int_tsr(0),
            o_y2        => OPEN,
            o_y1        => OPEN,
            o_y0        => OPEN,
            o_load_tsr  => int_load_tsr,
            o_shift_tsr => int_shift_tsr,
            o_set_tdre  => int_set_tdre,
            TX          => o_txd
        );

    -- TDRE: a write of TDR clears it, TX_FSM sets it
    int_flagEnable <= i_loadTDR OR int_set_tdre;

    tdreFF : enARdFF_2
        PORT MAP (
            i_resetBar => i_resetBar,
            i_d        => i_loadTDR,
            i_enable   => int_flagEnable,
            i_clock    => i_clock,
            o_q        => int_tdrFull,
            o_qBar     => int_tdre
        );

    o_tdre <= int_tdre;

END structural;