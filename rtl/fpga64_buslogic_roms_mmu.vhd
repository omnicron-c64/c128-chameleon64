-- -----------------------------------------------------------------------
--
--                                 FPGA 64
--
--     A fully functional commodore 64 implementation in a single FPGA
--
-- -----------------------------------------------------------------------
-- Copyright 2005-2008 by Peter Wendrich (pwsoft@syntiac.com)
-- http://www.syntiac.com/fpga64.html
-- -----------------------------------------------------------------------

-- -----------------------------------------------------------------------
-- Dar 08/03/2014
--
-- Based on mixing both fpga64_buslogic_roms and fpga64_buslogic_nommu
-- RAM should be external SRAM
-- -----------------------------------------------------------------------
-- C128 cartridge-core build (Chameleon V1 on a C64): the C128 memory map,
-- after the C128 MiSTer core's fpga64_buslogic.vhd (Erik Scheffers, 2022),
-- kept registered like the C64 cart core's bus logic.
--  - 128K RAM: systemAddr = bank & address (bank from the MMU, VIC bank from
--    $D506 for the VIC and for REU DMA)
--  - all ROMs, including the character ROM, are read from SDRAM: romAddr is the
--    offset in C128.ROM (loaded from the SD card at boot):
--      $00000 C64 BASIC ($A000) + KERNAL ($E000), 16K
--      $04000 1541 DOS (used by the drive, not here), 16K
--      $08000 C128 KERNAL / editor ($C000-$FFFF), 16K
--      $0C000 C128 BASIC LO ($4000-$7FFF), 16K
--      $10000 C128 BASIC HI ($8000-$BFFF), 16K
--      $14000 character ROM, 8K: first 4K C64 mode, second 4K C128 mode
--  - Z80 (step 4): z80_n = '0' while the Z80 has the bus. Its memory map as in
--    the MiSTer core: $0xxx reads the Z80 BIOS (C128 KERNAL + $1000) when the
--    MMU selects system ROM, $1000-$13FF is colour RAM when I/O is selected,
--    $Dxxx is RAM (writes to $D5xx also reach the MMU); its I/O cycles (z80io,
--    first window only) see the $Dxxx chips.
--  - function ROMs in C128 mode: external = cartridge ROML ($8000-$BFFF) /
--    ROMH ($C000-$FFFF) via cart_slim, internal = cs_ifrom (SDRAM image);
--    open bus when not present
-- -----------------------------------------------------------------------

library IEEE;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

