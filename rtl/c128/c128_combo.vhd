-- -----------------------------------------------------------------------
-- C128 extra keys from the C64 keyboard (Chameleon C128 cartridge-core build)
--
-- The real C64 keyboard is read by the program through the real CIA 1, so the
-- core snoops the keyboard scan: on each $DC01 read with exactly one column
-- driven low ($DC00), it keeps that column's rows. Holding CTRL + C= turns a
-- third key into a C128 key:
--   CTRL+C=+E  ESC        CTRL+C=+T  TAB        CTRL+C=+H  HELP
--   CTRL+C=+A  ALT        CTRL+C=+L  LINE FEED  CTRL+C=+S  NO SCROLL
--   CTRL+C=+8  40/80 key  (toggles; the C128 reads it at reset, the video
--                          output follows it at once)
--   CTRL+C=+C  CAPS LOCK  (toggles)
-- While such a combination is held, CTRL, C= and the third key read as not
-- pressed (supp: port B bits to force high for the columns now driven low).
-- keys: low = pressed, line*8 + bit as in c128_keys.
-- C64 matrix (column = $DC00 bit, row = $DC01 bit):
--   CTRL 7/2  C= 7/5  E 1/6  T 2/6  H 3/5  A 1/2  L 5/2  S 1/5  8 3/3  C 2/4
-- -----------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;

entity c128_combo is
	port (
		clk     : in  std_logic;
		reset   : in  std_logic;
		snoop   : in  std_logic;                     -- a $DC01 read, q valid
		pa      : in  std_logic_vector(7 downto 0);  -- CIA 1 port A (columns) as driven
		q       : in  std_logic_vector(7 downto 0);  -- the real keyboard's rows (0 = pressed)
		keys    : out std_logic_vector(23 downto 0);
		t4080   : out std_logic;                     -- toggled 40/80 key
		tcaps   : out std_logic;                     -- toggled CAPS LOCK
		supp    : out std_logic_vector(7 downto 0)   -- force these $DC01 bits high
	);
end c128_combo;

architecture rtl of c128_combo is
	type mat_t is array(0 to 7) of std_logic_vector(7 downto 0);   -- '1' = pressed
	signal m      : mat_t := (others => (others => '0'));
	signal combo  : std_logic;
	signal kE, kT, kH, kA, kL, kS, k8, kC : std_logic;
	signal any    : std_logic;
	signal k8d, kCd : std_logic := '0';
	signal t4, tc : std_logic := '0';
begin
	process(clk)
		variable col : integer range 0 to 7;
		variable n   : integer range 0 to 8;
	begin
		if rising_edge(clk) then
			if snoop = '1' then
				n := 0; col := 0;
				for c in 0 to 7 loop
					if pa(c) = '0' then
						n := n + 1; col := c;
					end if;
				end loop;
				if n = 1 then
					m(col) <= not q;
				end if;
			end if;
			-- toggles on the press of the combination
			k8d <= k8;
			kCd <= kC;
			if reset = '1' then
				null;   -- the toggles survive a reset (40/80 is read at reset)
			end if;
			if k8 = '1' and k8d = '0' then t4 <= not t4; end if;
			if kC = '1' and kCd = '0' then tc <= not tc; end if;
		end if;
	end process;

	combo <= m(7)(2) and m(7)(5);
	kE <= combo and m(1)(6);
	kT <= combo and m(2)(6);
	kH <= combo and m(3)(5);
	kA <= combo and m(1)(2);
	kL <= combo and m(5)(2);
	kS <= combo and m(1)(5);
	k8 <= combo and m(3)(3);
	kC <= combo and m(2)(4);
	any <= kE or kT or kH or kA or kL or kS or k8 or kC;

	keys <= (23 => not kS, 16 => not kA, 11 => not kL, 8 => not kE, 3 => not kT, 0 => not kH,
	         others => '1');
	t4080 <= t4;
	tcaps <= tc;

	process(any, pa, kE, kT, kH, kA, kL, kS, k8, kC)
		variable s : std_logic_vector(7 downto 0);
	begin
		s := (others => '0');
		if any = '1' then
			if pa(7) = '0' then s(2) := '1'; s(5) := '1'; end if;        -- CTRL, C=
			if pa(1) = '0' then
				if kE = '1' then s(6) := '1'; end if;
				if kA = '1' then s(2) := '1'; end if;
				if kS = '1' then s(5) := '1'; end if;
			end if;
			if pa(2) = '0' then
				if kT = '1' then s(6) := '1'; end if;
				if kC = '1' then s(4) := '1'; end if;
			end if;
			if pa(3) = '0' then
				if kH = '1' then s(5) := '1'; end if;
				if k8 = '1' then s(3) := '1'; end if;
			end if;
			if pa(5) = '0' and kL = '1' then s(2) := '1'; end if;
		end if;
		supp <= s;
	end process;
end architecture;
