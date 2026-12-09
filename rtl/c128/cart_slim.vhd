-- -----------------------------------------------------------------------
-- Slim cartridge mapper for the C128 cart core (Chameleon V1).
-- CRT chip data is in SDRAM, packed by the loader in c64_mist on 8K
-- boundaries from CRT_MEM_START. A 256-entry table, written from each CHIP
-- header, maps (bank, lo/hi) to the 8K block that holds it:
--   lo = load address $8000, hi = $A000/$C000/$E000;
--   a 16K chip at $8000 also fills hi with the next block.
-- C64 mode uses 8K windows (addr 12:0); C128 mode (external function ROM)
-- uses 16K windows (addr 13:0) from the same entries.
--
-- Types (VICE CRT ids): 0 normal 8K/16K/Ultimax, 4 Simons' BASIC, 5 Ocean,
-- 7 Fun Play/Power Play, 8 Super Games, 15 C64 Game System/System 3,
-- 17 Dinamic, 19 Magic Desk, 32 EasyFlash (ROM read-only, 256 bytes RAM
-- at $DF00). C128 .CRT files ("C128 CARTRIDGE") give the external function
-- ROM. Freezers are not supported.
-- -----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity cart_slim is
	port (
		clk         : in  std_logic;
		reset_n     : in  std_logic;
		phi         : in  std_logic;

		addr        : in  std_logic_vector(15 downto 0);
		din         : in  std_logic_vector(7 downto 0);
		rnw         : in  std_logic;
		ioe         : in  std_logic;
		iof         : in  std_logic;
		romL        : in  std_logic;
		romH        : in  std_logic;
		umaxromH    : in  std_logic;
		c128_n      : in  std_logic;

		attached    : in  std_logic;
		c128crt     : in  std_logic;
		cart_id     : in  std_logic_vector(15 downto 0);
		hdr_exrom   : in  std_logic_vector(7 downto 0);
		hdr_game    : in  std_logic_vector(7 downto 0);

		-- loader: one pulse per CHIP header, load_addr = 8K-aligned start
		hdr_wr      : in  std_logic;
		bank_num    : in  std_logic_vector(15 downto 0);
		bank_laddr  : in  std_logic_vector(15 downto 0);
		bank_size   : in  std_logic_vector(15 downto 0);
		load_addr   : in  std_logic_vector(23 downto 0);

		exrom       : out std_logic;
		game        : out std_logic;
		iof_rom     : out std_logic;
		dout        : out std_logic_vector(7 downto 0);
		oe          : out std_logic;
		sel         : out std_logic;   -- this SDRAM access uses cart_addr
		cart_addr   : out std_logic_vector(23 downto 0)
	);
end cart_slim;

architecture rtl of cart_slim is
	type tbl_t is array(0 to 255) of std_logic_vector(10 downto 0);
	signal tbl : tbl_t;
	signal t_we  : std_logic := '0';
	signal t_wa  : unsigned(7 downto 0);
	signal t_wd  : std_logic_vector(10 downto 0);
	signal t_q   : std_logic_vector(10 downto 0);
	signal t_ra  : unsigned(7 downto 0);
	signal t_sel : std_logic := '0';
	signal t_sel_d : std_logic := '0';
	signal hi2   : std_logic := '0';   -- second entry pending (16K chip at $8000)
	signal hi2_a : unsigned(7 downto 0);
	signal hi2_d : std_logic_vector(10 downto 0);

	signal blk_lo, blk_hi : std_logic_vector(10 downto 0) := (others => '0');

	type ram_t is array(0 to 255) of std_logic_vector(7 downto 0);
	signal efram : ram_t;
	signal ef_q  : std_logic_vector(7 downto 0);

	signal id     : integer range 0 to 255;
	signal bank   : unsigned(6 downto 0) := (others => '0');
	signal off    : std_logic := '0';      -- Magic Desk / Fun Play / Super Games: ROM off
	signal s16k   : std_logic := '0';      -- Simons' BASIC: 16K mode
	signal ef_ctl : std_logic_vector(2 downto 0) := "000";
	signal lock   : std_logic := '0';      -- Super Games: register locked

	signal phi_d   : std_logic := '0';
	signal phi_cnt : unsigned(3 downto 0) := (others => '0');
	signal strobe  : std_logic;
	signal h_exrom, h_game : std_logic;
	signal blk : std_logic_vector(10 downto 0);
	signal blk_base, addr16k : unsigned(23 downto 0);