entity fpga64_buslogic is
	port (
		clk : in std_logic;
		reset : in std_logic;

		cpuHasBus : in std_logic;
		aec : in std_logic;
		dma_active : in std_logic;  -- REU DMA: busAddr is the DMA address

		ramData: in unsigned(7 downto 0);

		--   C64 mode   C128 mode
		-- 2 CHAREN     0 = character ROM seen by the VIC
		-- 1 HIRAM      VIC colour RAM bank
		-- 0 LORAM      CPU colour RAM bank
		bankSwitch: in unsigned(2 downto 0);

		-- From the MMU
		c128_n      : in std_logic;             -- "0" C128 mode, "1" C64 mode
		mmu_rombank : in unsigned(1 downto 0);  -- "00" system ROM, "01" internal, "10" external, "11" RAM
		mmu_iosel   : in std_logic;             -- "0" I/O at $D000
		tAddr       : in unsigned(15 downto 0); -- translated address (page 0/1 relocation)
		cpuBank     : in unsigned(1 downto 0);
		vicBank     : in unsigned(1 downto 0);

		-- Z80
		z80_n       : in std_logic := '1';      -- "0" the Z80 has the bus
		z80io       : in std_logic := '0';      -- Z80 I/O cycle (first window, not an interrupt acknowledge)

		-- From cartridge port
		game    : in std_logic;
		exrom   : in std_logic;
		ioE_rom : in std_logic;
		ioF_rom : in std_logic;
		io_sdram : in std_logic := '0';   -- this IO1/IO2 access is cartridge ROM/RAM in SDRAM (freezers)
		max_ram : in std_logic;
		ext_sid_cs : in std_logic;
		ext_cart : in std_logic := '0';   -- C128 mode: external function ROM (cartridge) present
		ifrom_ok : in std_logic := '0';   -- C128 mode: internal function ROM loaded

		busWe: in std_logic;
		busAddr: in unsigned(15 downto 0);
		busData: in unsigned(7 downto 0);
		vicAddr: in unsigned(15 downto 0);
		vicData: in unsigned(7 downto 0);
		sidData: in unsigned(7 downto 0);
		mmuData: in unsigned(7 downto 0);
		vdcData: in unsigned(7 downto 0);
		colorData: in unsigned(3 downto 0);
		cia1Data: in unsigned(7 downto 0);
		cia2Data: in unsigned(7 downto 0);
		lastVicData : in unsigned(7 downto 0);

		systemWe: out std_logic;
		systemAddr: out unsigned(17 downto 0);
		romAddr: out unsigned(16 downto 0);
		dataToCpu : out unsigned(7 downto 0);
		dataToVic : out unsigned(7 downto 0);

		cs_vic: out std_logic;
		cs_sid: out std_logic;
		cs_mmuL: out std_logic;   -- $D500-$D5FF (C128 mode, I/O)
		cs_mmuH: out std_logic;   -- $FF00-$FF04 (C128 mode)
		cs_vdc: out std_logic;    -- $D600-$D6FF
		cs_color : out std_logic;
		cs_cia1: out std_logic;
		cs_cia2: out std_logic;
		cs_ram: out std_logic;
		cs_rom: out std_logic;
		colorA10: out std_logic;

		-- To catridge port
		cs_ioE: out std_logic;
		cs_ioF: out std_logic;
		cs_romL : out std_logic;
		cs_romH : out std_logic;
		cs_UMAXromH : out std_logic;
		cs_ifrom : out std_logic          -- internal function ROM read (offset busAddr(14:0))
	);
end fpga64_buslogic;

-- -----------------------------------------------------------------------

architecture rtl of fpga64_buslogic is
	constant ROM_C64     : unsigned(16 downto 0) := '0' & X"0000";
	constant ROM_KERNAL  : unsigned(16 downto 0) := '0' & X"8000";
	constant ROM_BASIC   : unsigned(16 downto 0) := '0' & X"C000";  -- LO; HI = +$4000
	constant ROM_CHAR    : unsigned(16 downto 0) := '1' & X"4000";

	signal cs_romReg : std_logic;
	signal cs_ramReg : std_logic;
	signal cs_vicReg : std_logic;
	signal cs_sidReg : std_logic;
	signal cs_mmuLReg : std_logic;
	signal cs_mmuHReg : std_logic;
	signal cs_vdcReg : std_logic;
	signal cs_colorReg : std_logic;
	signal cs_cia1Reg : std_logic;
	signal cs_cia2Reg : std_logic;
	signal cs_ioEReg : std_logic;
	signal cs_ioFReg : std_logic;
	signal cs_romLReg : std_logic;
	signal cs_romHReg : std_logic;
	signal cs_UMAXromHReg : std_logic;
	signal cs_ifromReg : std_logic;
	signal ultimax : std_logic;

	signal currentAddr: unsigned(17 downto 0);
	signal romA: unsigned(16 downto 0);
	signal charOfs: unsigned(16 downto 0);

