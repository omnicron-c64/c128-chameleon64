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
-- ROM: type 0 plain, type 4 Magic Desk 128 (64 x 16K banks, bank at $DE00).
-- Freezers: 1 Action Replay (32K ROM, 8K RAM), 36 Retro Replay (64K ROM,
-- 32K RAM), 20 Super Snapshot V5 (64K ROM in 16K banks, 32K RAM at $8000,
-- $DExx reads ROM). The Chameleon freeze button gives an NMI and forces Ultimax
-- with ROM bank 0. Cart RAM is in SDRAM at $118000; ROM/RAM pages also
-- appear at $DF00 (and $DE02 in Retro Replay REU mapping), read from SDRAM.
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

		freeze_n    : in  std_logic := '1';   -- freeze button, low = pressed
		nmi         : out std_logic;
		nmi_ack     : in  std_logic := '0';

		exrom       : out std_logic;
		game        : out std_logic;
		ioe_rom     : out std_logic;
		iof_rom     : out std_logic;
		io_sdram    : out std_logic;           -- this IO1/IO2 access reads/writes SDRAM at cart_addr
		dout        : out std_logic_vector(7 downto 0);
		oe          : out std_logic;
		sel         : out std_logic;   -- this SDRAM access uses cart_addr
		cart_addr   : out std_logic_vector(23 downto 0);
		dbg_blk_lo  : out std_logic_vector(10 downto 0);   -- USB debug: live ROML / ROMH 8K block
		dbg_blk_hi  : out std_logic_vector(10 downto 0)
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

	-- freezers (Action Replay 1, Retro Replay 36)
	signal frz      : std_logic;               -- type is a freezer
	signal rr       : std_logic;
	signal ss       : std_logic;               -- Super Snapshot V5
	signal fz_ctl   : std_logic_vector(7 downto 0) := x"00";  -- $DE00 value
	signal fz_off   : std_logic := '0';        -- bit 2 written: cartridge gone until reset
	signal fz_on    : std_logic;
	signal frozen   : std_logic := '0';
	signal rr_once  : std_logic := '0';        -- $DE01 already written
	signal rr_abank : std_logic := '0';        -- allow RAM banking
	signal rr_nofz  : std_logic := '0';
	signal rr_reu   : std_logic := '0';        -- REU mapping: window at $DE02-$DEFF instead of $DF00
	signal fz_req   : std_logic := '0';
	signal nmi_r    : std_logic := '0';
	signal btn_s    : std_logic_vector(2 downto 0) := "111";
	signal btn_lock : unsigned(20 downto 0) := (others => '0');
	signal nmi_cnt  : unsigned(15 downto 0) := (others => '0');
	signal fz_io    : std_logic;               -- IO access that maps the ROM/RAM window
	signal fz_ram   : std_logic;               -- this access goes to cart RAM
	signal rambank  : std_logic_vector(1 downto 0);
	signal rr_stat  : std_logic_vector(7 downto 0);
	constant CARTRAM : std_logic_vector(8 downto 0) := "000100011";  -- SDRAM $118000, 32K
