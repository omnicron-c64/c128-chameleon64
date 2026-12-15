# c128-chameleon64

A **Commodore 128** core for the **Turbo Chameleon 64 V1**, running **plugged into a real C64's cartridge
port**. The FPGA provides the C128 (8502, MMU 8722, VIC-II, VDC 80 columns, Z80, 128 KB RAM, 1571 drive);
the real C64 provides its **SID** and **CIA 1/2**, its keyboard and joysticks. The picture comes from the
Chameleon's VGA output.

Tested on a PAL C64G and an NTSC C64 (board 250407 rev A). **The real C64 is required: there is no
standalone mode.**

## Features

- **C128 mode**: BASIC 7.0 on the VIC-II (40 columns) and the **VDC** (80 columns, 64 KB VRAM in SDRAM),
  2 MHz via `$D030`, MMU 8722 banking, the extra C128 keys including the numeric keypad (PS/2 keyboard, or CTRL+C=
  combinations and a keypad lock on the C64 keyboard).
- **Z80 and CP/M Plus**: the Z80 boots first and hands over to the 8502 as on a real C128; CP/M Plus
  (28 May 87) boots from the internal drive or a real 1571, in 40 or 80 columns.
- **C64 mode** (GO64, C= at reset, or the OSD "Start in" option).
- **Internal 1571/1541** (D64/D71/G64, both sides), at exactly 1.000 MHz, with **burst mode** in C128 mode.
  Changing its ID or type in the OSD takes effect at once. Saving works in C128 and C64 mode, on both sides
  of a D71 (since v0.8; before, every write ended in `25,WRITE ERROR`). Formatting does not work yet.
- **G64 images behave like a real disk** (since v0.8): each track turns at its own length and bit density,
  with the drive's flux-driven read clock and random weak bits in long zero runs. V-MAX protected Defender
  of the Crown loads both sides and runs in C64 mode. G64 images are single-sided.
- **Chameleon IEC socket** for real drives, including **1571 burst** (fast serial over SRQ). The internal
  drive talks to the computer only; real drives on the socket work alongside it.
- **Cartridges** (.CRT): normal 8K/16K/Ultimax, Simons' BASIC, Ocean, Fun Play, Super Games, System 3,
  Dinamic, Magic Desk, EasyFlash, and C128 function ROMs (external .CRT or internal .BIN), including
  **Magic Desk 128** (C128 CRT type 4: up to 64 16K banks, selected at `$DE00`).
- **Freezers** with the Chameleon freeze button: **Action Replay**, **Retro Replay** and
  **Super Snapshot V5** (fastload, freeze/resume, snapshots, copy between drives).
