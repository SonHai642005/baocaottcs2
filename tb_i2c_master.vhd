library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_i2c_master is
end entity tb_i2c_master;

architecture sim of tb_i2c_master is
    constant CLK_PERIOD : time := 10 ns; -- 100 MHz

    signal clk       : std_logic := '0';
    signal reset_n   : std_logic := '0';
    signal ena       : std_logic := '0';
    signal addr      : std_logic_vector(6 downto 0) := (others => '0');
    signal rw        : std_logic := '0';
    signal data_wr   : std_logic_vector(7 downto 0) := (others => '0');
    signal busy      : std_logic;
    signal data_rd   : std_logic_vector(7 downto 0);
    signal ack_error : std_logic;

    -- Bus I2C (mo phong dien tro keo len 'H' de tranh xung dot '0' va '1')
    signal sda       : std_logic := 'H';
    signal scl       : std_logic := 'H';
    signal sda_slave : std_logic := 'Z';
begin
    -- Mo phong pull-up tren SDA, SCL
    sda <= 'H';
    scl <= 'H';
    sda <= sda_slave;

    -- Tao xung clock he thong 100 MHz
    clk <= not clk after CLK_PERIOD / 2;

    -- Ket noi khoi i2c_master cua ban
    uut : entity work.i2c_master
        generic map (
            INPUT_CLK => 100_000_000,
            BUS_CLK   => 100_000
        )
        port map (
            clk       => clk,
            reset_n   => reset_n,
            ena       => ena,
            addr      => addr,
            rw        => rw,
            data_wr   => data_wr,
            busy      => busy,
            data_rd   => data_rd,
            ack_error => ack_error,
            sda       => sda,
            scl       => scl
        );

    -- Gia lap Slave (keo ACK xuong '0' o chu ky SCL thu 9 sau moi byte)
    slave_ack_proc : process
    begin
        sda_slave <= 'Z';
        loop
            -- Cho 8 suon xuong SCL (8 bit du lieu/dia chi)
            for i in 1 to 8 loop
                wait until falling_edge(scl);
            end loop;
            -- Keo SDA xuong '0' de phat ACK
            wait for 100 ns;
            sda_slave <= '0';
            wait until falling_edge(scl);
            wait for 100 ns;
            sda_slave <= 'Z';
        end loop;
    end process;

    -- Kich ban mo phong (Stimulus)
    stim_proc : process
    begin
        -- 1. Reset (reset_n tich cuc muc thap)
        reset_n <= '0';
        ena     <= '0';
        wait for 500 ns;
        reset_n <= '1';
        wait until busy = '0';
        wait for 5 us;

        -- 2. Khung 1: Ghi byte 0x00 (thanh ghi giay) vao DS3231 (0x68 -> 0xD0)
        addr    <= "1101000"; -- 0x68
        rw      <= '0';
        data_wr <= x"00";
        ena     <= '1';
        wait until busy = '1';
        ena     <= '0';
        wait until busy = '0';
        wait for 20 us;

        -- 3. Khung 2: Ghi byte 0x3C (lenh/du lieu mau) vao LCD PCF8574 (0x27 -> 0x4E)
        addr    <= "0100111"; -- 0x27
        rw      <= '0';
        data_wr <= x"3C";
        ena     <= '1';
        wait until busy = '1';
        ena     <= '0';
        wait until busy = '0';
        wait for 20 us;

        -- Ket thuc mo phong
        wait for 30 us;
        assert false report "Mo phong hoan tat!" severity failure;
    end process;

end architecture sim;