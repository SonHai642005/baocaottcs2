library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity ds3231_lcd_top is
    generic (
        LCD_ADDR    : std_logic_vector(6 downto 0) := "0100111"; -- 0x27 (doi thanh "0111111" neu la 0x3F)
        DS3231_ADDR : std_logic_vector(6 downto 0) := "1101000"  -- 0x68
    );
    port (
        clk     : in    std_logic;
        reset_n : in    std_logic;
        btn_set : in    std_logic; -- BTN0 (D9): nhan de cai gio/ngay vao DS3231
        uart_rx : in    std_logic;
        i2c_scl : inout std_logic;
        i2c_sda : inout std_logic;
        led_err : out   std_logic
    );
end entity ds3231_lcd_top;

architecture rtl of ds3231_lcd_top is 
    signal i2c_ena     : std_logic := '0';
    signal i2c_addr    : std_logic_vector(6 downto 0) := (others => '0');
    signal i2c_rw      : std_logic := '0';
    signal i2c_data_wr : std_logic_vector(7 downto 0) := (others => '0');
    signal i2c_busy    : std_logic;
    signal i2c_data_rd : std_logic_vector(7 downto 0);
    signal i2c_ack_err : std_logic;
    signal busy_prev   : std_logic := '0';
    signal busy_cnt    : integer range 0 to 15 := 0;

    type byte_arr_t is array (0 to 6) of std_logic_vector(7 downto 0);
    signal rtc_data : byte_arr_t := (others => (others => '0'));
    signal rtc_tmp  : byte_arr_t := (others => (others => '0'));
    signal rtc_err  : std_logic := '0';

    -- Thoi gian tre @ 100 MHz
    constant MS_1   : integer := 100_000;    -- 1 ms
    constant MS_5   : integer := 1_000_000;  -- 10 ms
    constant MS_50  : integer := 15_000_000; -- 150 ms
    constant MS_500 : integer := 50_000_000; -- 500 ms
    constant US_100 : integer := 10_000;     -- 100 us

    -- Thoi gian nap vao DS3231 khi nhan BTN0 (BCD, che do 24h)
    constant SET_SEC   : std_logic_vector(7 downto 0) := x"15"; -- BCD seconds
    constant SET_MIN   : std_logic_vector(7 downto 0) := x"19"; -- BCD minutes
    constant SET_HOUR  : std_logic_vector(7 downto 0) := x"10"; -- BCD hours, 24h
    constant SET_DOW   : std_logic_vector(7 downto 0) := x"03"; -- 1=Sunday, 2=Monday
    constant SET_DATE  : std_logic_vector(7 downto 0) := x"29"; -- BCD day
    constant SET_MONTH : std_logic_vector(7 downto 0) := x"12"; -- BCD month
    constant SET_YEAR  : std_logic_vector(7 downto 0) := x"26"; -- BCD year (2000-2099)

    signal btn_s1   : std_logic := '0';
    signal btn_s2   : std_logic := '0';
    signal btn_prev : std_logic := '0';
    signal set_req  : std_logic := '0';
    signal set_data : byte_arr_t := (others => (others => '0'));
    signal uart_frame : byte_arr_t := (others => (others => '0'));
    signal frame_valid : std_logic := '0';
    signal rx_meta, rx_sync : std_logic := '1';
    signal rx_valid : std_logic := '0';
    signal rx_byte : std_logic_vector(7 downto 0) := (others => '0');

    constant LCD_BL      : std_logic := '1';
    constant LCD_EN      : std_logic := '1';
    constant LCD_RS_CMD  : std_logic := '0';
    constant LCD_RS_DATA : std_logic := '1';

    type char_arr_t is array (0 to 15) of std_logic_vector(7 downto 0);
    signal line1 : char_arr_t := (others => x"20");
    signal line2 : char_arr_t := (others => x"20");

    type state_t is (
        PWR_WAIT,
        LCD_INIT_SEND,
        LCD_CMD_WAIT,
        RTC_SET,
        RTC_READ,
        UPDATE_BUF,
        LCD_SHOW_L1_ADDR,
        LCD_SHOW_L1_DATA,
        LCD_SHOW_L2_ADDR,
        LCD_SHOW_L2_DATA,
        DELAY_REFRESH
    );
    signal state     : state_t := PWR_WAIT;
    signal delay_cnt : integer := 0;
    signal init_step : integer range 0 to 7 := 0;
    signal char_idx  : integer range 0 to 15 := 0;

    signal tx_busy     : std_logic := '0';
    signal tx_start    : std_logic := '0';
    signal tx_byte     : std_logic_vector(7 downto 0) := (others => '0');
    signal tx_rs       : std_logic := '0';
    signal tx_nib_only : std_logic := '0';
    signal tx_phase    : integer range 0 to 6 := 0;
    signal tx_wait     : integer := 0;
    signal tx_done     : std_logic := '0';

    function bcd_to_ascii(n : std_logic_vector(3 downto 0)) return std_logic_vector is
    begin
        return x"3" & n;
    end function;

    function c(ch : character) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(character'pos(ch), 8));
    end function;
begin
    led_err <= rtc_err;

    -- 100 MHz, 115200 baud, 8 data bits, no parity, one stop bit.
    uart_receiver : process(clk, reset_n)
        type rx_state_t is (IDLE, START_BIT, DATA_BITS, STOP_BIT);
        variable rx_state : rx_state_t := IDLE;
        variable ticks : integer range 0 to 868 := 0;
        variable bit_index : integer range 0 to 7 := 0;
        variable shift_reg : std_logic_vector(7 downto 0) := (others => '0');
    begin
        if reset_n = '0' then
            rx_meta <= '1';
            rx_sync <= '1';
            rx_valid <= '0';
            rx_state := IDLE;
            ticks := 0;
            bit_index := 0;
        elsif rising_edge(clk) then
            rx_meta <= uart_rx;
            rx_sync <= rx_meta;
            rx_valid <= '0';
            case rx_state is
                when IDLE =>
                    if rx_sync = '0' then
                        ticks := 433;
                        rx_state := START_BIT;
                    end if;
                when START_BIT =>
                    if ticks = 0 then
                        if rx_sync = '0' then
                            ticks := 867;
                            bit_index := 0;
                            rx_state := DATA_BITS;
                        else
                            rx_state := IDLE;
                        end if;
                    else
                        ticks := ticks - 1;
                    end if;
                when DATA_BITS =>
                    if ticks = 0 then
                        shift_reg(bit_index) := rx_sync;
                        ticks := 867;
                        if bit_index = 7 then
                            rx_state := STOP_BIT;
                        else
                            bit_index := bit_index + 1;
                        end if;
                    else
                        ticks := ticks - 1;
                    end if;
                when STOP_BIT =>
                    if ticks = 0 then
                        if rx_sync = '1' then
                            rx_byte <= shift_reg;
                            rx_valid <= '1';
                        end if;
                        rx_state := IDLE;
                    else
                        ticks := ticks - 1;
                    end if;
            end case;
        end if;
    end process;

    -- Packet: A5, seconds, minutes, hours, weekday, date, month, year, XOR.
    packet_receiver : process(clk, reset_n)
        variable index_byte : integer range 0 to 8 := 0;
        variable checksum : std_logic_vector(7 downto 0) := (others => '0');
        variable valid_bcd : boolean := false;
        function in_range(b : std_logic_vector(7 downto 0); lo, hi : integer)
            return boolean is
            variable tens, ones, value_bcd : integer;
        begin
            tens := to_integer(unsigned(b(7 downto 4)));
            ones := to_integer(unsigned(b(3 downto 0)));
            value_bcd := tens * 10 + ones;
            return tens <= 9 and ones <= 9 and value_bcd >= lo and value_bcd <= hi;
        end function;
    begin
        if reset_n = '0' then
            index_byte := 0;
            checksum := (others => '0');
            frame_valid <= '0';
            uart_frame <= (others => (others => '0'));
            valid_bcd := false;
        elsif rising_edge(clk) then
            frame_valid <= '0';
            if rx_valid = '1' then
                case index_byte is
                    when 0 =>
                        if rx_byte = x"A5" then
                            index_byte := 1;
                            checksum := (others => '0');
                            valid_bcd := true;
                        end if;
                    when 1 to 7 =>
                        uart_frame(index_byte - 1) <= rx_byte;
                        checksum := checksum xor rx_byte;
                        case index_byte is
                            when 1 | 2 => valid_bcd := valid_bcd and in_range(rx_byte, 0, 59);
                            when 3 => valid_bcd := valid_bcd and in_range(rx_byte, 0, 23);
                            when 4 => valid_bcd := valid_bcd and in_range(rx_byte, 1, 7);
                            when 5 => valid_bcd := valid_bcd and in_range(rx_byte, 1, 31);
                            when 6 => valid_bcd := valid_bcd and in_range(rx_byte, 1, 12);
                            when 7 => valid_bcd := valid_bcd and in_range(rx_byte, 0, 99);
                            when others => null;
                        end case;
                        index_byte := index_byte + 1;
                    when 8 =>
                        if rx_byte = checksum and valid_bcd then
                            frame_valid <= '1';
                        end if;
                        index_byte := 0;
                end case;
            end if;
        end if;
    end process;

    u_i2c : entity work.i2c_master
        generic map (
            INPUT_CLK => 100_000_000,
            BUS_CLK   => 100_000
        )
        port map (
            clk       => clk,
            reset_n   => reset_n,
            ena       => i2c_ena,
            addr      => i2c_addr,
            rw        => i2c_rw,
            data_wr   => i2c_data_wr,
            busy      => i2c_busy,
            data_rd   => i2c_data_rd,
            ack_error => i2c_ack_err,
            sda       => i2c_sda,
            scl       => i2c_scl
        );

    line1(0)  <= c('T'); line1(1)  <= c('i'); line1(2)  <= c('m'); line1(3)  <= c('e');
    line1(4)  <= c(':'); line1(5)  <= c(' ');
    line1(6)  <= bcd_to_ascii("00" & rtc_data(2)(5 downto 4));
    line1(7)  <= bcd_to_ascii(rtc_data(2)(3 downto 0));
    line1(8)  <= c(':');
    line1(9)  <= bcd_to_ascii('0' & rtc_data(1)(6 downto 4));
    line1(10) <= bcd_to_ascii(rtc_data(1)(3 downto 0));
    line1(11) <= c(':');
    line1(12) <= bcd_to_ascii('0' & rtc_data(0)(6 downto 4));
    line1(13) <= bcd_to_ascii(rtc_data(0)(3 downto 0));
    line1(14) <= c(' '); line1(15) <= c(' ');

    line2(0)  <= c('D'); line2(1)  <= c('a'); line2(2)  <= c('t'); line2(3)  <= c('e');
    line2(4)  <= c(':'); line2(5)  <= c(' ');
    line2(6)  <= bcd_to_ascii("00" & rtc_data(4)(5 downto 4));
    line2(7)  <= bcd_to_ascii(rtc_data(4)(3 downto 0));
    line2(8)  <= c('/');
    line2(9)  <= bcd_to_ascii("000" & rtc_data(5)(4));
    line2(10) <= bcd_to_ascii(rtc_data(5)(3 downto 0));
    line2(11) <= c('/');
    line2(12) <= c('2'); line2(13) <= c('0');
    line2(14) <= bcd_to_ascii(rtc_data(6)(7 downto 4));
    line2(15) <= bcd_to_ascii(rtc_data(6)(3 downto 0));

    main_fsm : process(clk, reset_n)
    begin
        if reset_n = '0' then
            state     <= PWR_WAIT;
            delay_cnt <= 0;
            init_step <= 0;
            char_idx  <= 0;
            i2c_ena   <= '0';
            busy_prev <= '0';
            busy_cnt  <= 0;
            tx_start    <= '0';
            tx_nib_only <= '0';
            tx_phase    <= 0;
            tx_busy   <= '0';
            tx_done   <= '0';
            tx_wait   <= 0;
            rtc_data    <= (others => (others => '0'));
            rtc_tmp     <= (others => (others => '0'));
            rtc_err     <= '0';
            btn_s1      <= '0';
            btn_s2      <= '0';
            btn_prev    <= '0';
            set_req     <= '0';
            set_data    <= (others => (others => '0'));
        elsif rising_edge(clk) then
            busy_prev <= i2c_busy;
            tx_done   <= '0';
            btn_s1    <= btn_set;
            btn_s2    <= btn_s1;
            btn_prev  <= btn_s2;
            if btn_s2 = '1' and btn_prev = '0' then
                set_req <= '1';
                set_data <= (SET_SEC, SET_MIN, SET_HOUR, SET_DOW, SET_DATE, SET_MONTH, SET_YEAR);
            end if;
            if frame_valid = '1' then
                set_data <= uart_frame;
                set_req <= '1';
            end if;

            if tx_start = '1' and tx_busy = '0' then
                tx_start <= '0';
                tx_busy  <= '1';
                tx_phase <= 0;
                tx_wait  <= 0;
            elsif tx_busy = '1' then
                case tx_phase is
                -- Nibble cao: dat RS + D4..D7 truoc khi keo EN = 1
                when 0 =>
                    if i2c_busy = '0' then
                        i2c_addr    <= LCD_ADDR;
                        i2c_rw      <= '0';
                        i2c_data_wr <= tx_byte(7 downto 4) & LCD_BL & '0' & '0' & tx_rs;
                        i2c_ena     <= '1';
                    end if;
                    if busy_prev = '0' and i2c_busy = '1' then
                        i2c_ena  <= '0';
                        tx_phase <= 1;
                    end if;

                when 1 =>
                    if i2c_busy = '0' then
                        if tx_wait < US_100 then
                            tx_wait <= tx_wait + 1;
                        else
                            i2c_addr    <= LCD_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= tx_byte(7 downto 4) & LCD_BL & LCD_EN & '0' & tx_rs;
                            i2c_ena     <= '1';
                        end if;
                    end if;
                    if busy_prev = '0' and i2c_busy = '1' then
                        i2c_ena  <= '0';
                        tx_wait  <= 0;
                        tx_phase <= 2;
                    end if;

                when 2 =>
                    if i2c_busy = '0' then
                        if tx_wait < US_100 then
                            tx_wait <= tx_wait + 1;
                        else
                            i2c_addr    <= LCD_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= tx_byte(7 downto 4) & LCD_BL & '0' & '0' & tx_rs;
                            i2c_ena     <= '1';
                        end if;
                    end if;
                    if busy_prev = '0' and i2c_busy = '1' then
                        i2c_ena <= '0';
                        tx_wait <= 0;
                        if tx_nib_only = '1' then
                            tx_phase <= 6;
                        else
                            tx_phase <= 3;
                        end if;
                    end if;

                -- Nibble thap: dat RS + D0..D3 truoc khi keo EN = 1
                when 3 =>
                    if i2c_busy = '0' then
                        if tx_wait < US_100 then
                            tx_wait <= tx_wait + 1;
                        else
                            i2c_addr    <= LCD_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= tx_byte(3 downto 0) & LCD_BL & '0' & '0' & tx_rs;
                            i2c_ena     <= '1';
                        end if;
                    end if;
                    if busy_prev = '0' and i2c_busy = '1' then
                        i2c_ena  <= '0';
                        tx_wait  <= 0;
                        tx_phase <= 4;
                    end if;

                when 4 =>
                    if i2c_busy = '0' then
                        if tx_wait < US_100 then
                            tx_wait <= tx_wait + 1;
                        else
                            i2c_addr    <= LCD_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= tx_byte(3 downto 0) & LCD_BL & LCD_EN & '0' & tx_rs;
                            i2c_ena     <= '1';
                        end if;
                    end if;
                    if busy_prev = '0' and i2c_busy = '1' then
                        i2c_ena  <= '0';
                        tx_wait  <= 0;
                        tx_phase <= 5;
                    end if;

                when 5 =>
                    if i2c_busy = '0' then
                        if tx_wait < US_100 then
                            tx_wait <= tx_wait + 1;
                        else
                            i2c_addr    <= LCD_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= tx_byte(3 downto 0) & LCD_BL & '0' & '0' & tx_rs;
                            i2c_ena     <= '1';
                        end if;
                    end if;
                    if busy_prev = '0' and i2c_busy = '1' then
                        i2c_ena  <= '0';
                        tx_wait  <= 0;
                        tx_phase <= 6;
                    end if;

                when 6 =>
                    if i2c_busy = '0' then
                        if tx_wait < US_100 then
                            tx_wait <= tx_wait + 1;
                        else
                            tx_busy <= '0';
                            tx_done <= '1';
                        end if;
                    end if;
            end case;
            end if;

            case state is
                when PWR_WAIT =>
                    if delay_cnt < MS_50 then
                        delay_cnt <= delay_cnt + 1;
                    else
                        delay_cnt <= 0;
                        init_step <= 0;
                        state     <= LCD_INIT_SEND;
                    end if;

                when LCD_INIT_SEND =>
                    if tx_busy = '0' and tx_start = '0' and tx_done = '0' then
                        tx_rs <= LCD_RS_CMD;
                        case init_step is
                            when 0 => tx_byte <= x"30"; tx_nib_only <= '1';
                            when 1 => tx_byte <= x"30"; tx_nib_only <= '1';
                            when 2 => tx_byte <= x"30"; tx_nib_only <= '1';
                            when 3 => tx_byte <= x"20"; tx_nib_only <= '1';
                            when 4 => tx_byte <= x"28"; tx_nib_only <= '0'; -- Che do 4-bit, 2 hang
                            when 5 => tx_byte <= x"0C"; tx_nib_only <= '0';
                            when 6 => tx_byte <= x"06"; tx_nib_only <= '0';
                            when 7 => tx_byte <= x"01"; tx_nib_only <= '0';
                        end case;
                        tx_start <= '1';
                        state    <= LCD_CMD_WAIT;
                    end if;

                when LCD_CMD_WAIT =>
                    if tx_done = '1' then
                        delay_cnt <= 0;
                    elsif tx_busy = '0' and tx_start = '0' then
                        if (init_step = 0 and delay_cnt < MS_5) or
                           (init_step = 7 and delay_cnt < MS_5) or
                           (delay_cnt < MS_1) then
                            delay_cnt <= delay_cnt + 1;
                        else
                            delay_cnt <= 0;
                            if init_step = 7 then
                                busy_cnt <= 0;
                                state    <= RTC_READ;
                            else
                                init_step <= init_step + 1;
                                state     <= LCD_INIT_SEND;
                            end if;
                        end if;
                    end if;

                when RTC_SET =>
                    if busy_prev = '0' and i2c_busy = '1' then
                        busy_cnt <= busy_cnt + 1;
                    end if;

                    case busy_cnt is
                        when 0 =>
                            i2c_ena     <= '1';
                            i2c_addr    <= DS3231_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= x"00"; -- bat dau ghi tu thanh ghi 0x00
                        when 1 =>
                            i2c_data_wr <= set_data(0);
                        when 2 =>
                            i2c_data_wr <= set_data(1);
                        when 3 =>
                            i2c_data_wr <= set_data(2);
                        when 4 =>
                            i2c_data_wr <= set_data(3);
                        when 5 =>
                            i2c_data_wr <= set_data(4);
                        when 6 =>
                            i2c_data_wr <= set_data(5);
                        when 7 =>
                            i2c_data_wr <= set_data(6);
                        when 8 =>
                            i2c_ena <= '0';
                            if i2c_busy = '0' then
                                rtc_err  <= i2c_ack_err;
                                busy_cnt <= 0;
                                state    <= RTC_READ;
                            end if;
                        when others =>
                            i2c_ena  <= '0';
                            busy_cnt <= 0;
                            state    <= DELAY_REFRESH;
                    end case;

                when RTC_READ =>
                    if busy_prev = '0' and i2c_busy = '1' then
                        busy_cnt <= busy_cnt + 1;
                    end if;

                    case busy_cnt is
                        when 0 =>
                            i2c_ena     <= '1';
                            i2c_addr    <= DS3231_ADDR;
                            i2c_rw      <= '0';
                            i2c_data_wr <= x"00";
                        when 1 =>
                            i2c_rw <= '1';
                        when 2 =>
                            if i2c_busy = '0' then rtc_tmp(0) <= i2c_data_rd; end if;
                        when 3 =>
                            if i2c_busy = '0' then rtc_tmp(1) <= i2c_data_rd; end if;
                        when 4 =>
                            if i2c_busy = '0' then rtc_tmp(2) <= i2c_data_rd; end if;
                        when 5 =>
                            if i2c_busy = '0' then rtc_tmp(3) <= i2c_data_rd; end if;
                        when 6 =>
                            if i2c_busy = '0' then rtc_tmp(4) <= i2c_data_rd; end if;
                        when 7 =>
                            if i2c_busy = '0' then rtc_tmp(5) <= i2c_data_rd; end if;
                        when 8 =>
                            i2c_ena <= '0';
                            if i2c_busy = '0' then
                                rtc_err <= i2c_ack_err;
                                if i2c_ack_err = '0' then
                                    rtc_data(0 to 5) <= rtc_tmp(0 to 5);
                                    rtc_data(6)      <= i2c_data_rd;
                                end if;
                                busy_cnt <= 0;
                                state    <= UPDATE_BUF;
                            end if;
                        when others =>
                            i2c_ena  <= '0';
                            busy_cnt <= 0;
                            state    <= DELAY_REFRESH;
                    end case;

                when UPDATE_BUF =>
                    char_idx <= 0;
                    state    <= LCD_SHOW_L1_ADDR;

                when LCD_SHOW_L1_ADDR =>
                    if tx_busy = '0' and tx_start = '0' and tx_done = '0' then
                        tx_byte     <= x"80";
                        tx_rs       <= LCD_RS_CMD;
                        tx_nib_only <= '0';
                        tx_start    <= '1';
                    elsif tx_done = '1' then
                        char_idx <= 0;
                        state    <= LCD_SHOW_L1_DATA;
                    end if;

                when LCD_SHOW_L1_DATA =>
                    if tx_busy = '0' and tx_start = '0' and tx_done = '0' then
                        tx_byte     <= line1(char_idx);
                        tx_rs       <= LCD_RS_DATA;
                        tx_nib_only <= '0';
                        tx_start    <= '1';
                    elsif tx_done = '1' then
                        if char_idx = 15 then
                            state <= LCD_SHOW_L2_ADDR;
                        else
                            char_idx <= char_idx + 1;
                        end if;
                    end if;

                when LCD_SHOW_L2_ADDR =>
                    if tx_busy = '0' and tx_start = '0' and tx_done = '0' then
                        tx_byte     <= x"C0";
                        tx_rs       <= LCD_RS_CMD;
                        tx_nib_only <= '0';
                        tx_start    <= '1';
                    elsif tx_done = '1' then
                        char_idx <= 0;
                        state    <= LCD_SHOW_L2_DATA;
                    end if;

                when LCD_SHOW_L2_DATA =>
                    if tx_busy = '0' and tx_start = '0' and tx_done = '0' then
                        tx_byte     <= line2(char_idx);
                        tx_rs       <= LCD_RS_DATA;
                        tx_nib_only <= '0';
                        tx_start    <= '1';
                    elsif tx_done = '1' then
                        if char_idx = 15 then
                            delay_cnt <= 0;
                            state     <= DELAY_REFRESH;
                        else
                            char_idx <= char_idx + 1;
                        end if;
                    end if;

                when DELAY_REFRESH =>
                    if delay_cnt < MS_500 then
                        delay_cnt <= delay_cnt + 1;
                    else
                        delay_cnt <= 0;
                        busy_cnt  <= 0;
                        if set_req = '1' then
                            set_req <= '0';
                            state   <= RTC_SET;
                        else
                            state   <= RTC_READ;
                        end if;
                    end if;
            end case;
        end if;
    end process;
end architecture rtl;
