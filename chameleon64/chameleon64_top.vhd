-- -----------------------------------------------------------------------
--
-- Toplevel file for Turbo Chameleon 64 V1
--

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;

library work;
use work.demistify_config_pkg.all;

-- -----------------------------------------------------------------------

entity chameleon64_top is
generic (
	resetCycles: integer := 131071
);
port (
-- Clocks
	clk8 : in std_logic;
	phi2_n : in std_logic;
	dotclock_n : in std_logic;

-- Bus
	romlh_n : in std_logic;
	ioef_n : in std_logic;

-- Buttons
	freeze_n : in std_logic;

-- MMC/SPI
	spi_miso : in std_logic;
	mmc_cd_n : in std_logic;
	mmc_wp : in std_logic;

-- MUX CPLD
	mux_clk : out std_logic;
	mux : out unsigned(3 downto 0);
	mux_d : out unsigned(3 downto 0);
	mux_q : in unsigned(3 downto 0);

-- USART
	usart_tx : in std_logic;
	usart_clk : in std_logic;
	usart_rts : in std_logic;
	usart_cts : in std_logic;

-- SDRam
	ram_clk : out std_logic;
	ram_data : inout std_logic_vector(15 downto 0);
	ram_addr : out std_logic_vector(12 downto 0);
	ram_we_n : out std_logic;
	ram_ras_n : out std_logic;
	ram_cas_n : out std_logic;
	ram_ba_0 : out std_logic;
	ram_ba_1 : out std_logic;
	ram_ldqm : out std_logic;
	ram_udqm : out std_logic;

-- Video
	red : out unsigned(4 downto 0);
	grn : out unsigned(4 downto 0);
	blu : out unsigned(4 downto 0);
	hsync_n : out std_logic;
	vsync_n : out std_logic;

-- Audio
	sigma_l : out std_logic;
	sigma_r : out std_logic
);
end entity;

-- -----------------------------------------------------------------------

architecture rtl of chameleon64_top is
   constant reset_cycles : integer := 131071;
	
