-- comparatorN_gte : N-bit comparator, o_gte = 1 when i_a >= i_b

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY comparatorN_gte IS
    GENERIC (N : INTEGER := 4);
    PORT (
        i_a   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
        i_b   : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
        o_gte : OUT STD_LOGIC
    );
END comparatorN_gte;

ARCHITECTURE structural OF comparatorN_gte IS
    SIGNAL int_bitEq : STD_LOGIC_VECTOR(N-1 DOWNTO 0);
    SIGNAL int_bitGt : STD_LOGIC_VECTOR(N-1 DOWNTO 0);
    SIGNAL int_chain : STD_LOGIC_VECTOR(N-1 DOWNTO 0);
BEGIN
    -- per-bit compare, chained from the LSB
    bits : FOR i IN 0 TO N-1 GENERATE
        int_bitEq(i) <= NOT (i_a(i) XOR i_b(i));
        int_bitGt(i) <= i_a(i) AND (NOT i_b(i));

        firstBit : IF i = 0 GENERATE
            int_chain(0) <= int_bitGt(0) OR int_bitEq(0);
        END GENERATE firstBit;

        otherBits : IF i > 0 GENERATE
            int_chain(i) <= int_bitGt(i) OR (int_bitEq(i) AND int_chain(i-1));
        END GENERATE otherBits;
    END GENERATE bits;

    o_gte <= int_chain(N-1);
END structural;