-- -----------------------------------------------------------------------
-- C128 extra keys from the C64 keyboard (Chameleon C128 cartridge-core build)
--
-- The real C64 keyboard is read by the program through the real CIA 1, so the
-- core snoops the keyboard scan: on each $DC01 read with exactly one column
-- driven low ($DC00), it keeps that column's rows. In C128 mode (also CP/M)
-- holding CTRL + C= turns a third key into a C128 key (C64 mode: no change):
--   CTRL+C=+E  ESC        CTRL+C=+T  TAB        CTRL+C=+H  HELP
--   CTRL+C=+A  ALT        CTRL+C=+L  LINE FEED  CTRL+C=+N  NO SCROLL
-- (not S: with CTRL and C= held, A and S read the same because of matrix
-- ghosting; for H, A, L and K the ghost key in their column is hidden too)
--   CTRL+C=+8  40/80 key  (toggles; the C128 reads it at reset, the video
--                          output follows it at once)
--   CTRL+C=+C  CAPS LOCK  (toggles)
--   CTRL+C=+K  keypad lock (toggles; C128 mode only, cleared by a reset):
--              while on, 0-9 + - . RETURN are the C128 keypad and the cursor
--              keys are the C128's separate cursor keys (SHIFT+CRSR = up/left)
-- While such a combination is held, CTRL, C= and the third key read as not
-- pressed; with the keypad lock on, the keys it moves read as not pressed in
-- the C64 matrix (supp: port B bits to force high for the columns now driven
-- low).
-- keys: low = pressed, line*8 + bit as in c128_keys.
-- C64 matrix (column = $DC00 bit, row = $DC01 bit):
--   CTRL 7/2  C= 7/5  E 1/6  T 2/6  H 3/5  A 1/2  L 5/2  8 3/3  C 2/4
--   K 4/5  N 4/7
--   1 7/0  2 7/3  3 1/0  4 1/3  5 2/0  6 2/3  7 3/0  8 3/3  9 4/0  0 4/3
--   + 5/0  - 5/3  . 5/4  RETURN 0/1  CRSR-RIGHT 0/2  CRSR-DOWN 0/7
--   LSHIFT 1/7  RSHIFT 6/4
-- -----------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;

entity c128_combo is
	port (
		clk     : in  std_logic;
		reset   : in  std_logic;
		snoop   : in  std_logic;                     -- a $DC01 read, q valid
		c128kp  : in  std_logic := '0';              -- C128 mode (keypad lock allowed)
		pa      : in  std_logic_vector(7 downto 0);  -- CIA 1 port A (columns) as driven
		q       : in  std_logic_vector(7 downto 0);  -- the real keyboard's rows (0 = pressed)
		keys    : out std_logic_vector(23 downto 0);
		t4080   : out std_logic;                     -- toggled 40/80 key
		tcaps   : out std_logic;                     -- toggled CAPS LOCK
		klock   : out std_logic;                     -- keypad lock on (C128 mode)
		supp    : out std_logic_vector(7 downto 0)   -- force these $DC01 bits high
	);
end c128_combo;