- **REU** up to 16 MB, **Ultimate Command Interface** (DOS target, served from the SD card).
- **PAL/NTSC is detected** from the C64's own clock (drive speed, VIC-II timing, TOD); there is no setting.
- **Settings files**: `C128.CFG` is loaded at boot; Save/Load Settings use `SET1-4.CFG`.
- **USB tools**: with [ChamGUI](https://github.com/omnicron-c64/open-source-chameleon-tools) a PC can
  insert and remove cartridges and function ROMs, run programs (BASIC 7 in C128 mode), and debug the
  8502 with breakpoints, read/write watches and single steps; in C128 mode memory is shown as the MMU
  maps it. It can also mount a **D64, D71 or G64 image in the internal drive over USB** and save the
  changed image back, with no SD card involved (since v0.8).

## Keyboard

The C64 keyboard has none of the C128's extra keys. They come from a **PS/2 keyboard** on the Chameleon,
or, in **C128 mode** (and CP/M), from **CTRL + C= + a third key** on the C64 keyboard: hold CTRL and C=,
then press the key. While the combination is held, CTRL, C= and the third key are hidden from the program.

| C128 key | PS/2 keyboard | C64 keyboard |
|---|---|---|
| ESC | `` ` `` (left of 1) | CTRL + C= + E |
| TAB | Tab | CTRL + C= + T |
| HELP | F12 | CTRL + C= + H |
| ALT | Insert | CTRL + C= + A |
| LINE FEED | End | CTRL + C= + L |
| NO SCROLL | Scroll Lock | CTRL + C= + N |
| CAPS LOCK (toggles) | Caps Lock | CTRL + C= + C |
| 40/80 DISPLAY (toggles) | - (use the OSD "40/80 key" option) | CTRL + C= + 8 |
| Numeric keypad 0-9 + - . ENTER | the keypad (C128 mode) | keypad lock: CTRL + C= + K, then 0-9 + - . RETURN |
| Cursor keys above the keypad | the arrow keys (C128 mode) | keypad lock: CTRL + C= + K, then the cursor keys (SHIFT for up/left) |

- **Keypad lock** (CTRL + C= + K, C128 mode only): while it is on, the top-row 0-9, `+`, `-`, `.` and
  RETURN are the C128 keypad and the C64 cursor keys are the C128's separate cursor keys. Press
  CTRL + C= + K again to turn it off; a reset also turns it off. Programs can read it: `$D02F` bit 7
  reads 0 while the lock is on (1 otherwise, as on a real C128).
- **PS/2 keypad and arrow keys**: in C128 mode they are the C128 keypad and cursor keys; in C64 mode they
  are the joystick emulation and the C64 cursor keys, as before.
- **C64 mode**: the CTRL + C= combinations are off, so the C64 keyboard behaves exactly as on a real C64.
- **40/80**: the C128 reads it at reset, as on the real machine (40 = VIC-II, 80 = VDC); the video output
  follows it at once. The OSD option and CTRL + C= + 8 each flip it.
- **NO SCROLL** pauses screen output (C128 behaviour); press it again to continue.
- The combinations avoid C64 keyboard ghosting: with CTRL and C= held, A and S read the same, so NO SCROLL
  is on N, and the ghost key next to H, A, L and K is hidden too.
- The other PS/2 keys follow the usual MiST/Chameleon C64 mapping.
- **KEYTEST**: `tools/keytest/KEYTEST.PRG` (also attached to each release) shows each key as the C128 sees
  it, whether it came from the top row or the keypad, the modifiers, and the CAPS LOCK, 40/80 and keypad
  lock states. See [tools/keytest](tools/keytest/README.md).

## Real drives on the IEC socket: reset them by hand

The Chameleon's IEC socket has **no RESET line**, so a reset of the core (reset button, OSD reset, or
the C128 switching between modes) does **not** reset a real drive plugged into it. The drive keeps
whatever state the last program left it in. Reset the drive yourself (its reset button, or power it off
and on) in these cases:

- **After booting CP/M** from the internal drive or the real drive, if the real drive then hangs or
  does not answer in CP/M.
- **Going from C64 mode to C128 mode or CP/M**: a 1571 that was used in C64 mode is still in 1541 mode
  (slow serial) and will not use **burst mode** until it is reset. Reset it before booting CP/M or
  loading in C128 mode.
- **After a copy-protected program, a fastloader or a freezer's turbo** (Action Replay, Super Snapshot,
  game loaders): these upload their own code into the drive, which keeps running after the C64 side is
  reset. If the drive misbehaves or the next load hangs, reset the drive.

The internal drive is reset with the core, and when its ID or type is changed in the OSD, so this applies
only to real drives.

## SD card

FAT16 or FAT32 (not exFAT), in the first partition or without a partition table.

| File | |
|---|---|
| `C128.ROM` | **required**, loaded at boot (see below) |
| `C128.CFG`, `SET1.CFG` ... `SET4.CFG` | blank 512-byte files: the core can overwrite files but cannot create them |

**No ROMs are included.** Use the [Chameleon ROM Tool](https://github.com/omnicron-c64/chameleon-romtool) (Windows `.exe`; on Linux `sh build_linux.sh`) to make it:

1. Pick **C128.ROM**, then **Commodore** or **JiffyDOS**.
2. **Download stock ROMs** fetches the Commodore ROMs from zimmers.net. For JiffyDOS, buy the ROM
   images from go4retro (**Buy JiffyDOS...** lists which ones), then **Import ROM files...**.
   Every image is checked against known-good checksums.
3. **Build set...** and save it to the root of the SD card as `C128.ROM`.

You can keep more sets next to it, such as `C128JD.ROM` for JiffyDOS (up to 8 letters,
then `.ROM`). Load one with **F3** ("Load C128 ROM"); the core restarts with it. To keep it, use
**Save Settings** (one page right of the main menu) to `C128.CFG`: the settings file remembers
the ROM set. Or rename the set you want to `C128.ROM`.

`C128.ROM` (122,880 bytes) holds, in this order:

| Offset | Size | Contents |
|---|---|---|
| `$00000` | 8 KB | C64 BASIC |
| `$02000` | 8 KB | C64 KERNAL |
| `$04000` | 16 KB | 1541 DOS ROM |
| `$08000` | 16 KB | C128 KERNAL (`$C000-$FFFF`) |
| `$0C000` | 16 KB | C128 BASIC LO |
| `$10000` | 16 KB | C128 BASIC HI |
| `$14000` | 8 KB | C128 character ROM |
| `$16000` | 32 KB | 1571 DOS ROM |

The first 32 KB is the usual MiST/Chameleon `C64.ROM`. In C128 mode the core uses the C128
KERNAL and BASIC; C64 mode uses the C64 BASIC and KERNAL. The internal drive runs the 1541 DOS in
1541 mode and the 1571 DOS in 1571 mode.

## Flashing

Flash `c128-chameleon64.rbf` to a free slot with `chacocmd --flashrbf <slot> <file>` (the SD card must
be out; start from the menu core). The menu shows the file name up to the first dot, so name the file
without dots in the version (for example `C128 v0-6f9.rbf`).

## OSD

- **Video**: scandoubler effects, VIC-II variant, tape progress, 40/80 key, palette.
- **System**: start in C128/C64 mode, internal drive enable/type/ID, IEC socket (real drives), disk
  write protect, turbo, REU size, Ultimate Command Interface.
- Reset, full reset, reset & detach cartridge; F3 loads a ROM set, F2 PRG/CRT/TAP/REU, F6 an internal
  function ROM.

## Building

Quartus II 13.1 (Cyclone III) and the DeMiSTify toolchain (vbcc / EightThirtyTwo). From a fresh clone,
with DeMiSTify beside this repository (its `site.mk` pointing at Quartus):

```
git clone https://github.com/robinsonb5/DeMiSTify.git ../DeMiSTify
cd ../DeMiSTify && git checkout 4a073448b16446d642b887b9276852259f5efddf && git submodule update --init --recursive
git apply ../c128-chameleon64/patches/demistify-chameleon-c64.patch
git -C Board/chameleon-modules apply ../../../c128-chameleon64/patches/chameleon-modules-reset-out.patch
git -C Board/chameleon-modules apply ../../../c128-chameleon64/patches/chameleon-modules-nodocking.patch
cd ../c128-chameleon64 && ln -s ../DeMiSTify DeMiSTify
git submodule update --init --recursive
git -C rtl/mist/mist-modules apply ../../../patches/mist-modules-uci.patch
make BOARDS=chameleon64 firmware init compile
```

`chameleon64/output_files/c64_chameleon64.rbf` is the result (`chameleon64/build.sh` recompiles it on
the author's build machine). The generic `DEBUG_WINDOW` in
`rtl/mist/c64_mist.vhd` (on by default) exposes a USB debug window at `0x40000000`
(`chacocmd --addr 0x40000000 --len 0x40 --dumpmem`). The USB download port is at `$8A0` and the 8502
monitor at `$880` of that window (also without `DEBUG_WINDOW`; see the ChamGUI README for the
registers); the USB disk registers are at `$8B0-$8BF`, with the image in SDRAM at `0x800000`. The Z80 I/O debug log that used to be at `$80-$FF` is left out to make room.

## Credits

- **C64 core**: the [MiST C64 core](https://github.com/mist-devel/c64) (fpga64 by Peter Wendrich, MiST
  port by Gyorgy Szombathelyi and others), on the Chameleon through
  [DeMiSTify](https://github.com/robinsonb5/DeMiSTify) by Alastair M. Robinson, via
  [c64-chameleon64](https://github.com/omnicron-c64/c64-chameleon64) and
  [kawari-chameleon64](https://github.com/omnicron-c64/kawari-chameleon64).
- **C128 parts**: MMU 8722, VDC, 1571 logic and Z80 integration from
  [C128_MiSTer](https://github.com/eriks5/C128_MiSTer) by Erik Scheffers; T80 by Daniel Wallner and others.
- **VIC-II**: [VIC-II Kawari](https://github.com/randyrossi/vicii-kawari) by Randy Rossi (extensions off).

## Licence

The MiST C64 core and this port are under the GNU GPL v3 (`LICENSE`). The C128_MiSTer sources have no
licence file upstream; their terms are being confirmed with the author. Other parts keep their own
licences as noted in their source files.
