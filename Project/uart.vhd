--------------------------------------------------------------------------------
-- uart
-- The UART of figure 3: registers, transmitter, receiver, baud rate generator,
-- address decoder and interrupt generator. This is what the UART FSM talks to.
--
-- Built from:
--   addrDecoder  : table 3, turns select / ADDR / R/W into bus strobes
--   transmitter  : TDR, TSR, TX_FSM and the TDRE flag
--   receiver     : RSR, RDR, RX_FSM and the RDRF, OE and FE flags
--   baudRateGen  : BClkx8 and BClk enables, rate chosen by SEL[2:0] of SCCR
--   SCCR         : regN
--
-- Bus side (the data bus is split in two so no tri-state is needed):
--   i_select       : UARTSelect, nothing happens when it is '0'
--   i_addr, i_rw   : address and R/W (1 = read, 0 = write)
--   i_data_in      : byte written by the CPU
--   o_data_out     : byte read by the CPU. It is 0x00 when no read is in
--                    progress (this stands for the 'Z' of the data bus)
--   o_irq          : interrupt request (RIE and (RDRF or OE)) or (TIE and TDRE)
--
-- Serial side:
--   RxD, TxD
--
--   ADDR  R/W  Action
--   00    1    o_data_out <- RDR (clears RDRF, OE and FE)
--   00    0    TDR <- i_data_in  (clears TDRE)
--   01    1    o_data_out <- SCSR  = TDRE RDRF 0 0 0 0 OE FE
--   01    0    nothing
--   1d    1    o_data_out <- SCCR  = TIE RIE 0 0 0 SEL2 SEL1 SEL0
--   1d    0    SCCR <- i_data_in
--
-- The read is combinational: o_data_out answers the address in the same clock
-- cycle, which is what uart_fsm expects. Writes and flag changes happen on the
-- clock edge at the end of the cycle. Everything runs on the single 100 MHz
-- clock, the baud rate generator only gives one-clock-wide enables.
--
-- RxD comes from outside and is not synchronous with the clock. It goes
-- straight to the receiver, as in figure 3: the receiver samples it 8 times
-- per bit and reads each bit near its middle (section 5.3 of the project).
--------------------------------------------------------------------------------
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

    -- address decoder strobes
    SIGNAL readRDR, loadTDR, readSCSR, readSCCR, loadSCCR : STD_LOGIC;

    -- registers and flags
    SIGNAL rdr, sccr, scsr           : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL tdre, rdrf, oe, fe        : STD_LOGIC;
    SIGNAL tie, rie                  : STD_LOGIC;

    -- read mux
    SIGNAL rdrV, scsrV, sccrV        : STD_LOGIC_VECTOR(7 DOWNTO 0);   -- strobes repeated on 8 bits

    -- baud rate enables
    SIGNAL bclkx8_en, bclk_en        : STD_LOGIC;
BEGIN
    ----------------------------------------------------------------------------
    -- Address decoder
    ----------------------------------------------------------------------------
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

    ----------------------------------------------------------------------------
    -- Read side: the data bus gets the register that the decoder picked, or
    -- 0x00 when none is read
    ----------------------------------------------------------------------------
    scsr <= tdre & rdrf & "0000" & oe & fe;

    rdrV  <= (OTHERS => readRDR);
    scsrV <= (OTHERS => readSCSR);
    sccrV <= (OTHERS => readSCCR);

    o_data_out <= (rdr AND rdrV) OR (scsr AND scsrV) OR (sccr AND sccrV);

    ----------------------------------------------------------------------------
    -- SCCR and baud rate generator
    ----------------------------------------------------------------------------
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

    ----------------------------------------------------------------------------
    -- Transmitter
    ----------------------------------------------------------------------------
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

    ----------------------------------------------------------------------------
    -- Receiver (RxD connected directly)
    ----------------------------------------------------------------------------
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

    ----------------------------------------------------------------------------
    -- Interrupt generator
    ----------------------------------------------------------------------------
    o_irq <= (rie AND (rdrf OR oe)) OR (tie AND tdre);

END struct;