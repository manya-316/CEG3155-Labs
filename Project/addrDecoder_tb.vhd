-- addrDecoder_tb

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY addrDecoder_tb IS
END addrDecoder_tb;

ARCHITECTURE testbench OF addrDecoder_tb IS
    COMPONENT addrDecoder
        PORT (
            i_select   : IN  STD_LOGIC;
            i_addr     : IN  STD_LOGIC_VECTOR(1 DOWNTO 0);
            i_rw       : IN  STD_LOGIC;
            o_readRDR  : OUT STD_LOGIC;
            o_loadTDR  : OUT STD_LOGIC;
            o_readSCSR : OUT STD_LOGIC;
            o_readSCCR : OUT STD_LOGIC;
            o_loadSCCR : OUT STD_LOGIC
        );
    END COMPONENT;

    SIGNAL sel  : STD_LOGIC := '0';
    SIGNAL addr : STD_LOGIC_VECTOR(1 DOWNTO 0) := "00";
    SIGNAL rw   : STD_LOGIC := '0';
    SIGNAL readRDR, loadTDR, readSCSR, readSCCR, loadSCCR : STD_LOGIC;

    SIGNAL outputs : STD_LOGIC_VECTOR(4 DOWNTO 0);
BEGIN

    -- device under test
    dut : addrDecoder
        PORT MAP (
            i_select   => sel,
            i_addr     => addr,
            i_rw       => rw,
            o_readRDR  => readRDR,
            o_loadTDR  => loadTDR,
            o_readSCSR => readSCSR,
            o_readSCCR => readSCCR,
            o_loadSCCR => loadSCCR
        );

    outputs <= readRDR & loadTDR & readSCSR & readSCCR & loadSCCR;

    -- every select/addr/rw combination, compared with table 3
    stimulus : PROCESS
        VARIABLE errors   : INTEGER := 0;
        VARIABLE inputs   : STD_LOGIC_VECTOR(3 DOWNTO 0);
        VARIABLE expected : STD_LOGIC_VECTOR(4 DOWNTO 0);
    BEGIN
        FOR i IN 0 TO 15 LOOP
            inputs := STD_LOGIC_VECTOR(to_unsigned(i, 4));
            sel  <= inputs(3);
            addr <= inputs(2 DOWNTO 1);
            rw   <= inputs(0);
            WAIT FOR 10 ns;

            CASE inputs IS
                WHEN "1001" => expected := "10000";
                WHEN "1000" => expected := "01000";
                WHEN "1011" => expected := "00100";
                WHEN "1010" => expected := "00000";
                WHEN "1101" => expected := "00010";
                WHEN "1111" => expected := "00010";
                WHEN "1100" => expected := "00001";
                WHEN "1110" => expected := "00001";
                WHEN OTHERS => expected := "00000";
            END CASE;

            IF outputs /= expected THEN
                errors := errors + 1;
                REPORT "Wrong outputs for select/addr/rw combination number " & INTEGER'IMAGE(i)
                    SEVERITY ERROR;
            END IF;
        END LOOP;

        IF errors = 0 THEN
            REPORT "addrDecoder_tb PASSED: all 16 input combinations match table 3";
        ELSE
            REPORT "addrDecoder_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        WAIT;
    END PROCESS stimulus;

END testbench;