--------------------------------------------------------------------------------
-- addrDecoder_tb
-- Tries all 16 combinations of UART_Select, ADDR[1:0] and R/W-bar and compares
-- the five outputs with table 3 of the project.
-- The run ends by itself and prints PASSED or FAILED in the console.
--------------------------------------------------------------------------------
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

    -- the five outputs side by side, in this order:
    -- readRDR, loadTDR, readSCSR, readSCCR, loadSCCR
    SIGNAL outputs : STD_LOGIC_VECTOR(4 DOWNTO 0);
BEGIN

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

    stimulus : PROCESS
        VARIABLE errors   : INTEGER := 0;
        VARIABLE inputs   : STD_LOGIC_VECTOR(3 DOWNTO 0);   -- select, addr(1), addr(0), rw
        VARIABLE expected : STD_LOGIC_VECTOR(4 DOWNTO 0);
    BEGIN
        FOR i IN 0 TO 15 LOOP
            inputs := STD_LOGIC_VECTOR(to_unsigned(i, 4));
            sel  <= inputs(3);
            addr <= inputs(2 DOWNTO 1);
            rw   <= inputs(0);
            WAIT FOR 10 ns;

            -- expected outputs from table 3
            CASE inputs IS
                WHEN "1001" => expected := "10000";   -- ADDR 00, read  : RDR to the bus
                WHEN "1000" => expected := "01000";   -- ADDR 00, write : load TDR
                WHEN "1011" => expected := "00100";   -- ADDR 01, read  : SCSR to the bus
                WHEN "1010" => expected := "00000";   -- ADDR 01, write : nothing
                WHEN "1101" => expected := "00010";   -- ADDR 10, read  : SCCR to the bus
                WHEN "1111" => expected := "00010";   -- ADDR 11, read  : SCCR to the bus
                WHEN "1100" => expected := "00001";   -- ADDR 10, write : load SCCR
                WHEN "1110" => expected := "00001";   -- ADDR 11, write : load SCCR
                WHEN OTHERS => expected := "00000";   -- UART not selected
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