--------------------------------------------------------------------------------
-- regN : N-bit register with load
--
-- Structural: N enARdFF_2 flip-flops sharing the clock and reset.
-- On a rising clock edge with i_load = '1' the register takes the value on
-- i_d. Otherwise it keeps its value. Reset clears it to all zeros.
--
-- Used in the UART for TDR, RDR and SCCR (N = 8).
--------------------------------------------------------------------------------
LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY regN IS
    GENERIC (N : INTEGER := 8);
    PORT (
        i_clock    : IN  STD_LOGIC;
        i_resetBar : IN  STD_LOGIC;
        i_load     : IN  STD_LOGIC;
        i_d        : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
        o_q        : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
    );
END regN;

ARCHITECTURE structural OF regN IS
    COMPONENT enARdFF_2
        PORT (i_resetBar, i_d, i_enable, i_clock : IN STD_LOGIC;
              o_q, o_qBar : OUT STD_LOGIC);
    END COMPONENT;
BEGIN
    bits : FOR i IN 0 TO N-1 GENERATE
        bitFF : enARdFF_2
            PORT MAP (
                i_resetBar => i_resetBar,
                i_d        => i_d(i),
                i_enable   => i_load,
                i_clock    => i_clock,
                o_q        => o_q(i),
                o_qBar     => OPEN
            );
    END GENERATE bits;
END structural;