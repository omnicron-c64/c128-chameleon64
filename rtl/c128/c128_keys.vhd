-- -----------------------------------------------------------------------
-- C128 extra keys from a PS/2 keyboard (Chameleon C128 cartridge-core build)
--
-- The C64 keyboard on the real machine has none of the C128's extra keys; they
-- come from a PS/2 keyboard, using keys the C64 mapping
-- (fpga64_keyboard_matrix) leaves free:
--   TAB -> TAB          `      -> ESC        F12    -> HELP
--   End -> LINE FEED    Insert -> ALT        Scroll Lock -> NO SCROLL
--   Caps Lock -> CAPS LOCK (toggles, read on the 8502 port bit 6)
-- In C128 mode (c128kp = '1', also CP/M) the keypad is the C128 keypad
-- (0-9 + - . Enter) and the arrow keys are the C128's separate cursor keys;
-- in C64 mode they stay the joystick emulation and C64 cursor keys of
-- fpga64_keyboard_matrix, and these positions read as released.
--
-- keys: low = pressed, index = line*8 + bit for the extra lines K0-K2 ($D02F
-- bits 0-2); a pressed key pulls bit "bit" of CIA 1 port B low while its line
-- is driven low.
--   K0: 0 HELP  1 KP8 2 KP5 3 TAB       4 KP2   5 KP4  6 KP7   7 KP1
--   K1: 0 ESC   1 KP+ 2 KP- 3 LINE FEED 4 ENTER 5 KP6  6 KP9   7 KP3
--   K2: 0 ALT   1 KP0 2 KP. 3 UP        4 DOWN  5 LEFT 6 RIGHT 7 NO SCROLL
-- -----------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;

entity c128_keys is
	port (
		clk         : in  std_logic;
		theScanCode : in  unsigned(7 downto 0);
		newScanCode : in  std_logic;
		c128kp      : in  std_logic := '0';
		keys        : out std_logic_vector(23 downto 0);
		caps_n      : out std_logic
	);
end c128_keys;

architecture rtl of c128_keys is
	-- keypad and cursor-key positions (forced released in C64 mode)
	constant KPMASK : std_logic_vector(23 downto 0) := "011111101111011011110110";
	signal c64m  : std_logic_vector(23 downto 0);
	signal ext   : std_logic := '0';
	signal rel   : std_logic := '0';
	signal k     : std_logic_vector(23 downto 0) := (others => '1');
	signal caps  : std_logic := '0';
	signal capsd : std_logic := '0';   -- Caps Lock held (toggle on press only)
begin
	process(clk)
	begin
		if rising_edge(clk) then
			if newScanCode = '1' then
				if theScanCode = X"E0" then
					ext <= '1';
				elsif theScanCode = X"F0" then
					rel <= '1';
				else
					ext <= '0';
					rel <= '0';
					case theScanCode is
					when X"0D" => k(3)  <= rel;                            -- TAB
					when X"0E" => k(8)  <= rel;                            -- ` = ESC
					when X"07" => k(0)  <= rel;                            -- F12 = HELP
					when X"69" => if ext = '1' then k(11) <= rel;          -- End = LINE FEED
					              else k(7) <= rel; end if;                -- KP1
					when X"70" => if ext = '1' then k(16) <= rel;          -- Insert = ALT
					              else k(17) <= rel; end if;               -- KP0
					when X"7E" => k(23) <= rel;                            -- Scroll Lock = NO SCROLL
					when X"72" => if ext = '1' then k(20) <= rel;          -- DOWN
					              else k(4) <= rel; end if;                -- KP2
					when X"7A" => if ext = '0' then k(15) <= rel; end if;  -- KP3
					when X"6B" => if ext = '1' then k(21) <= rel;          -- LEFT
					              else k(5) <= rel; end if;                -- KP4
					when X"73" => k(2)  <= rel;                            -- KP5
					when X"74" => if ext = '1' then k(22) <= rel;          -- RIGHT
					              else k(13) <= rel; end if;               -- KP6
					when X"6C" => if ext = '0' then k(6) <= rel; end if;   -- KP7 (not Home)
					when X"75" => if ext = '1' then k(19) <= rel;          -- UP
					              else k(1) <= rel; end if;                -- KP8
					when X"7D" => if ext = '0' then k(14) <= rel; end if;  -- KP9 (not Page Up)
					when X"79" => k(9)  <= rel;                            -- KP+
					when X"7B" => k(10) <= rel;                            -- KP-
					when X"71" => if ext = '0' then k(18) <= rel; end if;  -- KP. (not Delete)
					when X"5A" => if ext = '1' then k(12) <= rel; end if;  -- KP Enter
					when X"58" =>                                          -- Caps Lock
						if rel = '0' and capsd = '0' then
							caps <= not caps;
						end if;
						capsd <= not rel;
					when others => null;
					end case;
				end if;
			end if;
		end if;
	end process;
	c64m <= (others => not c128kp);
	keys <= k or (KPMASK and c64m);
	caps_n <= not caps;
end architecture;
