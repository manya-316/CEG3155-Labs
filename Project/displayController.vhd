-- displayController : two-digit seven-segment multiplexer (AN0 and AN4)

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY displayController IS
    PORT (
        i_clock    : IN  STD_LOGIC;
        i_resetBar : IN  STD_LOGIC;
        i_left     : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
        i_right    : IN  STD_LOGIC_VECTOR(3 DOWNTO 0);
        o_seg      : OUT STD_LOGIC_VECTOR(6 DOWNTO 0);
        o_an       : OUT STD_LOGIC_VECTOR(7 DOWNTO 0)
    );
END displayController;

ARCHITECTURE structural OF displayController IS
    COMPONENT counterN
        GENERIC (N : INTEGER := 4);
        PORT (i_clock, i_resetBar, i_enable, i_clear : IN STD_LOGIC;
              o_count : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0));
    END COMPONENT;
    COMPONENT dec_7seg
        PORT (i_hexDigit : IN STD_LOGIC_VECTOR(3 DOWNTO 0);
              o_segment_a, o_segment_b, o_segment_c, o_segment_d, o_segment_e,
              o_segment_f, o_segment_g : OUT STD_LOGIC);
    END COMPONENT;
    COMPONENT mux2to1N
        GENERIC (N : INTEGER := 4);
        PORT (i_a, i_b : IN STD_LOGIC_VECTOR(N-1 DOWNTO 0);
              i_sel : IN STD_LOGIC;
              o_y : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0));
    END COMPONENT;

    SIGNAL int_refresh : STD_LOGIC_VECTOR(16 DOWNTO 0);
    SIGNAL int_sel     : STD_LOGIC;
    SIGNAL int_segLeft, int_segRight : STD_LOGIC_VECTOR(6 DOWNTO 0);
BEGIN
    -- bit 16 selects the digit
    refreshCounter : counterN
        GENERIC MAP (N => 17)
        PORT MAP (i_clock, i_resetBar, '1', '0', int_refresh);

    int_sel <= int_refresh(16);

    -- segment decoders
    decLeft : dec_7seg
        PORT MAP (i_hexDigit  => i_left,
                  o_segment_a => int_segLeft(0), o_segment_b => int_segLeft(1),
                  o_segment_c => int_segLeft(2), o_segment_d => int_segLeft(3),
                  o_segment_e => int_segLeft(4), o_segment_f => int_segLeft(5),
                  o_segment_g => int_segLeft(6));

    decRight : dec_7seg
        PORT MAP (i_hexDigit  => i_right,
                  o_segment_a => int_segRight(0), o_segment_b => int_segRight(1),
                  o_segment_c => int_segRight(2), o_segment_d => int_segRight(3),
                  o_segment_e => int_segRight(4), o_segment_f => int_segRight(5),
                  o_segment_g => int_segRight(6));

    -- segments of the active digit
    segMux : mux2to1N
        GENERIC MAP (N => 7)
        PORT MAP (int_segRight, int_segLeft, int_sel, o_seg);

    -- active-low digit enables
    o_an(0)          <= int_sel;
    o_an(4)          <= NOT int_sel;
    o_an(7 DOWNTO 5) <= "111";
    o_an(3 DOWNTO 1) <= "111";
END structural;