-- System clocks
	signal clk_100 : std_logic;
	signal clk_50 : std_logic;
	signal pll_locked : std_logic;
	signal clk27 : std_logic;
	signal guest_led : std_logic;
	-- OSD visibility (snooped from the controller's OSD enable command)
	signal osd_cnt     : unsigned(4 downto 0) := (others => '0');
	signal osd_sbuf    : std_logic_vector(6 downto 0) := (others => '0');
	signal osd_visible : std_logic := '0';
	signal osd_vis_s   : std_logic_vector(1 downto 0) := (others => '0');
	signal c64_keys_guest : std_logic_vector(63 downto 0);
	
-- Global signals
	signal reset_8 : std_logic;
	signal reset_100 : std_logic;
	signal reset : std_logic;
	signal reset_n : std_logic;
	signal reset_core : std_logic;
	
-- MUX
	signal mux_clk_reg : std_logic := '0';
	signal mux_reg : unsigned(3 downto 0) := (others => '1');
	signal mux_d_reg : unsigned(3 downto 0) := (others => '1');
	signal mux_d_regd : unsigned(3 downto 0) := (others => '1');
	signal mux_regd : unsigned(3 downto 0) := (others => '1');

-- LEDs
	signal led_green : std_logic;
	signal led_red : std_logic;
	signal socleds : std_logic_vector(7 downto 0);

-- PS/2 Keyboard
	signal ps2_keyboard_clk_in : std_logic;
	signal ps2_keyboard_dat_in : std_logic;
	signal ps2_keyboard_clk_out : std_logic;
	signal ps2_keyboard_dat_out : std_logic;

-- PS/2 Mouse
	signal ps2_mouse_clk_in: std_logic;
	signal ps2_mouse_dat_in: std_logic;
	signal ps2_mouse_clk_out: std_logic;
	signal ps2_mouse_dat_out: std_logic;
	
	signal intercept : std_logic;

-- SD card
	signal spi_mosi : std_logic;
	signal mmc_cs : std_logic;
	signal spi_clk : std_logic;
	signal spi_ack : std_logic;
	signal spi_req : std_logic;

-- internal SPI signals

	signal spi_do : std_logic;
	signal spi_toguest : std_logic;
	signal spi_fromguest : std_logic;
	signal spi_ss2 : std_logic;
	signal spi_ss3 : std_logic;
	signal spi_ss4 : std_logic;
	signal conf_data0 : std_logic;
	signal spi_clk_int : std_logic;
	
-- RTC

	signal rtc_cs : std_logic;
	
-- RS232 serial
	signal rs232_rxd : std_logic;
	signal rs232_txd : std_logic;
	signal midi_rxd : std_logic;
	signal midi_txd : std_logic;

-- IO
	signal ena_1mhz : std_logic;
	signal button_reset_n : std_logic;
	signal real_reset : std_logic;
	signal guest_rst_out : std_logic;
	signal guest_rst_s : std_logic_vector(1 downto 0) := "00";
	signal full_reset_n : std_logic := '1';
	signal long_cnt : unsigned(27 downto 0) := (others => '0');

	signal no_clock : std_logic;
	signal docking_station : std_logic;
	signal c64_keys : unsigned(64 downto 0);
	signal c64_restore_key_n : std_logic;
	signal c64_nmi_n : std_logic;
	signal c64_joy1 : unsigned(6 downto 0);
	signal c64_joy2 : unsigned(6 downto 0);
	signal c64_joy3 : unsigned(6 downto 0);
	signal c64_joy4 : unsigned(6 downto 0);
	signal joy1 : unsigned(demistify_joybits-1 downto 0);
	signal joy2 : unsigned(demistify_joybits-1 downto 0);
	signal joy3 : unsigned(demistify_joybits-1 downto 0);
	signal joy4 : unsigned(demistify_joybits-1 downto 0);
	signal usart_rx : std_logic:='1'; -- Safe default
	signal usb_req, usb_we : std_logic;
	signal usb_ack_s : std_logic_vector(1 downto 0) := "00";
	signal usb_a : unsigned(31 downto 0);
	signal usb_d : unsigned(7 downto 0) := (others => '0');
	signal usb_q : unsigned(7 downto 0);
	signal usb_reconfig : std_logic := '0';
	signal recfg_cnt : unsigned(22 downto 0) := (others => '0');
	signal dbg_ack_guest : std_logic;
	signal dbg_rdata_guest : std_logic_vector(7 downto 0);
	signal ir_data : std_logic;

-- Debounced buttons
	signal menu_button_n : std_logic;
	signal freeze_button_n : std_logic;

-- Amiga keyboard on docking station
	signal amiga_reset_n : std_logic;
	signal amiga_key : unsigned(7 downto 0);
	signal amiga_key_stb : std_logic;

	signal vga_csync : std_logic;
	signal vga_hsync : std_logic;
	signal vga_vsync : std_logic;
	signal vga_red : std_logic_vector(7 downto 0);
	signal vga_green : std_logic_vector(7 downto 0);
	signal vga_blue : std_logic_vector(7 downto 0);
	
	signal red_dithered :unsigned(7 downto 0);
	signal grn_dithered :unsigned(7 downto 0);
	signal blu_dithered :unsigned(7 downto 0);
	signal hsync_n_dithered : std_logic;
	signal vsync_n_dithered : std_logic;
	
	signal iec_atn_in : std_logic;
	signal iec_dat_in : std_logic;
	signal iec_clk_in : std_logic;
	signal iec_atn_out : std_logic;
	signal iec_dat_out : std_logic;
	signal iec_clk_out : std_logic;
	signal iec_atn_out_r : std_logic;
	signal iec_dat_out_r : std_logic;
	signal iec_clk_out_r : std_logic;
	signal iec_srq_in : std_logic;
	signal iec_srq_out : std_logic;
	signal iec_srq_out_r : std_logic;

-- real C64 bus
	signal phi_end_1 : std_logic;
	signal bus_phi_tog : std_logic := '0';
	signal bus_irq_n : std_logic;
	signal bus_ba : std_logic;
	signal io_cs, io_we : std_logic;
	signal io_a : unsigned(15 downto 0);
	signal io_d, io_q : unsigned(7 downto 0);
	signal guest_cs, guest_we : std_logic;
	signal guest_a : std_logic_vector(15 downto 0);
	signal guest_d : std_logic_vector(7 downto 0);
	signal bus_run : std_logic := '0';
	signal bus_keys : std_logic_vector(63 downto 0);
	signal bus_joy1, bus_joy2 : std_logic_vector(4 downto 0);
	signal init_idx : integer range 0 to 15 := 0;
	signal init_cs : std_logic := '0';
	signal init_a : unsigned(15 downto 0) := (others => '0');
	signal init_d : unsigned(7 downto 0) := (others => '0');
	signal init_wait : unsigned(23 downto 0) := (others => '0');
	type init_list_t is array(0 to 7) of unsigned(23 downto 0);
	-- real VIC: screen off (no badlines, BA stays high), no sprites, no IRQs; real SID silent;
	-- real CIA interrupts masked (the KERNAL sets them up again)
	constant init_list : init_list_t := (
		X"D0110B", X"D01500", X"D01A00", X"D0190F", X"D41800", X"DC0D7F", X"DD0D7F", X"D0110B");
	-- an 8-entry table: build it from logic, not one M9K per bit (block RAM is full)
	attribute romstyle : string;
	attribute romstyle of init_list : constant is "logic";
begin

rtc_cs<='0';

-- -----------------------------------------------------------------------
-- Clocks and PLL
-- -----------------------------------------------------------------------

	clocks: entity work.hostclocks
	port map
	(
		inclk0 => clk8,
		c0 => clk_100,
		c1 => clk_50,
		locked => pll_locked	
	);

	clk27pll : entity work.pll_8_27
	port map
	(
		inclk0 => clk8,
		c0 => clk27,
		locked => open
	);

	my1mhz : entity work.chameleon_1mhz
	generic map (
		-- Timer calibration. Clock speed in Mhz.
		clk_ticks_per_usec => 100
	)
	port map(
		clk => clk_100,
		ena_1mhz => ena_1mhz
	);

	-- Reset handling

	myReset : entity work.gen_reset
	generic map (
		resetCycles => reset_cycles
	)
	port map (
		clk => clk8,
		enable => '1',
		button => not pll_locked,  -- reset button now resets only the C64 (see C64_RESET_N)
		reset => reset_8
	);
		
	process(clk_100,reset_8)
	begin
		if rising_edge(clk_100) then
			reset_100<=reset_8;
			reset<=reset_100;
		end if;
	end process;
	
	-- Synchronize outgoing IEC signals to clk_100
	process(clk_100)
	begin
		if rising_edge(clk_100) then
			iec_clk_out_r<=iec_clk_out;
			iec_dat_out_r<=iec_dat_out;
			iec_atn_out_r<=iec_atn_out;
			iec_srq_out_r<=iec_srq_out;
		end if;
	end process;

	-- IO handling
	
	myIO : entity work.chameleon_io
	generic map (
		enable_docking_station => false,   -- no docking station in cartridge mode
		enable_docking_irq => false,
		enable_c64_joykeyb => false,  -- the bus now carries the C64 core's SID/CIA accesses
		enable_c64_4player => false,
		enable_raw_spi => true,
		enable_iec_access =>true
	)
	port map (
	-- Clocks
		clk => clk_100,
		clk_mux => clk_100,
		ena_1mhz => ena_1mhz,
		reset => reset,
		
		no_clock => no_clock,
		docking_station => docking_station,
		
		-- Chameleon FPGA pins
		-- C64 Clocks
		phi2_n => phi2_n,
		dotclock_n => dotclock_n, 
		-- C64 cartridge control lines
		io_ef_n => ioef_n,
		rom_lh_n => romlh_n,
		-- SPI bus
		spi_miso => spi_miso,
		-- CPLD multiplexer
		mux_clk => mux_clk,
		mux => mux,
		mux_d => mux_d,
		mux_q => mux_q,
		
		to_usb_rx => usart_rx,

		-- SPI raw signals (enable_raw_spi must be set to true)
		rtc_cs => rtc_cs,
		mmc_cs_n => mmc_cs,
		spi_raw_clk => spi_clk,
		spi_raw_mosi => spi_mosi,
		spi_raw_req => spi_req,
		spi_raw_ack => spi_ack,

		-- LEDs
		led_green => led_green,
		led_red => led_red,
		ir => ir_data,
	
		-- PS/2 Keyboard
		ps2_keyboard_clk_out => ps2_keyboard_clk_out,
		ps2_keyboard_dat_out => ps2_keyboard_dat_out,
		ps2_keyboard_clk_in => ps2_keyboard_clk_in,
		ps2_keyboard_dat_in => ps2_keyboard_dat_in,

		-- PS/2 Mouse
		ps2_mouse_clk_out => ps2_mouse_clk_out,
		ps2_mouse_dat_out => ps2_mouse_dat_out,
		ps2_mouse_clk_in => ps2_mouse_clk_in,
		ps2_mouse_dat_in => ps2_mouse_dat_in,

		-- Buttons
		button_reset_n => button_reset_n,

		-- Joysticks
		joystick1 => open,   -- C64 joysticks/keyboard now come from the core's scanner
		joystick2 => open,
		joystick3 => c64_joy3,
		joystick4 => c64_joy4,

		-- Keyboards
		keys => open,
		restore_key_n => c64_restore_key_n,
		c64_nmi_n => c64_nmi_n,
		-- right button: also pull the real C64's /RESET low while it is held, as a
		-- real reset button does, so the C64's SID and CIAs are reset too (a SID
		-- left mid-music made SS5 read $D600 <> 0, take it for a C128 VDC and hang)
		c64_reset_out => real_reset,

		-- C64 bus: one access per phi2 cycle (Ultimax, 6510 halted by DMA)
		phi_end_1 => phi_end_1,
		c64_irq_n => bus_irq_n,
		c64_ba => bus_ba,
		c64_cs => io_cs,
		c64_we => io_we,
		c64_a => io_a,
		c64_d => io_d,
		c64_q => io_q,

		amiga_reset_n => amiga_reset_n,
		amiga_trigger => amiga_key_stb,
		amiga_scancode => amiga_key,

		midi_txd => midi_txd,
		midi_rxd => midi_rxd,

		iec_atn_out => iec_atn_out_r,
		iec_dat_out => iec_dat_out_r,
		iec_clk_out => iec_clk_out_r,
		iec_srq_out => iec_srq_out_r,
		iec_atn_in => iec_atn_in,
		iec_dat_in => iec_dat_in,
		iec_clk_in => iec_clk_in,
		iec_srq_in => iec_srq_in
	);

	rs232_rxd <= '1';

	-- Input mapping
	
	mergeinputs : entity work.chameleon_mergeinputs
	generic map (
		joybits => demistify_joybits,
		button1=>demistify_button1,
		button2=>demistify_button2,
		button3=>demistify_button3,
		button4=>demistify_button4,
		button5=>demistify_button5,
		button6=>demistify_button6
	)
	port map (
		clk => clk_100,
		reset_n => reset_n,
		ena_1mhz => ena_1mhz,
		ir_data => '1',   -- CDTV IR remote decoder dropped to save logic
		button_menu_n => usart_cts,
		button_freeze_n => freeze_n,
		button_reset_n => button_reset_n,

		c64_joy1 => c64_joy1,
		c64_joy2 => c64_joy2,
		c64_joy3 => c64_joy3,
		c64_joy4 => c64_joy4,
		c64_keys => c64_keys(63 downto 0),
		c64_joykey_ena => osd_vis_s(1), -- C64 keys drive the menu only while it is shown

		-- not c64_nmi_n: the real /NMI also carries CIA 2 NMIs, which would freeze the cartridge
		c64_restore_in => c64_restore_key_n,
		c64_restore_out => c64_keys(64),

		joy1_out => joy1,
		joy2_out => joy2,
		joy3_out => joy3,
		joy4_out => joy4,
		menu_out_n => menu_button_n,
		freeze_out_n => freeze_button_n,

		usart_cts => '1',   -- USB link now handled by chameleon_usb below
		usart_rxd => '1',
		usart_txd => open,
		usart_clk => '0'
	);


	-- USB debug interface (chacocmd --dumpmem/--readmem/--writemem) and reconfig.
	-- Replaces DeMiSTify's reconfig-only USB module.
	usb : entity work.chameleon_usb
	port map (
		clk => clk_100,
		req => usb_req,
		ack => usb_ack_s(1),
		we => usb_we,
		a => usb_a,
		d => usb_d,
		q => usb_q,
		reconfig => usb_reconfig,
		reconfig_slot => X"0",
		flashslot => open,
		serial_clk => usart_clk,
		serial_rxd => usart_tx,
		serial_txd => usart_rx,
		serial_cts_n => usart_rts,
		serial_debug_trigger => open,
		serial_debug_data => open,
		remote_reset => open
	);

	process(clk_100)
	begin
		if rising_edge(clk_100) then
			usb_ack_s <= usb_ack_s(0) & dbg_ack_guest;
			usb_d <= unsigned(dbg_rdata_guest);
			-- freeze + reset held together (~80 ms): back to the Chameleon menu (slot 0)
			if freeze_n = '0' and button_reset_n = '0' then
				if recfg_cnt(22) = '0' then
					recfg_cnt <= recfg_cnt + 1;
				end if;
			else
				recfg_cnt <= (others => '0');
			end if;
			usb_reconfig <= recfg_cnt(22);
		end if;
	end process;

	-- Guest core
	
	midi_txd<='1';

	spi_do <= spi_miso when spi_ss4='0' else 'Z';
	spi_fromguest <= spi_do;

	guest: COMPONENT c64_mist_top
	PORT map
	(
		CLOCK_27 => clk27,
--		RESET_N => reset_n,
		-- clocks
		LED => guest_led,
	
		-- SDRAM
		SDRAM_DQ => ram_data,
		SDRAM_A => ram_addr,
		SDRAM_DQML => ram_ldqm,
		SDRAM_DQMH => ram_udqm,
		SDRAM_nWE => ram_we_n,
		SDRAM_nCAS => ram_cas_n,
		SDRAM_nRAS => ram_ras_n,
--		SDRAM_nCS => ram_cs_n,	-- Hardwired on TC64
		SDRAM_BA(0) => ram_ba_0,
		SDRAM_BA(1) => ram_ba_1,
		SDRAM_CLK => ram_clk,
--		SDRAM_CKE => ram_cke, -- Hardwired on TC64

		-- SPI interface to control module
		SPI_DO => spi_do,
		SPI_DI => spi_toguest,
		SPI_SCK => spi_clk_int,
		SPI_SS2	=> spi_ss2,
		SPI_SS3 => spi_ss3,
		SPI_SS4	=> spi_ss4,			
		CONF_DATA0 => conf_data0,
		-- Video output
		VGA_HS => vga_hsync,
		VGA_VS => vga_vsync,
		VGA_R => vga_red(7 downto 2),
		VGA_G => vga_green(7 downto 2),
		VGA_B => vga_blue(7 downto 2),
		-- Keyboard
--		PS2_CLK_IN => ps2_keyboard_clk_in or intercept,
--		PS2_DAT_IN => ps2_keyboard_dat_in or intercept,
		C64_KEYS => c64_keys_guest,
		C64_RESTORE_N => c64_keys(64),
		C64_FREEZE_N => freeze_button_n, -- middle button
		C64_RESET_N => button_reset_n,    -- right button: C64 reset, disk stays mounted
		C64_FULL_RESET_N => full_reset_n, -- right button held ~2 s: full reset (Kawari too)
		C64_RESET_OUT => guest_rst_out,   -- every C64 reset: real C64 /RESET too
		DOTCLK => dotclock_n,
		BUS_PHI_TOG => bus_phi_tog,
		BUS_RUN => bus_run,
		BUS_CS => guest_cs,
		BUS_WE => guest_we,
		BUS_A => guest_a,
		BUS_D => guest_d,
		BUS_Q => std_logic_vector(io_q),
		BUS_IRQ_N => bus_irq_n,
		BUS_NMI_N => c64_nmi_n,
		BUS_SCAN => osd_vis_s(1),
		BUS_KEYS => bus_keys,
		BUS_JOY1 => bus_joy1,
		BUS_JOY2 => bus_joy2,
		IEC_ATN_O => iec_atn_out,
		IEC_CLK_O => iec_clk_out,
		IEC_DATA_O => iec_dat_out,
		IEC_SRQ_O => iec_srq_out,
		IEC_CLK_I => iec_clk_in,
		IEC_DATA_I => iec_dat_in,
		IEC_SRQ_I => iec_srq_in,
		DBG_REQ => usb_req,
		DBG_WE => usb_we,
		DBG_ADDR => std_logic_vector(usb_a),
		DBG_WDATA => std_logic_vector(usb_q),
		DBG_RDATA => dbg_rdata_guest,
		DBG_ACK => dbg_ack_guest,
		-- Auxiliary signals
--		TAPE_BUTTON_N => freeze_button_n and joy1(7) and joy2(7),
--		IEC_ATN_I => iec_atn_in,
--		IEC_DATA_I => iec_dat_in,
--		IEC_CLK_I => iec_clk_in,
--		IEC_ATN_O => iec_atn_out,
--		IEC_DATA_O => iec_dat_out,
--		IEC_CLK_O => iec_clk_out,
		-- Audio output
		AUDIO_L => open,   -- the real SID plays; the FPGA SID is muted
		AUDIO_R => open,
		UART_RX => '1',
		UART_TX => open
	);
	
	-- Real C64 bus. After the C64's clock is found, the init list is written (one
	-- write per phi2 cycle, started only while BA is high), then the C64 core owns the
	-- bus: its address/data are taken as they are; chameleon_io samples them in step.
	process(clk_100)
	begin
		if rising_edge(clk_100) then
			if phi_end_1 = '1' then
				bus_phi_tog <= not bus_phi_tog;
			end if;
			if reset = '1' or no_clock = '1' then
				bus_run <= '0';
				init_idx <= 0;
				init_cs <= '0';
				init_wait <= (others => '0');
			elsif bus_run = '0' and phi_end_1 = '1' then
				init_cs <= '0';
				if init_wait(16) = '0' then
					init_wait <= init_wait + 1;      -- 65536 phi2 cycles (~66 ms) after the C64 clock appears
				elsif init_cs = '0' and bus_ba = '1' then
					init_a <= init_list(init_idx)(23 downto 8);
					init_d <= init_list(init_idx)(7 downto 0);
					init_cs <= '1';
				elsif init_cs = '1' then
					if init_idx = 7 then
						bus_run <= '1';
					else
						init_idx <= init_idx + 1;
					end if;
				end if;
			end if;
		end if;
	end process;

	-- menu input: the core scans the real keyboard and joysticks while the menu is shown
	c64_keys(63 downto 0) <= unsigned(bus_keys) when osd_vis_s(1) = '1' else (others => '1');
	c64_joy1 <= "11" & unsigned(bus_joy1) when osd_vis_s(1) = '1' else (others => '1');
	c64_joy2 <= "11" & unsigned(bus_joy2) when osd_vis_s(1) = '1' else (others => '1');
	sigma_l <= '0';
	sigma_r <= '0';

	-- real C64 /RESET: while the right button is held, and for every C64 reset of the
	-- core (OSD Reset / Full Reset, cartridge load, ...), which lasts at least ~2 ms
	-- and ends before the core's CPU starts
	process(clk_100)
	begin
		if rising_edge(clk_100) then
			guest_rst_s <= guest_rst_s(0) & guest_rst_out;
			-- long press: right button held for 2 s (200M clk_100 ticks)
			if button_reset_n = '1' then
				long_cnt <= (others => '0');
				full_reset_n <= '1';
			elsif long_cnt = to_unsigned(200000000, 28) then
				full_reset_n <= '0';
			else
				long_cnt <= long_cnt + 1;
			end if;
		end if;
	end process;
	real_reset <= (not button_reset_n) or guest_rst_s(1);

	io_cs <= init_cs when bus_run = '0' else guest_cs;
	io_we <= '1' when bus_run = '0' else guest_we;
	io_a  <= init_a when bus_run = '0' else unsigned(guest_a);
	io_d  <= init_d when bus_run = '0' else unsigned(guest_d);

	-- Track OSD visibility: same decode as the guest's osd.v (0x40 off / 0x41 on, on SS3).
	process(spi_clk_int, spi_ss3)
	begin
		if spi_ss3 = '1' then
			osd_cnt <= (others => '0');
		elsif rising_edge(spi_clk_int) then
			osd_sbuf <= osd_sbuf(5 downto 0) & spi_toguest;
			if osd_cnt < 15 then
				osd_cnt <= osd_cnt + 1;
			else
				osd_cnt <= to_unsigned(8, 5);
			end if;
			if osd_cnt = 7 and osd_sbuf(6 downto 3) = "0100" then
				osd_visible <= spi_toguest;
			end if;
		end if;
	end process;

	process(clk_100)
	begin
		if rising_edge(clk_100) then
			osd_vis_s <= osd_vis_s(0) & osd_visible;
		end if;
	end process;

	-- Real C64 keys go to the core only while the menu is hidden.
	c64_keys_guest <= (others => '1') when osd_vis_s(1) = '1' else std_logic_vector(c64_keys(63 downto 0));

	-- MiST LED is active-low (lit during disk/tape/file activity); Chameleon LEDs are active-high.
	led_red <= not guest_led;

	-- Safe defaults if we haven't connected the IEC signals.
