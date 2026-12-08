-- -----------------------------------------------------------------------
-- C128 fast serial: shadow of CIA 1's serial port.
--
-- CIA 1 is the real chip on the C64 board, and its SP/CNT pins go to the user
-- port, not to the serial bus. On a C128 they drive DATA and SRQ (direction set
-- by the MMU's FSDIR bit). This block follows what the CPU writes to CIA 1
-- (timer A latch/control, SDR, ICR mask) and does the shifting itself:
--   input  (CRA bit 6 = 0): a byte is shifted in from DATA on rising SRQ edges
--   output (CRA bit 6 = 1): SDR is shifted out on DATA, SRQ toggles on each
--                           timer A underflow (bit time = 2 underflows)
-- After 8 bits the SP flag (ICR bit 3) is set. Reads of $DC0C give the shadow
-- SDR and reads of $DC0D get bit 3 (and bit 7 if enabled) merged in; that read
-- clears the flag. irq_n is low while the flag is set and enabled.
-- -----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity c128_fastser is
	port (
		clk     : in  std_logic;
		reset   : in  std_logic;
		enable  : in  std_logic;            -- C128 mode
		tick    : in  std_logic;            -- once per 1 MHz (phi2) cycle

		wr      : in  std_logic;            -- CPU write to CIA 1 (one pulse)
		rd_icr  : in  std_logic;            -- CPU read of $DC0D (one pulse)
		addr    : in  unsigned(3 downto 0);
		di      : in  unsigned(7 downto 0);

		data_in : in  std_logic;            -- bus line levels (1 = high)
		srq_in  : in  std_logic;
		sp_out  : out std_logic;            -- 1 = released
		cnt_out : out std_logic;
		out_mode: out std_logic;            -- CRA bit 6

		sdr     : out unsigned(7 downto 0);
		sp_flag : out std_logic;
		sp_irq  : out std_logic;
		irq_n   : out std_logic;
		dbg     : out std_logic_vector(7 downto 0)   -- bytes in (4), bytes out (4)
	);
end entity;

architecture rtl of c128_fastser is
	signal ta_latch : unsigned(15 downto 0) := (others => '1');
	signal ta_cnt   : unsigned(15 downto 0) := (others => '1');
	signal ta_run   : std_logic := '0';
	signal ta_one   : std_logic := '0';
	signal ta_cntm  : std_logic := '0';   -- counts CNT edges, not phi2: not followed
	signal spmode   : std_logic := '0';
	signal sdr_r    : unsigned(7 downto 0) := (others => '0');
	signal sr       : unsigned(7 downto 0) := (others => '0');
	signal bits     : unsigned(3 downto 0) := (others => '0');
	signal pending  : std_logic := '0';
	signal cnt_r    : std_logic := '1';
	signal sp_r     : std_logic := '1';
	signal flag     : std_logic := '0';
	signal mask     : std_logic := '0';
	signal srq_d    : std_logic := '1';
	signal uf       : std_logic;
	signal n_in, n_out : unsigned(3 downto 0) := (others => '0');
begin
	sdr <= sdr_r;
	sp_flag <= flag;
	sp_irq <= flag and mask;
	irq_n <= not (flag and mask and enable);
	out_mode <= spmode;
	dbg <= std_logic_vector(n_in) & std_logic_vector(n_out);
	sp_out <= sp_r or not spmode;
	cnt_out <= cnt_r or not spmode;

	uf <= '1' when tick = '1' and ta_run = '1' and ta_cntm = '0' and ta_cnt = 0 else '0';

	process(clk)
	begin
		if rising_edge(clk) then
			srq_d <= srq_in;

			-- timer A
			if tick = '1' and ta_run = '1' and ta_cntm = '0' then
				if ta_cnt = 0 then
					ta_cnt <= ta_latch;
					if ta_one = '1' then
						ta_run <= '0';
					end if;
				else
					ta_cnt <= ta_cnt - 1;
				end if;
			end if;

			-- serial output
			if spmode = '1' and uf = '1' then
				if bits /= 0 then
					cnt_r <= not cnt_r;
					if cnt_r = '1' then
						-- falling CNT: next bit on SP
						sp_r <= sr(7);
						sr <= sr(6 downto 0) & '0';
					else
						-- rising CNT: the receiver takes the bit
						if bits = 1 then
							flag <= '1';
							n_out <= n_out + 1;
							if pending = '1' then
								sr <= sdr_r;
								bits <= to_unsigned(8, 4);
								pending <= '0';
							else
								bits <= (others => '0');
							end if;
						else
							bits <= bits - 1;
						end if;
					end if;
				elsif pending = '1' then
					sr <= sdr_r;
					bits <= to_unsigned(8, 4);
					pending <= '0';
				end if;
			end if;

			-- serial input: shift on rising SRQ
			if spmode = '0' and srq_d = '0' and srq_in = '1' then
				sr <= sr(6 downto 0) & data_in;
				if bits = 7 then
					sdr_r <= sr(6 downto 0) & data_in;
					flag <= '1';
					n_in <= n_in + 1;
					bits <= (others => '0');
				else
					bits <= bits + 1;
				end if;
			end if;

			if rd_icr = '1' then
				flag <= '0';
			end if;

			if wr = '1' then
				case addr is
				when X"4" => ta_latch(7 downto 0) <= di;
				when X"5" =>
					ta_latch(15 downto 8) <= di;
					if ta_run = '0' then
						ta_cnt <= di & ta_latch(7 downto 0);
					end if;
				when X"C" =>
					sdr_r <= di;
					if spmode = '1' then
						pending <= '1';
					end if;
				when X"D" =>
					if di(3) = '1' then
						mask <= di(7);
					end if;
				when X"E" =>
					ta_run <= di(0);
					ta_one <= di(3);
					ta_cntm <= di(5);
					if di(4) = '1' then
						ta_cnt <= ta_latch;
					end if;
					if di(6) /= spmode then
						-- mode change: shift register restarts, lines released
						bits <= (others => '0');
						pending <= '0';
						cnt_r <= '1';
						sp_r <= '1';
					end if;
					spmode <= di(6);
				when others => null;
				end case;
			end if;

			if reset = '1' or enable = '0' then
				ta_run <= '0';
				spmode <= '0';
				bits <= (others => '0');
				pending <= '0';
				cnt_r <= '1';
				sp_r <= '1';
				flag <= '0';
				mask <= '0';
			end if;
		end if;
	end process;
end architecture;
