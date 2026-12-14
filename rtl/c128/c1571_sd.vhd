---------------------------------------------------------------------------------
-- 1571 (or 1541) drive with D64/D71/G64 images from the SD card.
--
-- Based on c1541_sd (Dar, MiST): mist_sd_card loads one track of the image into a
-- buffer, gcr_floppy turns it into GCR bytes. The drive logic is c1571_logic (from
-- C128_MiSTer's c157x_logic) and runs on clk (the C64 clock), with ph2 enables
-- placed by fpga64_sid_iec so that its ROM fetches from SDRAM are always in time.
-- mist_sd_card and gcr_floppy stay on clk32.
---------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.numeric_std.all;

entity c1571_sd is
port(
	clk32 : in std_logic;   -- SD side, GCR
	clk   : in std_logic;   -- drive logic (C64 clock)
	reset : in std_logic;
	enable : in std_logic := '1';   -- 0: drive off the bus (held in reset)

	drv_mode : in std_logic_vector(1 downto 0);  -- "10" 1571, "00" 1541
	drv_num  : in std_logic_vector(1 downto 0) := "00";  -- device number - 8
	ph2_r    : in std_logic_vector(1 downto 0);  -- clk domain: [0] 1 MHz, [1] 2 MHz
	ph2_f    : in std_logic_vector(1 downto 0);

	disk_change : in std_logic;
	disk_mount  : in std_logic := '1';
	disk_readonly : in std_logic;
	disk_g64    : in std_logic := '0';
	disk_ds     : in std_logic := '0';   -- double sided image (D71)

	-- serial bus, line levels (1 = released), clk domain
	iec_atn_i  : in std_logic;
	iec_data_i : in std_logic;
	iec_clk_i  : in std_logic;
	iec_fclk_i : in std_logic;
	iec_data_o : out std_logic;
	iec_clk_o  : out std_logic;
	iec_fclk_o : out std_logic;

	sd_lba         : out std_logic_vector(31 downto 0);
	sd_cnt         : out std_logic_vector(7 downto 0);
	sd_rd          : out std_logic;
	sd_wr          : out std_logic;
	sd_ack         : in  std_logic;
	sd_buff_addr   : in  std_logic_vector(16 downto 0);
	sd_buff_dout   : in  std_logic_vector(7 downto 0);
	sd_buff_din    : out std_logic_vector(7 downto 0);
	sd_buff_wr     : in std_logic;

	rom_addr : out std_logic_vector(14 downto 0);  -- clk domain
	rom_data : in  std_logic_vector(7 downto 0);

	led      : out std_logic;
	dbg_mtr  : out std_logic;
	dbg_mhz2 : out std_logic;
	dbg_drv  : out std_logic_vector(23 downto 0);
	dbg_trk  : out std_logic_vector(7 downto 0)
);
end c1571_sd;

architecture struct of c1571_sd is

signal floppy_ram_addr : std_logic_vector(12 downto 0);
signal floppy_ram_di   : std_logic_vector( 7 downto 0);
signal floppy_ram_do   : std_logic_vector( 7 downto 0);
signal floppy_ram_we   : std_logic;

-- clk32 side
signal gcr_din   : std_logic_vector(7 downto 0);
signal gcr_dout  : std_logic_vector(7 downto 0);
signal sync_n    : std_logic;
signal byte_n    : std_logic;
signal mode, mtr, act, side : std_logic;
signal stp, freq : std_logic_vector(1 downto 0);

-- clk side (drive logic)
signal d_gcr_dout : std_logic_vector(7 downto 0);
signal d_mode, d_mtr, d_act, d_side : std_logic;
signal d_stp, d_freq : std_logic_vector(1 downto 0);
signal d_din_s1, d_din : std_logic_vector(7 downto 0);
signal d_sync_s : std_logic_vector(1 downto 0) := "11";
signal d_byte_s : std_logic_vector(1 downto 0) := "11";
signal d_reset_s : std_logic_vector(1 downto 0) := "11";
signal d_tr00_s  : std_logic_vector(1 downto 0) := "00";
signal d_wps_s   : std_logic_vector(1 downto 0) := "11";
signal d_off     : std_logic;
signal l_data_o, l_clk_o, l_fclk_o : std_logic;

-- clk -> clk32
signal s_dout1 : std_logic_vector(7 downto 0);
signal s_ctl1, s_ctl2 : std_logic_vector(7 downto 0);

signal mode_r : std_logic;
signal stp_r  : std_logic_vector(1 downto 0);
signal act_r  : std_logic;
signal side_r : std_logic := '0';

signal track_num_dbl     : std_logic_vector(6 downto 0);
signal new_track_num_dbl : std_logic_vector(6 downto 0);
signal new_side          : std_logic := '0';
signal sd_busy           : std_logic;
signal tr00              : std_logic;

signal save_track       : std_logic;
signal track_modified   : std_logic;
signal save_track_stage : std_logic_vector(3 downto 0);

signal id1 : std_logic_vector(7 downto 0);
signal id2 : std_logic_vector(7 downto 0);
signal disk_freq : std_logic_vector(1 downto 0);
signal raw_disk : std_logic;
signal raw_track_len : std_logic_vector(15 downto 0);
signal max_track : std_logic_vector(6 downto 0);

signal wps_flag : std_logic;
signal change_timer : integer;
signal mounted : std_logic := '0';
signal side_ok : std_logic;

component c1571_logic port
	(
		clk          : in  std_logic;
		reset        : in  std_logic;
		drv_mode     : in  std_logic_vector(1 downto 0);
		drv_num      : in  std_logic_vector(1 downto 0);
		ph2_r        : in  std_logic_vector(1 downto 0);
		ph2_f        : in  std_logic_vector(1 downto 0);
		act          : out std_logic;
		iec_clk_in   : in  std_logic;
		iec_data_in  : in  std_logic;
		iec_atn_in   : in  std_logic;
		iec_fclk_in  : in  std_logic;
		iec_clk_out  : out std_logic;
		iec_data_out : out std_logic;
		iec_fclk_out : out std_logic;
		rom_addr     : out std_logic_vector(14 downto 0);
		rom_data     : in  std_logic_vector(7 downto 0);
		gcr_din      : in  std_logic_vector(7 downto 0);
		gcr_dout     : out std_logic_vector(7 downto 0);
		gcr_sync_n   : in  std_logic;
		gcr_byte_n   : in  std_logic;
		side         : out std_logic;
		wps_n        : in  std_logic;
		mode         : out std_logic;
		stp          : out std_logic_vector(1 downto 0);
		mtr          : out std_logic;
		freq         : out std_logic_vector(1 downto 0);
		tr00_sense   : in  std_logic;
		mhz2         : out std_logic;
		dbg          : out std_logic_vector(23 downto 0)
	);
end component c1571_logic;

component mist_sd_card port
	(
		sd_lba         : out std_logic_vector(31 downto 0);
		sd_cnt         : out std_logic_vector(7 downto 0);
		sd_rd          : out std_logic;
		sd_wr          : out std_logic;
		sd_ack         : in  std_logic;

		sd_buff_addr   : in  std_logic_vector(16 downto 0);
		sd_buff_dout   : in  std_logic_vector(7 downto 0);
		sd_buff_din    : out std_logic_vector(7 downto 0);
		sd_buff_wr     : in  std_logic;

		ram_addr       : in  std_logic_vector(12 downto 0);
		ram_di         : in  std_logic_vector(7 downto 0);
		ram_do         : out std_logic_vector(7 downto 0);
		ram_we         : in  std_logic;

		id1            : out std_logic_vector(7 downto 0);
		id2            : out std_logic_vector(7 downto 0);
		freq           : out std_logic_vector(1 downto 0);
		raw            : out std_logic;
		raw_track_len  : out std_logic_vector(15 downto 0);
		max_track      : out std_logic_vector( 6 downto 0);

		save_track     : in  std_logic;
		change         : in  std_logic;
		mount          : in  std_logic;
		g64            : in  std_logic;
		ds             : in  std_logic;
		track          : in  std_logic_vector(6 downto 0);
		side           : in  std_logic;
		busy           : out std_logic;

		clk            : in  std_logic;
		reset          : in  std_logic
	);
end component mist_sd_card;

begin

-- ---------------------------------------------------------------- drive logic (clk)
process (clk)
begin
	if rising_edge(clk) then
		d_reset_s <= d_reset_s(0) & (reset or not enable);
		d_din_s1  <= gcr_din;
		d_din     <= d_din_s1;
		d_sync_s  <= d_sync_s(0) & sync_n;
		d_byte_s  <= d_byte_s(0) & byte_n;
		d_tr00_s  <= d_tr00_s(0) & tr00;
		d_wps_s   <= d_wps_s(0) & not wps_flag;
	end if;
end process;

drv : c1571_logic
port map
(
	clk          => clk,
	reset        => d_reset_s(1),
	drv_mode     => drv_mode,
	drv_num      => drv_num,
	ph2_r        => ph2_r,
	ph2_f        => ph2_f,
	act          => d_act,

	iec_clk_in   => iec_clk_i,
	iec_data_in  => iec_data_i,
	iec_atn_in   => iec_atn_i,
	iec_fclk_in  => iec_fclk_i,
	iec_clk_out  => l_clk_o,
	iec_data_out => l_data_o,
	iec_fclk_out => l_fclk_o,

	rom_addr     => rom_addr,
	rom_data     => rom_data,

	gcr_din      => d_din,
	gcr_dout     => d_gcr_dout,
	gcr_sync_n   => d_sync_s(1),
	gcr_byte_n   => d_byte_s(1),

	side         => d_side,
	wps_n        => d_wps_s(1),
	mode         => d_mode,
	stp          => d_stp,
	mtr          => d_mtr,
	freq         => d_freq,
	tr00_sense   => d_tr00_s(1),
	mhz2         => dbg_mhz2,
	dbg          => dbg_drv
);

-- a drive in reset (or switched off) releases the bus
d_off <= d_reset_s(1);
iec_data_o <= l_data_o or d_off;
iec_clk_o  <= l_clk_o or d_off;
iec_fclk_o <= l_fclk_o or d_off;

-- ---------------------------------------------------------------- to clk32
process (clk32)
begin
	if rising_edge(clk32) then
		s_dout1 <= d_gcr_dout;
		gcr_dout <= s_dout1;
		s_ctl1 <= d_mode & d_mtr & d_act & d_side & d_stp & d_freq;
		s_ctl2 <= s_ctl1;
	end if;
end process;
mode <= s_ctl2(7);
mtr  <= s_ctl2(6);
act  <= s_ctl2(5);
side <= s_ctl2(4);
stp  <= s_ctl2(3 downto 2);
freq <= s_ctl2(1 downto 0);

-- side 1 of a single sided image has no data (unformatted)
side_ok <= mounted and (disk_ds or not new_side) and (not raw_disk or not new_side);

floppy : entity work.gcr_floppy
port map
(
	clk32  => clk32,
	c1541_logic_din  => gcr_din,
	c1541_logic_dout => gcr_dout,
	mode   => mode,
	mtr    => mtr,
	freq   => freq,
	sync_n => sync_n,
	byte_n => byte_n,

	track_num  => new_track_num_dbl(6 downto 1),
	hdr_side   => new_side,
	id1        => id1,
	id2        => id2,
	mounted    => side_ok,
	raw        => raw_disk,
	raw_freq   => disk_freq,
	raw_track_len => raw_track_len,

	ram_addr   => floppy_ram_addr,
	ram_do     => floppy_ram_do,
	ram_di     => floppy_ram_di,
	ram_we     => floppy_ram_we,
	ram_ready  => not sd_busy,

	dbg_sector => open
);

sd: mist_sd_card
port map
(
	clk       => clk32,
	reset     => reset,

	ram_addr => floppy_ram_addr,
	ram_di   => floppy_ram_di,
	ram_do   => floppy_ram_do,
	ram_we   => floppy_ram_we,

	track     => new_track_num_dbl(6 downto 0),
	side      => new_side,
	busy          => sd_busy,
	save_track    => save_track,

	id1           => id1,
	id2           => id2,
	freq          => disk_freq,
	raw           => raw_disk,
	raw_track_len => raw_track_len,

	change        => disk_change,
	mount         => disk_mount,
	g64           => disk_g64,
	ds            => disk_ds,
	max_track     => max_track,

	sd_buff_addr => sd_buff_addr,
	sd_buff_dout => sd_buff_dout,
	sd_buff_din  => sd_buff_din,
	sd_buff_wr   => sd_buff_wr,

	sd_lba  => sd_lba,
	sd_cnt  => sd_cnt,
	sd_rd   => sd_rd,
	sd_wr   => sd_wr,
	sd_ack  => sd_ack
);

wps_flag <= disk_readonly when change_timer = 0 else not disk_readonly;
tr00 <= '1' when track_num_dbl <= "0000010" else '0';

process (clk32,reset)
begin
	if reset = '1' then
		change_timer <= 0;
	elsif rising_edge(clk32) then
		if disk_change = '1' then
			mounted <= disk_mount;
			change_timer <= 1000000;
		elsif change_timer /= 0 then
			change_timer <= change_timer - 1;
		end if;
	end if;
end process;

-- head stepping and track save, as in c1541_sd; a side change behaves like a step
process (clk32)
begin
	if rising_edge(clk32) then
		stp_r <= stp;
		act_r <= act;
		mode_r <= mode;
		side_r <= side;
		if reset = '1' then
			track_num_dbl <= "0100100";
			track_modified <= '0';
			save_track_stage <= X"0";
			new_side <= '0';
		else
			if mtr = '1' then
				if(  (stp_r = "00" and stp = "10")
					or (stp_r = "10" and stp = "01")
					or (stp_r = "01" and stp = "11")
					or (stp_r = "11" and stp = "00")) then
						if track_num_dbl < max_track then
							track_num_dbl <= track_num_dbl + '1';
							if track_modified = '1' then
								if save_track_stage = X"0" then
									save_track_stage <= X"1";
								end if;
							else
								new_track_num_dbl <= track_num_dbl + '1';
							end if;
						end if;
				end if;

				if(  (stp_r = "00" and stp = "11")
					or (stp_r = "10" and stp = "00")
					or (stp_r = "01" and stp = "10")
					or (stp_r = "11" and stp = "01")) then
						if track_num_dbl > "0000010" then
							track_num_dbl <= track_num_dbl - '1';
							if track_modified = '1' then
								if save_track_stage = X"0" then
									save_track_stage <= X"1";
								end if;
							else
								new_track_num_dbl <= track_num_dbl - '1';
							end if;
						end if;
				end if;

				if mode_r = '0' and mode = '1' then -- leaving write mode
					track_modified <= '1';
				end if;
			end if;

			if side_r /= side then
				if track_modified = '1' then
					if save_track_stage = X"0" then
						save_track_stage <= X"1";
					end if;
				else
					new_side <= side;
				end if;
			end if;

			if act = '0' and act_r = '1' then -- stopping activity
				if track_modified = '1' and save_track_stage = X"0" then
					save_track_stage <= X"1";
				end if;
			end if;

			case save_track_stage is
			when X"0" =>
				new_track_num_dbl <= track_num_dbl;
				-- side_r, not side: on the cycle the side changes with a modified track
				-- the save must start before the other side is loaded (as for a step)
				new_side <= side_r;
			when X"1" =>
				save_track <= '1';
				if sd_busy = '1' then
					save_track_stage <= X"2";
				end if;
			when X"2" =>
				save_track_stage <= X"3";
			when X"3" =>
				save_track_stage <= X"4";
			when X"4" =>
				save_track <= '0';
				if sd_busy = '0' then
					save_track_stage <= X"5";
				end if;
			when X"5" =>
				track_modified <= '0';
				save_track_stage <= X"0";
			when others =>
				save_track_stage <= X"0";
			end case;
		end if;
	end if;
end process;

dbg_mtr <= mtr;
dbg_trk <= new_side & new_track_num_dbl;
led <= act;

end struct;