--	iec_atn_out<='1';  -- now driven by the guest (Chameleon IEC socket option)
--	iec_dat_out<='1';
--	iec_clk_out<='1';
	
	-- invert sync for Chameleon V1 hardware
	
	red<=unsigned(vga_red(7 downto 3));
	grn<=unsigned(vga_green(7 downto 3));
	blu<=unsigned(vga_blue(7 downto 3));
	hsync_n<=not vga_hsync;
	vsync_n<=not vga_vsync;


	-- Pass internal signals to external SPI interface
	spi_clk <= spi_clk_int;

	controller : entity work.substitute_mcu
	generic map (
		-- joybits => demistify_joybits,  -- Define this to 9 or more in demistify_config_pkg if the core needs more than 4 joystick buttons.
		sysclk_frequency => 500,
		debug => false,
		jtag_uart => false,
		SPI_FASTBIT => 0, -- Reducing this will make SPI comms faster, for cores which are clocked fast enough.
		-- SPI_INTERNALBIT => 0, -- This will make SPI comms faster, for cores which are clocked fast enough.
		SPI_EXTERNALCLK => true -- V1 hardware has external limitations on SD card speed.
	)
	port map (
		clk => clk_50,
		reset_in => not reset,
		reset_out => reset_n,

		-- SPI signals
		spi_miso => spi_miso,
		spi_mosi	=> spi_mosi,
		spi_clk => spi_clk_int,
		spi_cs => mmc_cs,
		spi_fromguest => spi_fromguest,
		spi_toguest => spi_toguest,
		spi_ss2 => spi_ss2,
		spi_ss3 => spi_ss3,
		spi_ss4 => spi_ss4,
		conf_data0 => conf_data0,
		spi_req => spi_req,
		spi_ack => spi_ack,
		
		-- PS/2 signals
		ps2k_clk_in => ps2_keyboard_clk_in,
		ps2k_dat_in => ps2_keyboard_dat_in,
		ps2k_clk_out => ps2_keyboard_clk_out,
		ps2k_dat_out => ps2_keyboard_dat_out,
		ps2m_clk_in => ps2_mouse_clk_in,
		ps2m_dat_in => ps2_mouse_dat_in,
		ps2m_clk_out => ps2_mouse_clk_out,
		ps2m_dat_out => ps2_mouse_dat_out,

		-- Joysticks

		joy1 => std_logic_vector(joy1),
		joy2 => std_logic_vector(joy2),
		joy3 => std_logic_vector(joy3),
		joy4 => std_logic_vector(joy4),

		buttons => (0=>menu_button_n,others=>'0'),

		-- UART
		rxd => rs232_rxd,
		txd => rs232_txd,
		
		intercept => intercept
	);

led_green<=not spi_ss4;

end architecture;
