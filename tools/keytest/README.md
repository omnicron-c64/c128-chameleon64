# KEYTEST: C128 keyboard test

`KEYTEST.PRG` is a small BASIC 7.0 program that shows what the C128 sees from the keyboard. Use it to check
the C128 extra keys (ESC, TAB, HELP, ALT, LINE FEED, NO SCROLL, the numeric keypad and the separate
cursor keys), which come from a PS/2 keyboard or from CTRL + C= combinations on the C64 keyboard.

It runs on the Chameleon C128 core and on a real C128 (where the keypad lock simply reads "off").

## Loading

- From the OSD: **F2**, pick `KEYTEST.PRG`, then type `RUN`.
- From a disk: `DLOAD"KEYTEST"` then `RUN`.

Start it in **C128 mode** (40 or 80 columns). Press **RUN/STOP** to exit.

## The screen

| Line | Shows |
|---|---|
| KEY | The key the KERNAL sees, with where it is: `1 (top row)` or `1 (keypad)`, `crsr down/up (c64)` (the C64 cursor key) or `cursor down (c128)` (the C128's separate cursor key). `(none)` when no key is held. |
| FROM | `c64 keyboard` (one of the 64 keys a C64 has) or `c128 extra key` (one of the 24 keys only a C128 has, on the extra keyboard lines K0-K2). |
| CODE | The KERNAL key code (location 212). 88 means no key. |
| MODIFIERS | SHIFT, C=, CTRL and ALT as they are held (location 211). |
| CAPS LOCK | on/off. Toggle: CTRL + C= + C, or Caps Lock on a PS/2 keyboard. |
| 40/80 KEY | 40 or 80: the 40/80 DISPLAY key. Toggle: CTRL + C= + 8 or the OSD option. The C128 reads it at reset, so the new mode is used after the next reset. |
| KEYPAD LOCK | on/off. Toggle: CTRL + C= + K (C128 mode only; a reset turns it off). |

## What to try

**C64 keyboard** (hold CTRL and C=, then press the key):

| Press | KEY shows |
|---|---|
| CTRL + C= + E | `esc` |
| CTRL + C= + T | `tab` |
| CTRL + C= + H | `help` |
| CTRL + C= + A | ALT under MODIFIERS (ALT is a modifier, like SHIFT) |
| CTRL + C= + L | `line feed` |
| CTRL + C= + N | `no scroll` (output pauses; press it again to continue) |
| CTRL + C= + K, then `1` | KEYPAD LOCK on, then `1 (keypad)` |
| (keypad lock on) cursor keys, SHIFT + cursor keys | `cursor down/right (c128)`, `cursor up/left (c128)` |
| CTRL + C= + K again, then `1` | KEYPAD LOCK off, then `1 (top row)` |

**PS/2 keyboard** (C128 mode): the keypad gives `0 (keypad)` ... `enter (keypad)`, the arrow keys give
`cursor up (c128)` and so on, and Tab, the key left of 1 (ESC), F12 (HELP), Insert (ALT), End (LINE FEED)
and Scroll Lock (NO SCROLL) give the C128 keys.

## How it works

The program reads the KERNAL's current key (212) and modifier flags (211), the MMU's 40/80 key sense
(`$D505` bit 7) and the core's keypad-lock flag (`$D02F` bit 7, which reads 0 while the lock is on; on a
real VIC-IIe it always reads 1), and redraws only when one of them changes. The source is `keytest.bas`
(convert with VICE: `petcat -w70 -l 1c01 -o KEYTEST.PRG -- keytest.bas`).
