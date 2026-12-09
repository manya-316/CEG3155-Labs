-- shiftRegisterLoad : N-bit right-shift register with parallel load

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY shiftRegisterLoad IS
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
END shiftRegisterLoad;

ARCHITECTURE structural OF shiftRegisterLoad IS
    COMPONENT enARdFF_2
        PORT (i_resetBar, i_d, i_enable, i_clock : IN STD_LOGIC;
              o_q, o_qBar : OUT STD_LOGIC);
    END COMPONENT;

    COMPONENT mux2to1N
        GENERIC (N : INTEGER := 4);
        PORT (
            i_a   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            i_b   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            i_sel : IN  STD_LOGIC;
            o_y   : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

    SIGNAL int_q       : STD_LOGIC_VECTOR(N DOWNTO 0);
    SIGNAL int_shifted : STD_LOGIC_VECTOR(N-1 DOWNTO 0);
    SIGNAL int_d       : STD_LOGIC_VECTOR(N-1 DOWNTO 0);
    SIGNAL int_enable  : STD_LOGIC;
BEGIN
    int_q(N) <= i_d;

    -- value after one right shift
    int_shifted <= int_q(N DOWNTO 1);

    -- load selects the parallel data
    loadMux : mux2to1N
        GENERIC MAP (N => N)
        PORT MAP (
            i_a   => int_shifted,
            i_b   => i_data,
            i_sel => i_load,
            o_y   => int_d
        );

    -- only changes on load or shift
    int_enable <= i_load OR i_shift;

    stages : FOR i IN N-1 DOWNTO 0 GENERATE
        stageFF : enARdFF_2
            PORT MAP (
                i_resetBar => i_resetBar,
                i_d        => int_d(i),
                i_enable   => int_enable,
                i_clock    => i_clock,
                o_q        => int_q(i),
                o_qBar     => OPEN
            );
    END GENERATE stages;

    o_q <= int_q(N-1 DOWNTO 0);
END structural;