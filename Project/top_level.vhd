-- top_level : trafficLight + uart_fsm + uart

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY top_level IS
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
    SIGNAL bus_wr, bus_rd   : STD_LOGIC_VECTOR(7 DOWNTO 0);
BEGIN
    -- traffic light, gives state_info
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

    -- polling controller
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

    -- uart on the shared bus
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
