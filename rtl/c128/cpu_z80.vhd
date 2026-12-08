---------------------------------------------------------------------------------
-- Commodore 128 Z80 glue logic
--
-- after the C128 MiSTer core's cpu_z80.vhd (Erik Scheffers), changed for the
-- Chameleon cartridge core:
--  - the bus outputs pass straight through during the latch tick, so the new
--    access is visible on the tick it is latched (the real-bus I/O reservation
--    is taken on that tick)
--  - ionew flags the first window of an I/O cycle (I/O side effects happen once)
--  - iord is the live "I/O read in progress" for the WAIT logic outside
---------------------------------------------------------------------------------

library IEEE;
use ieee.std_logic_1164.ALL;
use ieee.numeric_std.ALL;

entity cpu_z80 is
	port (
		clk     : in  std_logic;
		enable  : in  std_logic;
		latch   : in  std_logic;
		reset   : in  std_logic;
		irq_n   : in  std_logic;
		wait_n  : in  std_logic;
		busrq_n : in  std_logic;
		busak_n : out std_logic;
		io      : out std_logic;
		ionew   : out std_logic;
		m1      : out std_logic;
		iord    : out std_logic;   -- live: IORQ + RD, not an interrupt acknowledge
		iorq    : out std_logic;   -- live IORQ

		di      : in  unsigned(7 downto 0);
		do      : out unsigned(7 downto 0);
		addr    : out unsigned(15 downto 0);
		we      : out std_logic
	);
end cpu_z80;

architecture rtl of cpu_z80 is

signal localA : std_logic_vector(15 downto 0);
signal localDo : std_logic_vector(7 downto 0);
signal localBusAk_n : std_logic;

signal IORQ_n : std_logic;
signal RD_n : std_logic;
signal WR_n : std_logic;
signal M1_n : std_logic;

signal WR_n_l : std_logic := '1';
signal WR_f : std_logic := '0';

signal live_we : std_logic;
signal live_io : std_logic;
signal live_ionew : std_logic;

signal r_we : std_logic := '0';
signal r_io : std_logic := '0';
signal r_ionew : std_logic := '0';
signal r_m1 : std_logic := '0';
signal r_busak_n : std_logic := '1';
signal r_addr : unsigned(15 downto 0) := (others => '0');
signal r_do : unsigned(7 downto 0) := (others => '0');

begin

cpu: entity work.T80pa
port map (
	RESET_n => not reset,
	CLK => clk,
	CEN_p => enable,
	CEN_n => '1',
	INT_n => irq_n,
	NMI_n => '1',
	WAIT_n => wait_n,
	BUSRQ_n => busrq_n,
	M1_n => M1_n,
	IORQ_n => IORQ_n,
	RD_n => RD_n,
	WR_n => WR_n,
	BUSAK_n => localBusAk_n,
	A => localA,
	DI => std_logic_vector(di),
	DO => localDo
);

live_we <= WR_f or (WR_n_l and not WR_n);
live_io <= not IORQ_n;
live_ionew <= live_io and not r_io;

process(clk) begin
	if rising_edge(clk) then
		WR_n_l <= WR_n;
		WR_f <= WR_f or (WR_n_l and not WR_n);
		if latch = '1' then
			WR_f <= '0';
			r_we <= live_we;
			r_io <= live_io;
			r_ionew <= live_ionew;
			r_m1 <= not M1_n;
			r_busak_n <= localBusAk_n;
			r_addr <= unsigned(localA);
			r_do <= unsigned(localDo);
		end if;
		if reset = '1' then
			WR_f <= '0';
			r_we <= '0';
			r_io <= '0';
			r_ionew <= '0';
			r_busak_n <= '1';
		end if;
	end if;
end process;

we      <= live_we             when latch = '1' else r_we;
io      <= live_io             when latch = '1' else r_io;
ionew   <= live_ionew          when latch = '1' else r_ionew;
m1      <= not M1_n            when latch = '1' else r_m1;
busak_n <= localBusAk_n        when latch = '1' else r_busak_n;
addr    <= unsigned(localA)    when latch = '1' else r_addr;
do      <= unsigned(localDo)   when latch = '1' else r_do;

iord <= not IORQ_n and not RD_n and M1_n;
iorq <= not IORQ_n;

end architecture;
