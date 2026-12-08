-- addrDecoder : UART address decoder (table 3), SCCR at ADDR 1d

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY addrDecoder IS
    PORT (
        i_select : IN STD_LOGIC;  --uart SELECT
        i_addr   : IN STD_LOGIC_VECTOR(1 DOWNTO 0); --uart address
        o_readRDR : OUT STD_LOGIC; --read RDR
        i_rw    : IN STD_LOGIC;  --read/write
        o_loadTDR : OUT STD_LOGIC; --load TDR
        o_readSCSR : OUT STD_LOGIC; --read SCSR
        o_readSCCR : OUT STD_LOGIC; --read SCCR
        o_loadSCCR : OUT STD_LOGIC --load SCCR
    );
END addrDecoder;

ARCHITECTURE structural of addrDecoder IS
    SIGNAL int_addr00, int_addr01, int_addr1d : STD_LOGIC; 
    SIGNAL int_read, int_write : STD_LOGIC;
BEGIN
    --address decode 
    int_addr00 <= (NOT i_addr(1)) AND (NOT i_addr(0));
    int_addr01 <= (NOT i_addr(1)) AND (i_addr(0));
    int_addr1d <= i_addr(1);
    --read/write
    int_read <= i_select and i_rw;
    int_write <= i_select and (NOT i_rw);
    --outputs
    o_readRDR <= int_read and int_addr00;
    o_loadTDR <= int_write and int_addr00;
    o_readSCSR <= int_read and int_addr01;
    o_readSCCR <= int_read and int_addr1d;
    o_loadSCCR <= int_write and int_addr1d;
END structural;