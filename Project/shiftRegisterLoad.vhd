--------------------------------------------------------------------------------
-- shiftRegisterLoad : N-bit right-shift register with parallel load
--
-- Same idea as shiftRegister from Lab 4, but it can also be loaded with a
-- whole value at once. Structural: N enARdFF_2 flip-flops and one mux2to1N
-- that picks what goes into the flip-flops.
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY shiftRegisterLoad IS
    GENERIC (N : INTEGER := 8);
    PORT (
        i_clock    : IN  STD_LOGIC;
        i_resetBar : IN  STD_LOGIC;
        i_load     : IN  STD_LOGIC;
        i_shift    : IN  STD_LOGIC;
        i_d        : IN  STD_LOGIC;                        -- serial input (enters at MSB)
        i_data     : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);   -- parallel input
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

    SIGNAL int_q       : STD_LOGIC_VECTOR(N DOWNTO 0);     -- int_q(N) is the serial input
    SIGNAL int_shifted : STD_LOGIC_VECTOR(N-1 DOWNTO 0);   -- value after one shift
    SIGNAL int_d       : STD_LOGIC_VECTOR(N-1 DOWNTO 0);   -- what the flip-flops take next
    SIGNAL int_enable  : STD_LOGIC;
BEGIN
    int_q(N) <= i_d;

    -- value the register would have after shifting right by one
    int_shifted <= int_q(N DOWNTO 1);

    loadMux : mux2to1N
        GENERIC MAP (N => N)
        PORT MAP (
            i_a   => int_shifted,
            i_b   => i_data,
            i_sel => i_load,
            o_y   => int_d
        );

    -- the flip-flops only change when loading or shifting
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