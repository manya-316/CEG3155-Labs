--------------------------------------------------------------------------------
-- top_level : debuggable traffic light controller (figure 9 of the project)
-- Ports are the ones of table 4. Blocks:
--   trafficLight : Lab 3 controller, gives the light state (state_info)
--   uart_fsm     : the "microcontroller", sends a debug message at every state
--                  change and reads the received bytes (polling)
--   uart         : registers, transmitter, receiver, baud rate generator
--
-- uart_fsm and uart are joined by the bus signals select, address, R/W and the
-- two data buses (uart_fsm writes on bus_wr, uart answers on bus_rd). IRQ is
-- not used: the FSM polls.
--
-- Everything runs on GClock (100 MHz). GReset is the active-low CPU RESETN of
-- the board, and every block takes an active-low reset, so it is used as it is.
--
-- The generics are only there to shorten the times in simulation.
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY top_level IS
    GENERIC (
        G_ONE_SECOND : POSITIVE := 100_000_000;   -- 1 Hz tick
        G_SAMPLE     : POSITIVE := 1_000_000      -- 100 Hz debouncer tick
    );
    PORT (
        GClock : IN  STD_LOGIC;
        GReset : IN  STD_LOGIC;
        SSCS   : IN  STD_LOGIC;
        SW1    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);   -- main street green time
        SW2    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);   -- side street green time
        RxD    : IN  STD_LOGIC;
        TxD    : OUT STD_LOGIC;
        MSTL   : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
        SSTL   : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
        SEG    : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);   -- bonus: seven-segment display
        AN     : OUT STD_LOGIC_VECTOR(7 DOWNTO 0)
    );
END top_level;

ARCHITECTURE structural OF top_level IS
    COMPONENT trafficLight
        GENERIC (
            G_ONE_SECOND : POSITIVE := 100_000_000;
            G_SAMPLE     : POSITIVE := 1_000_000;
            G_MT         : STD_LOGIC_VECTOR(3 DOWNTO 0) := "0011";
            G_ST         : STD_LOGIC_VECTOR(3 DOWNTO 0) := "0010"
        );
        PORT (
            i_clock      : IN  STD_LOGIC;
            i_resetBar   : IN  STD_LOGIC;
            i_msc_max    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
            i_ssc_max    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
            i_sscs       : IN  STD_LOGIC;
            o_MSTL       : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
            o_SSTL       : OUT STD_LOGIC_VECTOR(2 DOWNTO 0);
            o_state_info : OUT STD_LOGIC_VECTOR(1 DOWNTO 0);
            o_seg        : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
            o_an         : OUT STD_LOGIC_VECTOR(7 DOWNTO 0)
        );
    END COMPONENT;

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

    COMPONENT uart
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_select   : IN  STD_LOGIC;
            i_addr     : IN  STD_LOGIC_VECTOR(1 DOWNTO 0);
            i_rw       : IN  STD_LOGIC;
            i_data_in  : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_data_out : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_irq      : OUT STD_LOGIC;
            RxD        : IN  STD_LOGIC;
            TxD        : OUT STD_LOGIC
        );
    END COMPONENT;

    SIGNAL state_info       : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL bus_select, bus_rw : STD_LOGIC;
    SIGNAL bus_addr         : STD_LOGIC_VECTOR(1 DOWNTO 0);
    SIGNAL bus_wr, bus_rd   : STD_LOGIC_VECTOR(7 DOWNTO 0);   -- data bus: FSM -> UART, UART -> FSM
BEGIN
    light : trafficLight
        GENERIC MAP (
            G_ONE_SECOND => G_ONE_SECOND,
            G_SAMPLE     => G_SAMPLE
        )
        PORT MAP (
            i_clock      => GClock,
            i_resetBar   => GReset,
            i_msc_max    => SW1,
            i_ssc_max    => SW2,
            i_sscs       => SSCS,
            o_MSTL       => MSTL,
            o_SSTL       => SSTL,
            o_state_info => state_info,
            o_seg        => SEG,
            o_an         => AN
        );

    u_uart_fsm : uart_fsm
        PORT MAP (
            i_clock      => GClock,
            i_resetBar   => GReset,
            i_state_info => state_info,
            i_data_in    => bus_rd,
            o_select     => bus_select,
            o_addr       => bus_addr,
            o_rw         => bus_rw,
            o_data_out   => bus_wr,
            o_invert     => OPEN,
            o_y2         => OPEN,
            o_y1         => OPEN,
            o_y0         => OPEN
        );

    u_uart : uart
        PORT MAP (
            i_clock    => GClock,
            i_resetBar => GReset,
            i_select   => bus_select,
            i_addr     => bus_addr,
            i_rw       => bus_rw,
            i_data_in  => bus_wr,
            o_data_out => bus_rd,
            o_irq      => OPEN,
            RxD        => RxD,
            TxD        => TxD
        );

END structural;