begin
	id <= to_integer(unsigned(cart_id(7 downto 0))) when cart_id(15 downto 8) = x"00" else 255;
	h_exrom <= '0' when hdr_exrom = x"00" else '1';
	h_game  <= '0' when hdr_game  = x"00" else '1';

	-- bank table: written by the loader, read continuously for lo and hi
	process(clk)
		variable hi : std_logic;
		variable blkv : unsigned(10 downto 0);
	begin
		if rising_edge(clk) then
			t_we <= '0';
			if hdr_wr = '1' then
				hi := bank_laddr(14) or bank_laddr(13);   -- $A000/$C000/$E000
				blkv := unsigned(load_addr(23 downto 13));
				t_we <= '1';
				t_wa <= unsigned(bank_num(6 downto 0)) & hi;
				t_wd <= std_logic_vector(blkv);
				if hi = '0' and unsigned(bank_size) > x"2000" then
					hi2   <= '1';
					hi2_a <= unsigned(bank_num(6 downto 0)) & '1';
					hi2_d <= std_logic_vector(blkv + 1);
				end if;
			elsif hi2 = '1' then
				hi2  <= '0';
				t_we <= '1';
				t_wa <= hi2_a;
				t_wd <= hi2_d;
			end if;
			if t_we = '1' then
				tbl(to_integer(t_wa)) <= t_wd;
			end if;

			t_sel <= not t_sel;
			t_ra  <= bank & t_sel;
			t_q   <= tbl(to_integer(t_ra));
			t_sel_d <= t_ra(0);
			if t_sel_d = '0' then blk_lo <= t_q; else blk_hi <= t_q; end if;
		end if;
	end process;

	-- one register strobe per CPU cycle, late in phi2
	process(clk)
	begin
		if rising_edge(clk) then
			phi_d <= phi;
			if phi = '1' and phi_d = '0' then
				phi_cnt <= x"1";
			elsif phi_cnt /= x"F" then
				phi_cnt <= phi_cnt + 1;
			end if;
		end if;
	end process;
	strobe <= '1' when phi = '1' and phi_cnt = x"C" and attached = '1' else '0';

	process(clk)
	begin
		if rising_edge(clk) then
			if reset_n = '0' then
				bank <= (others => '0');
				off <= '0';
				s16k <= '0';
				ef_ctl <= "000";
				lock <= '0';
			elsif strobe = '1' then
				if ioe = '1' then
					case id is
					when 4 =>   -- Simons' BASIC: read = 8K, write = 16K
						s16k <= not rnw;
					when 5 =>   -- Ocean
						if rnw = '0' then bank <= '0' & unsigned(din(5 downto 0)); end if;
					when 7 =>   -- Fun Play / Power Play
						if rnw = '0' then
							bank <= "000" & unsigned(din(0 downto 0)) & unsigned(din(5 downto 3));
							if (din and x"C6") = x"86" then off <= '1'; else off <= '0'; end if;
						end if;
					when 15 =>  -- C64 Game System / System 3
						if rnw = '0' then bank <= '0' & unsigned(addr(5 downto 0));
						else bank <= (others => '0'); end if;
					when 17 =>  -- Dinamic
						if rnw = '1' then bank <= "000" & unsigned(addr(3 downto 0)); end if;
					when 19 =>  -- Magic Desk
						if rnw = '0' then
							bank <= unsigned(din(6 downto 0));
							off  <= din(7);
						end if;
					when 32 =>  -- EasyFlash
						if rnw = '0' then
							if addr(1) = '0' then bank <= '0' & unsigned(din(5 downto 0));
							else ef_ctl <= din(2 downto 0); end if;
						end if;
					when others => null;
					end case;
				end if;
				if iof = '1' and id = 8 and rnw = '0' and lock = '0' then   -- Super Games
					bank <= "00000" & unsigned(din(1 downto 0));
					off  <= din(2);
					lock <= din(3);
				end if;
			end if;

			-- EasyFlash RAM at $DF00-$DFFF
			if strobe = '1' and iof = '1' and id = 32 and rnw = '0' then
				efram(to_integer(unsigned(addr(7 downto 0)))) <= din;
			end if;
			ef_q <= efram(to_integer(unsigned(addr(7 downto 0))));
		end if;
	end process;

	-- EXROM / GAME
	process(attached, c128crt, id, h_exrom, h_game, off, s16k, ef_ctl)
	begin
		exrom <= '1';
		game  <= '1';
		if attached = '1' and c128crt = '0' then
			case id is
			when 4 =>  exrom <= '0'; game <= not s16k;
			when 7 | 19 => exrom <= off; game <= '1';
			when 8 =>  exrom <= off; game <= off;
			when 15 | 17 => exrom <= '0'; game <= '1';
			when 32 =>
				exrom <= not ef_ctl(1);
				if ef_ctl(2) = '1' then game <= not ef_ctl(0); else game <= '0'; end if;
			when others => exrom <= h_exrom; game <= h_game;
			end case;
		end if;
	end process;

	iof_rom <= '1' when attached = '1' and id = 32 else '0';
	oe      <= '1' when attached = '1' and id = 32 and iof = '1' and rnw = '1' else '0';
	dout    <= ef_q;

	-- SDRAM address for ROML/ROMH reads (C64) or the external function ROM (C128)
	blk <= blk_hi when romH = '1' or umaxromH = '1' else blk_lo;
	sel <= attached and (((romL or romH) and rnw) or umaxromH);
	blk_base <= unsigned(blk) & to_unsigned(0, 13);
	addr16k  <= blk_base + resize(unsigned(addr(13 downto 0)), 24);
	cart_addr <= blk & addr(12 downto 0) when c128_n = '1' else std_logic_vector(addr16k);
end architecture;
