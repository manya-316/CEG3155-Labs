-- uart_tb : self-checking testbench for the complete uart block

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY uart_tb IS
END uart_tb;

ARCHITECTURE testbench OF uart_tb IS
    COMPONENT uart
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
    END COMPONENT;

    CONSTANT CLK_PERIOD : TIME := 10 ns;

    CONSTANT ADDR_DATA : STD_LOGIC_VECTOR(1 DOWNTO 0) := "00";
    CONSTANT ADDR_SCSR : STD_LOGIC_VECTOR(1 DOWNTO 0) := "01";
    CONSTANT ADDR_SCCR : STD_LOGIC_VECTOR(1 DOWNTO 0) := "10";

    CONSTANT N_BYTES : INTEGER := 6;
    TYPE byte_array IS ARRAY (0 TO N_BYTES-1) OF STD_LOGIC_VECTOR(7 DOWNTO 0);
    CONSTANT MESSAGE : byte_array := (x"4D", x"67", x"5F", x"53", x"72", x"0D");

    SIGNAL clk      : STD_LOGIC := '0';
    SIGNAL resetBar : STD_LOGIC := '0';
    SIGNAL sel      : STD_LOGIC := '0';
    SIGNAL addr     : STD_LOGIC_VECTOR(1 DOWNTO 0) := "00";
    SIGNAL rw       : STD_LOGIC := '1';
    SIGNAL wdata    : STD_LOGIC_VECTOR(7 DOWNTO 0) := (OTHERS => '0');
    SIGNAL rdata    : STD_LOGIC_VECTOR(7 DOWNTO 0);
    SIGNAL irq      : STD_LOGIC;
    SIGNAL serial   : STD_LOGIC;
    SIGNAL sim_done : BOOLEAN := FALSE;
