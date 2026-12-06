-- PLL locked to the C64's dot clock from the cartridge port (PAL 7.881984 MHz).
-- c0 = x8 (63.06 MHz, SDRAM_CLK), c1 = x4 (31.53 MHz, clk_c64), c2 = x8 (clk_ram).
-- Replaces pll_c64: the C64 core then runs in lockstep with the real C64.
library ieee;
use ieee.std_logic_1164.all;
library altera_mf;
use altera_mf.all;

entity dotpll is
port (
	inclk0 : in std_logic;
	c0 : out std_logic;
	c1 : out std_logic;
	c2 : out std_logic;
	locked : out std_logic
);
end entity;

architecture syn of dotpll is
	signal sub_wire0 : std_logic_vector(4 downto 0);
	signal sub_wire_in : std_logic_vector(1 downto 0);

	component altpll
	generic (
		bandwidth_type : string;
		clk0_divide_by : natural;
		clk0_duty_cycle : natural;
		clk0_multiply_by : natural;
		clk0_phase_shift : string;
		clk1_divide_by : natural;
		clk1_duty_cycle : natural;
		clk1_multiply_by : natural;
		clk1_phase_shift : string;
		clk2_divide_by : natural;
		clk2_duty_cycle : natural;
		clk2_multiply_by : natural;
		clk2_phase_shift : string;
		compensate_clock : string;
		inclk0_input_frequency : natural;
		intended_device_family : string;
		lpm_hint : string;
		lpm_type : string;
		operation_mode : string;
		pll_type : string;
		port_activeclock : string;
		port_areset : string;
		port_clkbad0 : string;
		port_clkbad1 : string;
		port_clkloss : string;
		port_clkswitch : string;
		port_configupdate : string;
		port_fbin : string;
		port_inclk0 : string;
		port_inclk1 : string;
		port_locked : string;
		port_pfdena : string;
		port_phasecounterselect : string;
		port_phasedone : string;
		port_phasestep : string;
		port_phaseupdown : string;
		port_pllena : string;
		port_scanaclr : string;
		port_scanclk : string;
		port_scanclkena : string;
		port_scandata : string;
		port_scandataout : string;
		port_scandone : string;
		port_scanread : string;
		port_scanwrite : string;
		port_clk0 : string;
		port_clk1 : string;
		port_clk2 : string;
		port_clk3 : string;
		port_clk4 : string;
		port_clk5 : string;
		port_clkena0 : string;
		port_clkena1 : string;
		port_clkena2 : string;
		port_clkena3 : string;
		port_clkena4 : string;
		port_clkena5 : string;
		port_extclk0 : string;
		port_extclk1 : string;
		port_extclk2 : string;
		port_extclk3 : string;
		width_clock : natural
	);
	port (
		inclk : in std_logic_vector(1 downto 0);
		clk : out std_logic_vector(4 downto 0);
		locked : out std_logic
	);
	end component;
begin
	sub_wire_in <= '0' & inclk0;
	c0 <= sub_wire0(0);
	c1 <= sub_wire0(1);
	c2 <= sub_wire0(2);

	altpll_component : altpll
	generic map (
		bandwidth_type => "AUTO",
		clk0_divide_by => 1,
		clk0_duty_cycle => 50,
		clk0_multiply_by => 8,
		clk0_phase_shift => "0",
		clk1_divide_by => 1,
		clk1_duty_cycle => 50,
		clk1_multiply_by => 4,
		clk1_phase_shift => "0",
		clk2_divide_by => 1,
		clk2_duty_cycle => 50,
		clk2_multiply_by => 8,
		clk2_phase_shift => "0",
		compensate_clock => "CLK0",
		inclk0_input_frequency => 126872,
		intended_device_family => "Cyclone III",
		lpm_hint => "CBX_MODULE_PREFIX=dotpll",
		lpm_type => "altpll",
		operation_mode => "NORMAL",
		pll_type => "AUTO",
		port_activeclock => "PORT_UNUSED",
		port_areset => "PORT_UNUSED",
		port_clkbad0 => "PORT_UNUSED",
		port_clkbad1 => "PORT_UNUSED",
		port_clkloss => "PORT_UNUSED",
		port_clkswitch => "PORT_UNUSED",
		port_configupdate => "PORT_UNUSED",
		port_fbin => "PORT_UNUSED",
		port_inclk0 => "PORT_USED",
		port_inclk1 => "PORT_UNUSED",
		port_locked => "PORT_USED",
		port_pfdena => "PORT_UNUSED",
		port_phasecounterselect => "PORT_UNUSED",
		port_phasedone => "PORT_UNUSED",
		port_phasestep => "PORT_UNUSED",
		port_phaseupdown => "PORT_UNUSED",
		port_pllena => "PORT_UNUSED",
		port_scanaclr => "PORT_UNUSED",
		port_scanclk => "PORT_UNUSED",
		port_scanclkena => "PORT_UNUSED",
		port_scandata => "PORT_UNUSED",
		port_scandataout => "PORT_UNUSED",
		port_scandone => "PORT_UNUSED",
		port_scanread => "PORT_UNUSED",
		port_scanwrite => "PORT_UNUSED",
		port_clk0 => "PORT_USED",
		port_clk1 => "PORT_USED",
		port_clk2 => "PORT_USED",
		port_clk3 => "PORT_UNUSED",
		port_clk4 => "PORT_UNUSED",
		port_clk5 => "PORT_UNUSED",
		port_clkena0 => "PORT_UNUSED",
		port_clkena1 => "PORT_UNUSED",
		port_clkena2 => "PORT_UNUSED",
		port_clkena3 => "PORT_UNUSED",
		port_clkena4 => "PORT_UNUSED",
		port_clkena5 => "PORT_UNUSED",
		port_extclk0 => "PORT_UNUSED",
		port_extclk1 => "PORT_UNUSED",
		port_extclk2 => "PORT_UNUSED",
		port_extclk3 => "PORT_UNUSED",
		width_clock => 5
	)
	port map (
		inclk => sub_wire_in,
		clk => sub_wire0,
		locked => locked
	);
end architecture;