begin
	process(ramData, vicData, sidData, mmuData, vdcData, colorData,
	        cia1Data, cia2Data, busData,
			  cs_romHReg, cs_romLReg, cs_romReg, cs_ifromReg,
			  cs_ramReg, cs_vicReg, cs_sidReg, ext_sid_cs, cs_mmuLReg, cs_mmuHReg, cs_vdcReg, cs_colorReg,
			  cs_cia1Reg, cs_cia2Reg, lastVicData,
			  cs_ioEReg, cs_ioFReg, ioE_rom, ioF_rom)
	begin
		-- If no hardware is addressed the bus is floating.
		-- It will contain the last data read by the VIC. (if a C64 is shielded correctly)
		dataToCpu <= lastVicData;
		if cs_romReg = '1' then
			dataToCpu <= ramData;
		elsif cs_ramReg = '1' then
			dataToCpu <= ramData;
		elsif cs_vicReg = '1' then
			dataToCpu <= vicData;
		elsif cs_sidReg = '1' or ext_sid_cs = '1' then
			dataToCpu <= sidData;
		elsif cs_mmuLReg = '1' or cs_mmuHReg = '1' then
			dataToCpu <= mmuData;
		elsif cs_vdcReg = '1' then
			dataToCpu <= vdcData;
		elsif cs_colorReg = '1' then
			dataToCpu(3 downto 0) <= colorData;
		elsif cs_cia1Reg = '1' then
			dataToCpu <= cia1Data;
		elsif cs_cia2Reg = '1' then
			dataToCpu <= cia2Data;
		elsif cs_romLReg = '1' then
			dataToCpu <= ramData;
		elsif cs_romHReg = '1' or cs_ifromReg = '1' then
			dataToCpu <= ramData;
		elsif cs_ioEReg = '1' and ioE_rom = '1' then
			dataToCpu <= busData;
		elsif cs_ioFReg = '1' and ioF_rom = '1' then
			dataToCpu <= busData;
		end if;
	end process;

	ultimax <= exrom and (not game);
	-- character ROM half: C64 set in C64 mode, C128 set in C128 mode
	charOfs <= ROM_CHAR + X"1000" when c128_n = '0' else ROM_CHAR;

	process(clk)
	begin
		if rising_edge(clk) then
			currentAddr <= (others => '1'); -- Prevent generation of a latch when neither vic or cpu is using the bus.
			romA <= (others => '0');

			systemWe <= '0';
			colorA10 <= '0';
			cs_romReg <= '0';
			cs_ramReg <= '0';
			cs_vicReg <= '0';
			cs_sidReg <= '0';
			cs_mmuLReg <= '0';
			cs_mmuHReg <= '0';
			cs_vdcReg <= '0';
			cs_colorReg <= '0';
			cs_cia1Reg <= '0';
			cs_cia2Reg <= '0';
			cs_ioEReg <= '0';
			cs_ioFReg <= '0';
			cs_romLReg <= '0';
			cs_romHReg <= '0';
			cs_UMAXromHReg <= '0';		-- Ultimax flag for the VIC access - LCA
			cs_ifromReg <= '0';

			if (cpuHasBus = '1') then
				-- The CPU (or REU DMA) has the bus.
				if c128_n = '0' then
					-- ----------------------------------------------------------- C128 mode
					if dma_active = '1' then
						currentAddr <= vicBank & busAddr;
					else
						currentAddr <= cpuBank & tAddr;
					end if;
					colorA10 <= not bankSwitch(0);

					case busAddr(15 downto 12) is
					when X"C" | X"E" | X"F" =>
						if dma_active = '0' and busAddr(15 downto 4) = X"FF0" and busAddr(3 downto 0) < X"5" then
							cs_mmuHReg <= '1';
						elsif busWe = '0' and z80io = '0' then
							case mmu_rombank is
							when "00" =>
								cs_romReg <= '1';
								romA <= ROM_KERNAL + ("000" & busAddr(13 downto 0));
							when "11" =>
								cs_ramReg <= '1';
							when "01" =>
								cs_ifromReg <= ifrom_ok;
							when others =>
								cs_romHReg <= ext_cart;
							end case;
						else
							cs_ramReg <= '1';
						end if;
					when X"D" =>
						if (z80_n = '1' and mmu_iosel = '0') or z80io = '1' then
							case busAddr(11 downto 8) is
							when X"0" | X"1" | X"2" | X"3" =>
								cs_vicReg <= '1';
							when X"4" =>
								cs_sidReg <= '1';
							when X"5" =>
								cs_mmuLReg <= not dma_active;
							when X"6" =>
								cs_vdcReg <= '1';
							when X"8" | X"9" | X"A" | X"B" =>
								cs_colorReg <= '1';
							when X"C" =>
								cs_cia1Reg <= '1';
							when X"D" =>
								cs_cia2Reg <= '1';
							when X"E" =>
								cs_ioEReg <= '1';
							when X"F" =>
								cs_ioFReg <= '1';
							when others =>
								null;
							end case;
						elsif busWe = '0' then
							case mmu_rombank is
							when "00" =>
								if z80_n = '1' then
									cs_romReg <= '1';
									romA <= charOfs + ("00000" & busAddr(11 downto 0));
								else
									cs_ramReg <= '1';   -- the Z80 sees RAM here
								end if;
							when "11" =>
								cs_ramReg <= '1';
							when "01" =>
								cs_ifromReg <= ifrom_ok and z80_n;
							when others =>
								cs_romHReg <= ext_cart and z80_n;
							end case;
						else
							cs_ramReg <= '1';
							-- Z80 memory writes to $D5xx also reach the MMU
							if busAddr(11 downto 8) = X"5" and dma_active = '0' and mmu_iosel = '0' then
								cs_mmuLReg <= '1';
							end if;
						end if;
					when X"4" | X"5" | X"6" | X"7" | X"8" | X"9" | X"A" | X"B" =>
						if busWe = '0' and z80io = '0' then
							case mmu_rombank is
							when "00" =>
								cs_romReg <= '1';
								if busAddr(15) = '1' then
									romA <= ROM_BASIC + X"4000" + ("000" & busAddr(13 downto 0));
								else
									romA <= ROM_BASIC + ("000" & busAddr(13 downto 0));
								end if;
							when "11" =>
								cs_ramReg <= '1';
							when "01" =>
								cs_ifromReg <= ifrom_ok and busAddr(15);
							when others =>
								cs_romLReg <= ext_cart and busAddr(15);
							end case;
						else
							cs_ramReg <= '1';
						end if;
					when X"1" =>
						if busAddr(11 downto 10) = "00" and z80_n = '0' and mmu_iosel = '0' and dma_active = '0' then
							cs_colorReg <= '1';
						else
							cs_ramReg <= '1';
						end if;
					when X"0" =>
						if z80_n = '0' and z80io = '0' and mmu_rombank = "00" and busWe = '0' and dma_active = '0' then
							-- Z80 BIOS: C128 KERNAL $D000-$DFFF
							cs_romReg <= '1';
							romA <= ROM_KERNAL + ("0000" & '1' & busAddr(11 downto 0));
						else
							cs_ramReg <= '1';
						end if;
					when others =>
						cs_ramReg <= '1';
					end case;
				else
					-- ----------------------------------------------------------- C64 mode
					currentAddr <= "00" & busAddr;
					case busAddr(15 downto 12) is
					when X"E" | X"F" =>
						if ultimax = '1' and busWe = '0' then
							-- ULTIMAX MODE - drop out the kernal - LCA
							cs_romHReg <= '1';
						elsif busWe = '0' and bankSwitch(1) = '1' then
							-- Read kernal
							cs_romReg <= '1';
							romA <= ROM_C64 + ("0001" & busAddr(12 downto 0));
						else
							-- 64Kbyte RAM layout
							cs_ramReg <= '1';
						end if;
					when X"D" =>
						if (ultimax = '0' or max_ram = '1') and bankSwitch(1) = '0' and bankSwitch(0) = '0' then
							-- 64Kbyte RAM layout
							cs_ramReg <= '1';
						elsif ultimax = '1' or bankSwitch(2) = '1' then
							case busAddr(11 downto 8) is
								when X"0" | X"1" | X"2" | X"3" =>
									cs_vicReg <= '1';
								when X"4" =>
									cs_sidReg <= '1';
								when X"6" =>
									cs_vdcReg <= '1';   -- the VDC stays visible in C64 mode
								when X"8" | X"9" | X"A" | X"B" =>
									cs_colorReg <= '1';
								when X"C" =>
									cs_cia1Reg <= '1';
								when X"D" =>
									cs_cia2Reg <= '1';
								when X"E" =>
									cs_ioEReg <= '1';
								when X"F" =>
									cs_ioFReg <= '1';
								when others =>
									null;           -- $D5xx/$D7xx: nothing (no SID mirror on a C128)
							end case;
						else
							-- I/O space turned off. Read from charrom or write to RAM.
							if busWe = '0' then
								cs_romReg <= '1';
								romA <= charOfs + ("00000" & busAddr(11 downto 0));
							else
								cs_ramReg <= '1';
							end if;
						end if;
					when X"A" | X"B" =>
						if exrom = '0' and game = '0' and busWe = '0' and bankSwitch(1) = '1' then
							-- Access cartridge with romH
							cs_romHReg <= '1';
						elsif ultimax = '0' and busWe = '0' and bankSwitch(1) = '1' and bankSwitch(0) = '1' then
							-- Access basic rom
							cs_romReg <= '1';
							romA <= ROM_C64 + ("0000" & busAddr(12 downto 0));
						elsif ultimax = '0' or max_ram = '1' then
							-- If not in Ultimax mode access ram
							cs_ramReg <= '1';
						end if;
					when X"8" | X"9" =>
						if ultimax = '1' then
							-- Ultimax access with romL
							cs_romLReg <= '1';
						elsif exrom = '0' and bankSwitch(1) = '1' and bankSwitch(0) = '1' then
							-- Access cartridge with romL
							cs_romLReg <= '1';
						else
							cs_ramReg <= '1';
						end if;
					when X"0" =>
						cs_ramReg <= '1';
					when others =>
						-- If not in Ultimax mode access ram
						if ultimax = '0' or max_ram = '1' then
							cs_ramReg <= '1';
						end if;
					end case;
				end if;

				systemWe <= busWe;
			else
				-- The VIC-II has the bus, but only when aec is not asserted
				if aec = '0' then
					if c128_n = '0' then
						currentAddr <= vicBank & vicAddr;
					else
						currentAddr <= "00" & vicAddr;
					end if;
				else
					currentAddr <= "00" & busAddr;
				end if;
				if c128_n = '0' then
					colorA10 <= not bankSwitch(1);
				end if;

				if ultimax = '0' and vicAddr(13 downto 12) = "01" and
				   ((c128_n = '0' and bankSwitch(2) = '0') or (c128_n = '1' and vicAddr(14) = '0')) then
					cs_romReg <= '1';
					romA <= charOfs + ("00000" & vicAddr(11 downto 0));
				elsif ultimax = '1' and vicAddr(13 downto 12)="11" then
					-- ultimax mode changes vic addressing - LCA
					cs_UMAXromHReg <= '1';
				else
					cs_ramReg <= '1';
				end if;
			end if;
		end if;
	end process;

	cs_ram <= cs_ramReg or cs_romLReg or cs_romHReg or cs_UMAXromHReg or cs_ifromReg or  -- need to keep ram active for cartridges LCA
	          ((cs_ioEReg or cs_ioFReg) and io_sdram);
	cs_rom <= cs_romReg;
	cs_vic <= cs_vicReg;
	cs_sid <= cs_sidReg;
	cs_mmuL <= cs_mmuLReg;
	cs_mmuH <= cs_mmuHReg;
	cs_vdc <= cs_vdcReg;
	cs_color <= cs_colorReg;
	cs_cia1 <= cs_cia1Reg;
	cs_cia2 <= cs_cia2Reg;
	cs_ioE <= cs_ioEReg;
	cs_ioF <= cs_ioFReg;
	cs_romL <= cs_romLReg;
	cs_romH <= cs_romHReg;
	cs_UMAXromH <= cs_UMAXromHReg;
	cs_ifrom <= cs_ifromReg;

	-- ROMs (character ROM too) come from SDRAM like RAM
	dataToVic  <= ramData;
	systemAddr <= currentAddr;
	romAddr    <= romA;
end architecture;
