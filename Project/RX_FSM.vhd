-- RX_FSM : UART receiver controller, samples RX mid-bit with the x8 enable

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY RX_FSM IS
    PORT (
        i_clock        : IN STD_LOGIC;
        i_bclkx8_en    : IN STD_LOGIC;
        i_resetBar     : IN STD_LOGIC;
        RX             : IN STD_LOGIC;
        o_y2, o_y1, o_y0     : OUT STD_LOGIC;
        o_shift_rsr, o_load_rdr, o_set_rdrf, o_set_fe : OUT STD_LOGIC
    );
END RX_FSM;

architecture struct of RX_FSM is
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

    SIGNAL y2, y1, y0, y2b, y1b, y0b     : STD_LOGIC;
    SIGNAL B, bit9, clk2, clk6 : STD_LOGIC;
    SIGNAL shift_rsr, load_rdr, set_rdrf, inc_bit_ctr, rst_bit_ctr, inc_clk_ctr, rst_clk_ctr, set_fe : STD_LOGIC;
    SIGNAL int_Y2, int_Y1, int_Y0        : STD_LOGIC;

    SIGNAL clk_ctr, bit_ctr : STD_LOGIC_VECTOR(3 downto 0);
    SIGNAL clk_ctr_set, bit_ctr_set, clk_ctr_en, bit_ctr_en : STD_LOGIC;
begin

    B <= i_bclkx8_en;
    
    -- next state
    int_Y2 <= (y2 and (not B)) or (y1 and y0b) or (y2b and y1 and B) or (y1 and B and bit9) or (y1 and B and (not clk2)) or (y1 and B and (not clk6));
    int_Y1 <= (y1 and (not B)) or (y1 and y0) or (y0 and B and clk2);
    int_Y0 <= (y0 and (not B)) or (y2b and (not RX) and B) or (y2b and y0) or (y0 and (not bit9)) or (y0 and (not clk6));

    -- outputs and counter controls
    shift_rsr <= y2b and y1;
    load_rdr <= y2 and y1b;
    set_rdrf <= y2 and y1b;
    inc_bit_ctr <= y2b and y1;
    rst_bit_ctr <= y0b;
    inc_clk_ctr <= (y2 and y0) or (y1b and y0);
    rst_clk_ctr <= y0b or (y2b and y1);
    set_fe <= y2 and y1 and y0b and (not RX);

    -- counters change only on the x8 enable
    clk_ctr_set <= rst_clk_ctr and B;
    bit_ctr_set <= rst_bit_ctr and B;
    clk_ctr_en       <= inc_clk_ctr and B;
    bit_ctr_en       <= inc_bit_ctr and B;

    -- outputs follow the x8 enable
    o_shift_rsr <= B and shift_rsr;
    o_load_rdr <= B and load_rdr;
    o_set_rdrf <= B and set_rdrf;
    o_set_fe <= B and set_fe;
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

    -- x8 clock counter and bit counter
    u_clk_ctr : counter4bit 
        port map(
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_set      => clk_ctr_set,
            i_enable   => clk_ctr_en,
            o_count    => clk_ctr
        );

    u_bit_ctr : counter4bit
        port map(
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_set      => bit_ctr_set,
            i_enable   => bit_ctr_en,
            o_count    => bit_ctr
        );
    
    -- clk_ctr >= 2, clk_ctr >= 6, bit_ctr >= 9
    u_clk_comp2 : comparatorN_gte
        GENERIC MAP (N => 4)
        PORT MAP (
            i_a   => clk_ctr,
            i_b   => "0010",
            o_gte => clk2
        );

    u_clk_comp6 : comparatorN_gte
        GENERIC MAP (N => 4)
        PORT MAP (
            i_a   => clk_ctr,
            i_b   => "0110",
            o_gte => clk6
        );

    u_bit_comp9 : comparatorN_gte
        GENERIC MAP (N => 4)
        PORT MAP (
            i_a   => bit_ctr,
            i_b   => "1001",
            o_gte => bit9
        );
    
end struct;