architecture rtl of c128_combo is
	type mat_t is array(0 to 7) of std_logic_vector(7 downto 0);   -- '1' = pressed
	-- C64 keys the keypad lock moves, per column (row bits)
	constant LKMAP : mat_t := (0 => "10000110", 1 => "00001001", 2 => "00001001", 3 => "00001001",
	                           4 => "00001001", 5 => "00011001", 6 => "00000000", 7 => "00001001");
	signal m      : mat_t := (others => (others => '0'));
	signal combo  : std_logic;
	signal kE, kT, kH, kA, kL, kS, k8, kC, kK : std_logic;
	signal any    : std_logic;
	signal k8d, kCd, kKd : std_logic := '0';
	signal t4, tc, tk : std_logic := '0';
	signal lk, sh, crs : std_logic;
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
			kKd <= kK;
			-- 40/80 and CAPS survive a reset (40/80 is read at reset); the keypad lock does not
			if k8 = '1' and k8d = '0' then t4 <= not t4; end if;
			if kC = '1' and kCd = '0' then tc <= not tc; end if;
			if reset = '1' then
				tk <= '0';
			elsif kK = '1' and kKd = '0' then
				tk <= not tk;
			end if;
		end if;
	end process;

	-- C128 mode only (also CP/M): in C64 mode the C64 keyboard is left exactly as it is
	combo <= m(7)(2) and m(7)(5) and c128kp;
	kE <= combo and m(1)(6);
	kT <= combo and m(2)(6);
	kH <= combo and m(3)(5);
	kA <= combo and m(1)(2);
	kL <= combo and m(5)(2);
	kS <= combo and m(4)(7);   -- N (S would be read as A too: matrix ghost)
	k8 <= combo and m(3)(3);
	kC <= combo and m(2)(4);
	kK <= combo and m(4)(5);
	any <= kE or kT or kH or kA or kL or kS or k8 or kC or kK;

	-- keypad lock: on, in C128 mode, and not while a CTRL+C= combination is held
	lk  <= tk and c128kp and not combo;
	sh  <= m(1)(7) or m(6)(4);
	crs <= lk and (m(0)(7) or m(0)(2));   -- a cursor key is moved

	keys <= (23 => not kS, 16 => not kA, 11 => not kL, 8 => not kE, 3 => not kT, 0 => not kH,
	         7  => not (lk and m(7)(0)),              -- KP1
	         4  => not (lk and m(7)(3)),              -- KP2
	         15 => not (lk and m(1)(0)),              -- KP3
	         5  => not (lk and m(1)(3)),              -- KP4
	         2  => not (lk and m(2)(0)),              -- KP5
	         13 => not (lk and m(2)(3)),              -- KP6
	         6  => not (lk and m(3)(0)),              -- KP7
	         1  => not (lk and m(3)(3)),              -- KP8
	         14 => not (lk and m(4)(0)),              -- KP9
	         17 => not (lk and m(4)(3)),              -- KP0
	         9  => not (lk and m(5)(0)),              -- KP+
	         10 => not (lk and m(5)(3)),              -- KP-
	         18 => not (lk and m(5)(4)),              -- KP.
	         12 => not (lk and m(0)(1)),              -- ENTER
	         20 => not (lk and m(0)(7) and not sh),   -- DOWN
	         19 => not (lk and m(0)(7) and sh),       -- UP
	         22 => not (lk and m(0)(2) and not sh),   -- RIGHT
	         21 => not (lk and m(0)(2) and sh));      -- LEFT
	t4080 <= t4;
	tcaps <= tc;
	klock <= tk and c128kp;

	process(any, pa, kE, kT, kH, kA, kL, kS, k8, kC, kK, lk, crs, sh, m)
	-- (kS is CTRL+C=+N, column 4 row 7)
		variable s : std_logic_vector(7 downto 0);
	begin
		s := (others => '0');
		if any = '1' then
			if pa(7) = '0' then s(2) := '1'; s(5) := '1'; end if;        -- CTRL, C=
			-- a third key on row 2 or 5 makes a ghost on the other of those rows in its
			-- column (CTRL is row 2, C= row 5, both column 7): hide both
			if pa(1) = '0' then
				if kE = '1' then s(6) := '1'; end if;
				if kA = '1' then s(2) := '1'; s(5) := '1'; end if;
			end if;
			if pa(2) = '0' then
				if kT = '1' then s(6) := '1'; end if;
				if kC = '1' then s(4) := '1'; end if;
			end if;
			if pa(3) = '0' then
				if kH = '1' then s(5) := '1'; s(2) := '1'; end if;
				if k8 = '1' then s(3) := '1'; end if;
			end if;
			if pa(4) = '0' then
				if kK = '1' then s(5) := '1'; s(2) := '1'; end if;
				if kS = '1' then s(7) := '1'; end if;
			end if;
			if pa(5) = '0' and kL = '1' then s(2) := '1'; s(5) := '1'; end if;
		end if;
		-- keypad lock: hide the moved keys (only those pressed), and SHIFT with a cursor key
		if lk = '1' then
			for c in 0 to 7 loop
				if pa(c) = '0' then
					s := s or (LKMAP(c) and m(c));
				end if;
			end loop;
			if crs = '1' and sh = '1' then
				if pa(1) = '0' then s(7) := '1'; end if;
				if pa(6) = '0' then s(4) := '1'; end if;
			end if;
		end if;
		supp <= s;
	end process;
end architecture;
