# FES port

This fork builds SVI328 for the FES DE25 against the FES MiSTer shell
(fes-system/fes ADR 0011). Upstream:
https://github.com/MiSTer-devel/SVI328_MiSTer. The `main` branch mirrors
upstream; port work is on `fes`. Port files live under `fes/`; every edit to
an upstream file is marked `FES:` with its reason.

The core needs the user's own SVI-328 BASIC ROM (32 KiB). FES ships none.

## Changes from upstream

- `Svi328.sv` is `SVI328.sv`, the name of its Quartus project: FES finds the
  core's top by it.
- Video: FES scales and places the picture itself, so the core gives the shell
  its native picture, registered on its pixel enable, and its aspect ratio,
  with no `video_mixer` or `video_freak`. The menu loses the options that only
  drove those: scale, scandoubler effects and the ARC aspect ratios.
- No tape input through the ADC, which the DE25 does not have. Tapes are files.
- SDRAM (`rtl/sdram.sv`, which holds the tape and large cartridges):
  - `SDRAM_CLK` goes through upstream's usual `altddio_out`, the cell the shell
    times the pins against.
  - A word is taken on the falling edge 2.5 clocks after READ. At 43 MHz and
    CAS 2 it leaves the pins half a clock before the edge upstream uses.
    `ready` comes with the registered word, a clock later than upstream.
  - A refresh every 330 clocks. Upstream's 780 is for 100 MHz: at 43 MHz a row
    waited 149 ms, over the chip's 64 ms.
  - `SDRAM_DQ` is driven from a registered word and enable.
  - The controller starts after the PLL's lock, through a two-register
    synchroniser. `fes/port.sdc` cuts the path into its first register.
- Block RAM (`rtl/bram.vhd`): Agilex 5's single port has no new-data mode, so a
  read in a write's own clock sees the old word. The unused dual-port
  entities are gone.
- The SV-801's sector buffers (`rtl/sv801/wd1793.sv`) have one write port. With
  two, each drive's 2 KB became registers and the core did not fit.
- One clock: the CPU's M1 wait (upstream's `74ls74.vhd`) and the VDP's line
  counter are clocked by `clk_sys`. Upstream clocks the first with a clock
  enable, and resets the second asynchronously to a run-time value.
- The AY-3-8910 gets its real 1.79 MHz clock. Upstream halves it again (`sel`),
  which plays every note an octave low.
- A frame of the VDP has all its lines, 313 in PAL and 262 in NTSC (50.16 and
  59.92 frames a second). Upstream leaves the last line after one pixel, so the
  picture and the VDP's interrupt come 0.3 and 0.4 % too fast. The vertical
  sync is the last three lines, as on the chip, and lasts until the line counter
  wraps: it also holds the pattern counter at 0.
- The tape bar shows its speed as "X4": its font has no lower-case letters.
- Quartus Pro is stricter than Quartus Standard: a net or variable is declared
  before its first use, an initial value is kept only on a register declared
  outside an `always` block, a direct instantiation in VHDL names `entity`, and
  a VHDL package or entity is analysed before the files that use it
  (`files.qip`).

## Test disk

`fes/disktest/mkdisk.py OUT.dsk` (needs `pasmo`) builds a disk that boots
through the BASIC ROM and tests the drive by itself: it reads every MFM sector
against a known pattern, checks track 39 as the last run left it, writes that
track again with the next run number and reads it back. The screen goes green or
red, then shows the keyboard matrix live. A run number that goes up from one
launch to the next shows that the writes were kept.
