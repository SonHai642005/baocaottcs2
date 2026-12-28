library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity i2c_master is
    generic (
        INPUT_CLK : integer := 100_000_000;
        BUS_CLK   : integer := 100_000
    );
    port (
        clk       : in    std_logic;
        reset_n   : in    std_logic;
        ena       : in    std_logic;
        addr      : in    std_logic_vector(6 downto 0);
        rw        : in    std_logic;
        data_wr   : in    std_logic_vector(7 downto 0);
        busy      : out   std_logic;
        data_rd   : out   std_logic_vector(7 downto 0);
        ack_error : out   std_logic;
        sda       : inout std_logic;
        scl       : inout std_logic
    );
end entity i2c_master;

architecture rtl of i2c_master is
    constant DIVIDER : integer := (INPUT_CLK / BUS_CLK) / 4;

    type state_t is (READY, START, COMMAND, SLV_ACK1, WR, RD, SLV_ACK2, MSTR_ACK, STOP);
    signal state       : state_t := READY;
    signal data_clk    : std_logic := '0';
    signal data_clk_p  : std_logic := '0';
    signal scl_clk     : std_logic := '0';
    signal scl_ena     : std_logic := '0';
    signal sda_int     : std_logic := '1';
    signal sda_ena_n   : std_logic := '1';
    signal addr_rw     : std_logic_vector(7 downto 0) := (others => '0');
    signal data_tx     : std_logic_vector(7 downto 0) := (others => '0');
    signal data_rx     : std_logic_vector(7 downto 0) := (others => '0');
    signal bit_cnt     : integer range 0 to 7 := 7;
    signal count       : integer range 0 to (DIVIDER * 4) - 1 := 0;
    signal ack_err_int : std_logic := '0';
begin
    ack_error <= ack_err_int;

    clk_gen : process(clk, reset_n)
    begin
        if reset_n = '0' then
            count      <= 0;
            data_clk   <= '0';
            data_clk_p <= '0';
            scl_clk    <= '0';
        elsif rising_edge(clk) then
            data_clk_p <= data_clk;
            if count = (DIVIDER * 4) - 1 then
                count <= 0;
            else
                count <= count + 1;
            end if;

            if count < DIVIDER then
                scl_clk  <= '0';
                data_clk <= '0';
            elsif count < DIVIDER * 2 then
                scl_clk  <= '0';
                data_clk <= '1';
            elsif count < DIVIDER * 3 then
                scl_clk  <= '1';
                data_clk <= '1';
            else
                scl_clk  <= '1';
                data_clk <= '0';
            end if;
        end if;
    end process;

    i2c_fsm : process(clk, reset_n)
    begin
        if reset_n = '0' then
            state       <= READY;
            busy        <= '1';
            scl_ena     <= '0';
            sda_int     <= '1';
            ack_err_int <= '0';
            bit_cnt     <= 7;
            data_rd     <= (others => '0');
        elsif rising_edge(clk) then
            if data_clk = '1' and data_clk_p = '0' then
                case state is
                    when READY =>
                        if ena = '1' then
                            busy        <= '1';
                            addr_rw     <= addr & rw;
                            data_tx     <= data_wr;
                            ack_err_int <= '0';
                            state       <= START;
                        else
                            busy  <= '0';
                            state <= READY;
                        end if;

                    when START =>
                        busy    <= '1';
                        sda_int <= addr_rw(bit_cnt);
                        state   <= COMMAND;

                    when COMMAND =>
                        if bit_cnt = 0 then
                            sda_int <= '1';
                            bit_cnt <= 7;
                            state   <= SLV_ACK1;
                        else
                            bit_cnt <= bit_cnt - 1;
                            sda_int <= addr_rw(bit_cnt - 1);
                            state   <= COMMAND;
                        end if;

                    when SLV_ACK1 =>
                        if addr_rw(0) = '0' then
                            sda_int <= data_tx(bit_cnt);
                            state   <= WR;
                        else
                            sda_int <= '1';
                            state   <= RD;
                        end if;

                    when WR =>
                        busy <= '1';
                        if bit_cnt = 0 then
                            sda_int <= '1';
                            bit_cnt <= 7;
                            state   <= SLV_ACK2;
                        else
                            bit_cnt <= bit_cnt - 1;
                            sda_int <= data_tx(bit_cnt - 1);
                            state   <= WR;
                        end if;

                    when RD =>
                        busy <= '1';
                        if bit_cnt = 0 then
                            if ena = '1' and addr_rw = (addr & rw) then
                                sda_int <= '0';
                            else
                                sda_int <= '1';
                            end if;
                            bit_cnt <= 7;
                            data_rd <= data_rx;
                            state   <= MSTR_ACK;
                        else
                            bit_cnt <= bit_cnt - 1;
                            state   <= RD;
                        end if;

                    when SLV_ACK2 =>
                        if ena = '1' then
                            busy    <= '0';
                            addr_rw <= addr & rw;
                            data_tx <= data_wr;
                            if addr_rw = (addr & rw) then
                                sda_int <= data_wr(bit_cnt);
                                state   <= WR;
                            else
                                state <= START;
                            end if;
                        else
                            state <= STOP;
                        end if;

                    when MSTR_ACK =>
                        if ena = '1' then
                            busy    <= '0';
                            addr_rw <= addr & rw;
                            data_tx <= data_wr;
                            if addr_rw = (addr & rw) then
                                sda_int <= '1';
                                state   <= RD;
                            else
                                state <= START;
                            end if;
                        else
                            state <= STOP;
                        end if;

                    when STOP =>
                        busy  <= '0';
                        state <= READY;
                end case;

            elsif data_clk = '0' and data_clk_p = '1' then
                case state is
                    when START =>
                        if scl_ena = '0' then
                            scl_ena     <= '1';
                            ack_err_int <= '0';
                        end if;

                    when SLV_ACK1 =>
                        if sda /= '0' or ack_err_int = '1' then
                            ack_err_int <= '1';
                        end if;

                    when RD =>
                        data_rx(bit_cnt) <= sda;

                    when SLV_ACK2 =>
                        if sda /= '0' or ack_err_int = '1' then
                            ack_err_int <= '1';
                        end if;

                    when STOP =>
                        scl_ena <= '0';

                    when others =>
                        null;
                end case;
            end if;
        end if;
    end process;

    with state select
        sda_ena_n <= data_clk_p when START,
                     not data_clk_p when STOP,
                     sda_int when others;

    scl <= '0' when (scl_ena = '1' and scl_clk = '0') else 'Z';
    sda <= '0' when sda_ena_n = '0' else 'Z';
end architecture rtl;