begin
	frz <= '1' when attached = '1' and c128crt = '0' and (id = 1 or id = 20 or id = 36) else '0';
	rr  <= '1' when id = 36 else '0';
	ss  <= '1' when id = 20 else '0';
	fz_on <= frz and not fz_off;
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
				fz_ctl <= x"00";
				fz_off <= '0';
				frozen <= '0';
				rr_once <= '0';
				rr_abank <= '0';
				rr_nofz <= '0';
				rr_reu <= '0';
			elsif strobe = '1' and frz = '1' then
				-- Action Replay / Retro Replay control
				if fz_req = '1' and fz_off = '0' and (rr = '0' or rr_nofz = '0') then
					-- Ultimax, ROM bank 0 (Super Snapshot: $00 = Ultimax, RAM bank 0 at $8000)
					if ss = '1' then fz_ctl <= x"00"; else fz_ctl <= x"03"; end if;
					bank   <= (others => '0');
					frozen <= '1';
				elsif ioe = '1' and rnw = '0' and fz_off = '0' and
				      (rr = '0' or addr(7 downto 1) = "0000000") then
					fz_ctl <= din;
					bank   <= unsigned(std_logic_vector'("0000" & (rr and din(7)) & din(4 downto 3)));
					if ss = '1' then
						-- Super Snapshot V5 $DExx: 0 = GAME, 1 = EXROM low / RAM off,
						-- 2 = bank A14, 3 = cartridge off, 4 = bank A15
						bank   <= unsigned(std_logic_vector'("00000" & din(4) & din(2)));
						fz_off <= din(3);
					elsif rr = '1' and addr(0) = '1' then
						-- Retro Replay $DE01: bits 1/2/6 are set once (bank, no freeze, REU mapping)
						if rr_once = '0' then
							rr_once  <= '1';
							rr_abank <= din(1);
							rr_nofz  <= din(2);
							rr_reu   <= din(6);
						end if;
					else
						fz_off <= din(2);
						if din(6) = '1' then frozen <= '0'; end if;
					end if;
				end if;
			elsif strobe = '1' and c128crt = '1' then
				-- C128 cartridges: type 4 Magic Desk 128 (VICE): a write to $DE00-$DEFF
				-- selects one of 64 16K banks at $8000-$BFFF (bits 5-0); reset = bank 0
				if ioe = '1' and rnw = '0' and id = 4 then
					bank <= '0' & unsigned(din(5 downto 0));
				end if;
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

	-- freeze button: one request per press. The button must have been released
	-- for about 65 ms before a press counts, so bounce on press and on release
	-- never gives a second freeze. Applied at the next register strobe with the NMI.
	process(clk)
	begin
		if rising_edge(clk) then
			btn_s <= btn_s(1 downto 0) & freeze_n;
			if btn_s(1) = '0' then
				if btn_lock = 0 and btn_s(2) = '1' and frz = '1' and c128_n = '1' then
					fz_req <= '1';
				end if;
				btn_lock <= (others => '1');      -- held or bouncing: stay locked
			elsif btn_lock /= 0 then
				btn_lock <= btn_lock - 1;
			end if;
			-- NMI goes away at the vector fetch, or after about 2 ms at the latest
			if nmi_r = '1' then
				nmi_cnt <= nmi_cnt + 1;
				if nmi_cnt = (nmi_cnt'range => '1') then nmi_r <= '0'; end if;
			else
				nmi_cnt <= (others => '0');
			end if;
			if nmi_ack = '1' then nmi_r <= '0'; end if;
			if strobe = '1' and frz = '1' and fz_req = '1' then
				fz_req <= '0';
				if fz_off = '0' and (rr = '0' or rr_nofz = '0') then nmi_r <= '1'; end if;
			end if;
			if reset_n = '0' or frz = '0' then
				fz_req <= '0';
				nmi_r  <= '0';
			end if;
		end if;
	end process;
	nmi <= nmi_r;

	-- EXROM / GAME
	process(attached, c128crt, id, h_exrom, h_game, off, s16k, ef_ctl, fz_ctl, fz_off)
	begin
		exrom <= '1';
		game  <= '1';
		if attached = '1' and c128crt = '0' then
			case id is
			when 1 | 36 =>   -- freezers: bit 0 = GAME low, bit 1 = EXROM high
				if fz_off = '0' then
					exrom <= fz_ctl(1);
					game  <= not fz_ctl(0);
				end if;
			when 20 =>       -- Super Snapshot V5: bit 0 = GAME high, bit 1 = EXROM low
				if fz_off = '0' then
					exrom <= not fz_ctl(1);
					game  <= fz_ctl(0);
				end if;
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

	-- freezer ROM/RAM window: $DF00-$DFFF, or $DE02-$DEFF in Retro Replay REU mapping
	-- (writes only reach it with RAM on, so the ROM image is never overwritten)
	-- Super Snapshot: $DE00-$DEFF reads ROM ($1Exx of the current bank), no IO2;
	-- RAM (32K, 4 banks) at $8000 while bit 1 is low
	fz_io <= (fz_on and c128_n and not ss and (rnw or fz_ctl(5)) and ((iof and not (rr and rr_reu)) or
	         (ioe and rr and rr_reu and (addr(7) or addr(6) or addr(5) or addr(4) or addr(3) or addr(2) or addr(1))))) or
	         (fz_on and c128_n and ss and ioe and rnw);
	fz_ram  <= (fz_on and c128_n and not ss and fz_ctl(5) and (romL or fz_io)) or
	           (fz_on and c128_n and ss and not fz_ctl(1) and romL);
	rambank <= std_logic_vector(bank(1 downto 0)) when (rr = '1' and rr_abank = '1') or ss = '1' else "00";
	io_sdram <= fz_io;
	-- Retro Replay status at $DE00/$DE01
	rr_stat <= bank(2) & rr_reu & '0' & std_logic_vector(bank(1 downto 0)) & frozen & rr_abank & '0';

	iof_rom <= '1' when attached = '1' and (id = 32 or (fz_on = '1' and ss = '0' and not (rr = '1' and rr_reu = '1'))) else '0';
	ioe_rom <= (fz_on and rr and (rr_reu or not (addr(7) or addr(6) or addr(5) or addr(4) or addr(3) or addr(2) or addr(1)))) or
	           (fz_on and ss);
	oe      <= '1' when attached = '1' and rnw = '1' and
	                    ((id = 32 and iof = '1') or
	                     (fz_on = '1' and rr = '1' and ioe = '1' and addr(7 downto 1) = "0000000")) else '0';
	dout    <= rr_stat when rr = '1' else ef_q;

	-- SDRAM address for ROML/ROMH reads (C64) or the external function ROM (C128).
	-- Freezer ROM banks are 8K and appear at both ROML and ROMH.
	-- (Action/Retro Replay 8K banks appear at both ROML and ROMH; Super Snapshot
	-- has 16K banks: ROMH is the upper half)
	dbg_blk_lo <= blk_lo;
	dbg_blk_hi <= blk_hi;
	blk <= blk_hi when (romH = '1' or umaxromH = '1') and (frz = '0' or ss = '1') else blk_lo;
	sel <= attached and (((romL or romH) and rnw) or umaxromH or fz_ram or fz_io);
	blk_base <= unsigned(blk) & to_unsigned(0, 13);
	addr16k  <= blk_base + resize(unsigned(addr(13 downto 0)), 24);
	cart_addr <= CARTRAM & rambank & addr(12 downto 0) when fz_ram = '1' else
	             blk & addr(12 downto 0) when c128_n = '1' else std_logic_vector(addr16k);
end architecture;
