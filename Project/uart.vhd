-- uart : registers, transmitter, receiver, baud rate generator, address decoder
-- Address map: 00 RDR/TDR, 01 SCSR (read), 1d SCCR
-- SCSR = TDRE RDRF 0 0 0 0 OE FE, SCCR = TIE RIE 0 0 0 SEL[2:0]

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;

ENTITY uart IS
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
END uart;

ARCHITECTURE struct OF uart IS
    COMPONENT regN
        GENERIC (N : INTEGER := 8);
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_load     : IN  STD_LOGIC;
            i_d        : IN  STD_LOGIC_VECTOR(N-1 DOWNTO 0);
            o_q        : OUT STD_LOGIC_VECTOR(N-1 DOWNTO 0)
        );
    END COMPONENT;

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

    COMPONENT transmitter
        PORT (
            i_clock    : IN  STD_LOGIC;
            i_resetBar : IN  STD_LOGIC;
            i_bclk_en  : IN  STD_LOGIC;
            i_loadTDR  : IN  STD_LOGIC;
            i_data     : IN  STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_tdre     : OUT STD_LOGIC;
            o_txd      : OUT STD_LOGIC
        );
    END COMPONENT;

    COMPONENT receiver
        PORT (
            i_clock     : IN  STD_LOGIC;
            i_resetBar  : IN  STD_LOGIC;
            i_bclkx8_en : IN  STD_LOGIC;
            i_rxd       : IN  STD_LOGIC;
            i_readRDR   : IN  STD_LOGIC;
            o_data      : OUT STD_LOGIC_VECTOR(7 DOWNTO 0);
            o_rdrf      : OUT STD_LOGIC;
            o_oe        : OUT STD_LOGIC;
            o_fe        : OUT STD_LOGIC
        );
    END COMPONENT;

    COMPONENT baudRateGen
        PORT (
            i_clock     : IN  STD_LOGIC;
            i_resetBar  : IN  STD_LOGIC;
            i_sel       : IN  STD_LOGIC_VECTOR(2 DOWNTO 0);
            o_bclkx8    : OUT STD_LOGIC;
            o_bclkx8_en : OUT STD_LOGIC;
            o_bclk_en   : OUT STD_LOGIC
        );
    END COMPONENT;

    SIGNAL readRDR, loadTDR, readSCSR, readSCCR, loadSCCR : STD_LOGIC;

    SIGNAL rdr, sccr, scsr           : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL tdre, rdrf, oe, fe        : STD_LOGIC;
    SIGNAL tie, rie                  : STD_LOGIC;

    SIGNAL rdrV, scsrV, sccrV        : STD_LOGIC_VECTOR(7 DOWNTO 0);

    SIGNAL bclkx8_en, bclk_en        : STD_LOGIC;
BEGIN
    -- address decoder
    u_dec : addrDecoder
        PORT MAP (
            i_select   => i_select,
            i_addr     => i_addr,
            i_rw       => i_rw,
            o_readRDR  => readRDR,
            o_loadTDR  => loadTDR,
            o_readSCSR => readSCSR,
            o_readSCCR => readSCCR,
            o_loadSCCR => loadSCCR
        );

    -- read mux, 0x00 when nothing is read
    scsr <= tdre & rdrf & "0000" & oe & fe;

    rdrV  <= (OTHERS => readRDR);
    scsrV <= (OTHERS => readSCSR);
    sccrV <= (OTHERS => readSCCR);

    o_data_out <= (rdr AND rdrV) OR (scsr AND scsrV) OR (sccr AND sccrV);

    -- SCCR and baud rate generator
    u_sccr : regN
        GENERIC MAP (N => 8)
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_load     => loadSCCR,
            i_d        => i_data_in,
            o_q        => sccr
        );

    tie <= sccr(7);
    rie <= sccr(6);

    u_baud : baudRateGen
        PORT MAP (
            i_clock     => i_clock,
            i_resetBar  => i_resetBar,
            i_sel       => sccr(2 DOWNTO 0),
            o_bclkx8    => OPEN,
            o_bclkx8_en => bclkx8_en,
            o_bclk_en   => bclk_en
        );

    -- transmitter
    u_tx : transmitter
        PORT MAP (
            i_clock    => i_clock,
            i_resetBar => i_resetBar,
            i_bclk_en  => bclk_en,
            i_loadTDR  => loadTDR,
            i_data     => i_data_in,
            o_tdre     => tdre,
            o_txd      => TxD
        );

    -- receiver
    u_rx : receiver
        PORT MAP (
            i_clock     => i_clock,
            i_resetBar  => i_resetBar,
            i_bclkx8_en => bclkx8_en,
            i_rxd       => RxD,
            i_readRDR   => readRDR,
            o_data      => rdr,
            o_rdrf      => rdrf,
            o_oe        => oe,
            o_fe        => fe
        );

    -- interrupt request
    o_irq <= (rie AND (rdrf OR oe)) OR (tie AND tdre);

END struct;