BEGIN

    -- device under test
    dut : uart
        PORT MAP (
            i_clock    => clk,
            i_resetBar => resetBar,
            i_select   => sel,
            i_addr     => addr,
            i_rw       => rw,
            i_data_in  => wdata,
            o_data_out => rdata,
            o_irq      => irq,
            RxD        => serial,
            TxD        => serial
        );

    -- 100 MHz clock
    clock_gen : PROCESS
    BEGIN
        WHILE NOT sim_done LOOP
            clk <= '0';
            WAIT FOR CLK_PERIOD / 2;
            clk <= '1';
            WAIT FOR CLK_PERIOD / 2;
        END LOOP;
        WAIT;
    END PROCESS clock_gen;

    -- CPU bus cycles
    cpu : PROCESS
        VARIABLE errors : INTEGER := 0;
        VARIABLE v      : STD_LOGIC_VECTOR(7 DOWNTO 0);

        -- write cycle
        PROCEDURE bus_write (
            a : IN STD_LOGIC_VECTOR(1 DOWNTO 0);
            d : IN STD_LOGIC_VECTOR(7 DOWNTO 0)
        ) IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            addr  <= a;
            rw    <= '0';
            wdata <= d;
            sel   <= '1';
            WAIT UNTIL falling_edge(clk);
            sel   <= '0';
            rw    <= '1';
        END PROCEDURE bus_write;

        -- read cycle
        PROCEDURE bus_read (
            a : IN  STD_LOGIC_VECTOR(1 DOWNTO 0);
            d : OUT STD_LOGIC_VECTOR(7 DOWNTO 0)
        ) IS
        BEGIN
            WAIT UNTIL falling_edge(clk);
            addr <= a;
            rw   <= '1';
            sel  <= '1';
            WAIT FOR CLK_PERIOD / 4;
            d := rdata;
            WAIT UNTIL falling_edge(clk);
            sel  <= '0';
        END PROCEDURE bus_read;

        PROCEDURE loop_byte (b : IN STD_LOGIC_VECTOR(7 DOWNTO 0); what : IN STRING) IS
            VARIABLE s, r : STD_LOGIC_VECTOR(7 DOWNTO 0);
        BEGIN
            LOOP
                bus_read(ADDR_SCSR, s);
                EXIT WHEN s(7) = '1';
            END LOOP;
            bus_write(ADDR_DATA, b);

            LOOP
                bus_read(ADDR_SCSR, s);
                EXIT WHEN s(6) = '1';
            END LOOP;
            bus_read(ADDR_DATA, r);

            IF r = b AND s(1 DOWNTO 0) = "00" THEN
                REPORT what & " OK: sent and received " & INTEGER'IMAGE(to_integer(unsigned(r)));
            ELSE
                errors := errors + 1;
                REPORT what & ": sent " & INTEGER'IMAGE(to_integer(unsigned(b)))
                       & ", received " & INTEGER'IMAGE(to_integer(unsigned(r)))
                       & ", OE = " & STD_LOGIC'IMAGE(s(1)) & ", FE = " & STD_LOGIC'IMAGE(s(0))
                    SEVERITY ERROR;
            END IF;

            bus_read(ADDR_SCSR, s);
            IF s(6) /= '0' THEN
                errors := errors + 1;
                REPORT what & ": RDRF was not cleared by reading RDR" SEVERITY ERROR;
            END IF;
        END PROCEDURE loop_byte;

        PROCEDURE expect (ok : IN BOOLEAN; what : IN STRING) IS
        BEGIN
            IF ok THEN
                REPORT what & " OK";
            ELSE
                errors := errors + 1;
                REPORT what & " WRONG" SEVERITY ERROR;
            END IF;
        END PROCEDURE expect;
    BEGIN
        resetBar <= '0';
        WAIT FOR 5 * CLK_PERIOD;
        WAIT UNTIL falling_edge(clk);
        resetBar <= '1';

        bus_read(ADDR_SCSR, v);
        expect(v = x"80", "Reset: SCSR = 0x80 (only TDRE set)");
        bus_read(ADDR_SCCR, v);
        expect(v = x"00", "Reset: SCCR = 0x00");
        expect(irq = '0', "Reset: IRQ = '0'");
        expect(rdata = x"00", "Bus: o_data_out = 0x00 when nothing is read");

        FOR i IN 0 TO N_BYTES-1 LOOP
            loop_byte(MESSAGE(i), "38400 baud, byte " & INTEGER'IMAGE(i));
        END LOOP;

        bus_write(ADDR_SCSR, x"FF");
        bus_read(ADDR_SCCR, v);
        expect(v = x"00", "Write to address 01: SCCR unchanged");
        bus_read(ADDR_SCSR, v);
        expect(v = x"80", "Write to address 01: TDR not loaded (TDRE still '1')");

        bus_write(ADDR_SCCR, x"80");
        bus_read(ADDR_SCCR, v);
        expect(v = x"80", "SCCR reads back 0x80");
        expect(irq = '1', "TIE = '1' and TDRE = '1': IRQ = '1'");

        bus_write(ADDR_SCCR, x"40");
        expect(irq = '0', "RIE = '1', nothing received yet: IRQ = '0'");
        bus_write(ADDR_DATA, x"55");
        WAIT UNTIL irq = '1' FOR 1 ms;
        expect(irq = '1', "RIE = '1' and a byte arrived: IRQ = '1'");
        bus_read(ADDR_DATA, v);
        expect(v = x"55", "Byte read after the interrupt is 0x55");
        expect(irq = '0', "RDR was read: IRQ back to '0'");

        bus_write(ADDR_SCCR, x"01");
        WAIT FOR 200 us;
        loop_byte(x"4D", "19200 baud, byte 0");

        IF errors = 0 THEN
            REPORT "uart_tb PASSED: registers, loopback, interrupts and baud change are correct";
        ELSE
            REPORT "uart_tb FAILED with " & INTEGER'IMAGE(errors) & " error(s)" SEVERITY ERROR;
        END IF;
        sim_done <= TRUE;
        WAIT;
    END PROCESS cpu;

END testbench;