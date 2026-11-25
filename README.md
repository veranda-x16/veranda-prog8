# Prog8 for Veranda

Write [Veranda](https://github.com/veranda-x16/veranda) applications (the
Commander X16's GEOS-style desktop) in [Prog8](https://github.com/irmen/prog8)
12.3.5, and play video and audio in them with **VIDKIT**, Anthony W. Henry's
banked-RAM streaming library. This is the source of
[VIDKIT Player](https://github.com/veranda-x16/vidkit-player) and the kit it
was built with: a Prog8 compilation target for Veranda, its API as a Prog8
library, a template and tests.

| Folder | What |
|---|---|
| `target/veranda.properties` | Prog8's compilation target: raw bytes at `$0801`, memtop `$8800`, zero page kept clear of Veranda's kernel and of VIDKIT |
| `lib/syslib.p8` | the target's system library: `cx16.r0-r15`, start-up that hands over to Veranda's main loop, `sys.exit` back to the desktop, `sys.start_flags()` |
| `lib/vr.p8` | Veranda's whole API (calls, system variables, constants, folders), generated: don't edit |
| `lib/vrkit.p8` | helpers: menu tables (`vrkit.menu`, `vrkit.item`), `vrkit.text_width` |
| `lib/vrlook.p8` | Veranda's look: the theme (`theme_load`, `theme_palette`, `theme_menus`), a window's chrome (`win_set`, `win`, `win_title`, `win_status`, `win_hit`), text helpers; ported from the SDK's C |
| `lib/vkx.p8` | VIDKIT on Veranda: `vkx.play("NAME")` parks Veranda, plays an SPV, WAV or ZCM, and brings Veranda back (see below) |
| `lib/vktape.p8` | the audio display while VIDKIT plays: an audio CD sprite whose sheen turns by palette rotation (or tape reels), and a progress bar, straight into VRAM |
| `lib/discpal.p8`, `lib/reels.p8` | the CD's colours and the reels' pictures, generated (`tools/mkdisc.py`, `tools/mkreels.py`) |
| `tools/mkdisc.py` | makes the CD: its sprite and 1 bpp pictures (an overlay record) and `lib/discpal.p8` |
| `tools/vidkit_split.py` | VIDKIT-A000.BIN as three banked overlay records (and `vidkit_layout.p8`) |
| `tools/mkreels.py` | makes `lib/reels.p8` |
| `apps/vidplayer/` | VIDKIT Player: the video and audio player, in the MOD Player's window |
| `tests/vidkit/` | the excursion's test: audio with pause and stop, an SPI video, Veranda back after |
| `tools/mkp8api.py` | makes `lib/vr.p8` from Veranda's `api/veranda.api` |
| `template/` | a starting point: a window, a menu bar, about and quit |
| `tests/callbacks/` | regression test: Veranda calls a Prog8 program back on every path (`appMain`, `keyVector`, a process, a menu routine, `sys.exit`) |

## Building the template

You need `prog8c` 12.3.5, `64tass`, Python 3 and Veranda's SDK, installed
from a Veranda checkout with `tools/mksdk.sh <folder>` (it holds
`tools/vpack.py`, `tools/vrun` and the kernel in `bin/`). `make run` and
`make test` also need the emulator and the R49 ROM.

    cd template
    make VSDK=/path/to/sdk                                  # "Prog8 Template.cvt"
    make VSDK=/path/to/sdk EMU=/path/to/x16emu ROM=/path/to/rom.bin run
    make VSDK=/path/to/sdk EMU=/path/to/x16emu ROM=/path/to/rom.bin test

`make test` runs the program headless as `TEST.PRG` next to the kernel, as
Veranda's own gates do (`vrun` can't start a `.cvt` by itself yet), and
passes when the program logs its line. To run a `.cvt` from an SD card image
instead, put it on the card as `AUTOSTART.cvt` with `VERANDA.SYS` (Veranda's
`tools/vcard.py make` builds the image) and start the emulator with
`-sdcard sd.img -prg VERANDA.PRG -run`.

`PROG8C` names the compiler if it isn't `prog8c` on the PATH, e.g.
`make PROG8C="java -jar /path/to/prog8c-12.3.5-all.jar"`.

Copy the `.cvt` to the SD card (or the emulator's host folder) and open it
from the desktop.

## Building VIDKIT Player

The player also needs VIDKIT itself, `VIDKIT-A000.BIN` (VIDKIT's library
binary, loaded at `$A000`), which is packed into the program as three banked
overlay records:

    cd apps/vidplayer
    make VSDK=/path/to/sdk VIDKIT_BIN=/path/to/VIDKIT-A000.BIN    # "build/VIDKIT Player.cvt"
    make VSDK=... VIDKIT_BIN=... EMU=... ROM=... MEDIA="a.SPV b.WAV" test

`make test` builds a test copy (AUTOTEST), puts it on an SD card image with
the media as `AUTOSTART.cvt` and plays the folder headless: a WAV, two
videos in a row, a stop part way; it checks the bookmarks it leaves.

## How a Veranda program runs

`main.start` sets things up and **returns**: Veranda's main loop then owns
the machine and calls the program back through its menus and vectors
(`vr.appMain` every pass, `vr.keyVector` on a key, `vr.otherPressVec` on a
click ...). Callbacks are plain Prog8 subs without parameters. `sys.exit()`
goes back to the desktop. See Veranda's `sdk/docs/GUIDE.md` and `docs/API.md`.

## Tables: use @nosplit

Prog8 stores `uword` arrays split (all low bytes, then all high bytes)
unless they are declared `@nosplit`. Veranda's tables are GEOS's: words
low byte first, one after the other. Any word array handed to Veranda (a
process table for `vr.InitProcesses`, an icon table, a dialog box) must
be `@nosplit`, e.g. `uword[2] @nosplit procs = [&tick, 10]`. Menus are
easiest through `vrkit.menu` and `vrkit.item`, which write the bytes
themselves.

## Calling the API

Calls whose inputs are all in a, x, y, carry or whole r0-r15 words are
typed `extsub`s: `vr.WPutString("Hello", 100, 200)`. Calls with inputs in a
register's high byte (`r2H` ...) are Prog8 subs that set the registers and
call the raw `vr.k_NAME`. The few calls with inline parameters or the N flag
as an input are raw only: set the registers, then call. Arrays larger than
256 bytes (`vr.dbFileNames`) are address constants.

Regenerate `lib/vr.p8` after a Veranda update:

    python3 -I tools/mkp8api.py /path/to/veranda/api/veranda.api lib/vr.p8

## VIDKIT: vkx.p8

VIDKIT plays in the foreground and uses the memory Veranda lives in (zero
page `$22-$7F`, golden RAM `$0400-$058F`, the interrupt vector), so each
play is an *excursion*:

1. Veranda's zero page (`$22-$7F`, `$A9-$D3`), golden RAM, vectors
   `$0314-$0333`, bank 0's `$BF00` page and VERA's registers are saved in a
   RAM bank; the ROM's interrupt handler and ROM bank 4 (VIDKIT's floats)
   are put in.
2. VIDKIT loads the file. A video: Veranda's screen fades to its paper
   colour, then black; the VRAM Veranda can't redraw (the pointer's sprite
   pictures, the sprite attributes) is saved; the layers are set as the
   KERNAL has them; the KERNAL's mouse is switched off (Veranda leaves it
   on, and with the ROM's interrupt handler in charge it would move sprite
   0 over the video).
3. It plays: `vkx.control` (a sub of yours) runs every frame - the mouse
   (`vkx.mouse_poll`), `vkx.stop_request`, `vkx.pause_request`; for audio
   `vkx.frame_driver` draws (vktape: an audio CD sprite whose sheen turns
   by palette rotation, `vktape.disc_load`/`disc_idle`, or the tape reels). During audio the pointer you see is
   sprite 2, a copy of Veranda's, moved by `mouse_poll` to Veranda's
   coordinates (`vkx.mouse_x`, `mouse_y`); sprite 0, which the KERNAL keeps
   moving, shows a blank 8 x 8 picture.
   Videos in a row: put the names that follow in `vkx.chain` (up to
   `CHAIN_MAX`, `chain_len`; `chain_repeat` plays the same one again).
   Each video fades to black and the next one starts with no return to
   Veranda; the run ends at a name that isn't a video, at Esc, or at an
   SPI video on HostFS. `vkx.chain_played` says how many of the chain played.
   Start points: `vkx.start_frame` (a video), `vkx.start_jiffies` (audio;
   its elapsed time then counts from there), `vkx.chain_start[k]` (each
   chained video); play() clears them all. `vkx.played_jiffies`: how far
   audio got. After a video vkx calls your redraw with the palette black and
   then fades in `vkx.pal_veranda`: set `vrlook.pal_to = vkx.pal_veranda`
   around the redraw so theme_palette writes there, not to the screen.
4. Everything back, the DOS command channel reopened (Veranda keeps it
   open; VIDKIT closes it). A video: `SetVideoMode`, the sprites back,
   `vkx.redraw` (yours) with the palette black, then a fade up.

VIDKIT comes inside the program: `overlays = banked` and `api` 2 or more
in `app.hdr`, and the three records from `tools/vidkit_split.py` after the
program in `vpack.py`'s arguments (see `apps/vidplayer/Makefile`).
`vkx.setup()` once at the start. Play from the main loop (appMain), not
from inside a menu's or an icon's routine, with no file open.

## Testing in the emulator

- Run x16emu with a sound device (`SDL_AUDIODRIVER=dummy` headless), never
  `-sound none`: without one VERA's PCM FIFO never drains and VIDKIT waits.
- SPI (high-bandwidth) videos play from an SD card image only: Veranda's
  `tools/vcard.py make` writes one (files contiguous), run with `-sdcard`.
  HostFS doesn't follow symbolic links: copy the media.
- `apps/vidplayer`: `make test` plays its folder by itself (AUTOTEST).

## Prog8 traps met here

- `uword` arrays are split unless `@nosplit`: every table for Veranda.
- On a `long`, `msb()` is the top byte; the middle one is `msb(lsw(x))`.
- `as` binds looser than comparisons and arithmetic: `(x as word) - 1`.
- `to`, `repeat` are keywords; no `%` on `long`s on the 6502 yet.
- KERNAL `GETIN` inside VIDKIT's loop reads the media file: `CLRCHN` first.

## Memory

| Area | Use |
|---|---|
| `$0801-$87FF` | the program |
| zero page `$78-$7F` | Prog8's scratch bytes |
| zero page `$D4-$FF` | Prog8's variables (`%zeropage` any style) |
| zero page `$22-$4F`, `$0400-$07FF` | Veranda's: never used |
| RAM banks | `vr.BankAlloc(n)`; never pick bank numbers yourself |

Variables live only at `$D4-$FF` in zero page because nothing else touches
that range: Veranda's kernel uses `$22-$4F`, the ROM maths library `$A9-$D3`,
and VIDKIT `$22-$7F` while it plays.

Not available: Prog8's cx16-only libraries (`textio`, `diskio`, `floats`,
`sprites` ...), which assume the X16's text screen and ROM state. The shared
ones (`strings`, `conv`, `math`, `sorting`, `buffers` ...) work. Don't use
`-varsgolden` or `-slabsgolden`: golden RAM is Veranda's.

## Credits

- **Veranda** by Marcin Spoczynski, MIT licence: `lib/vr.p8` is generated
  from its `api/veranda.api`; `lib/vrlook.p8` ports its SDK's `theme.c`,
  `themedraw.c` and `vrwin.c`.
- **Veranda MOD Player** ([veranda-x16/mod-player](https://github.com/veranda-x16/mod-player)),
  MIT licence: VIDKIT Player's window follows its layout, look and pictures.
- **VIDKIT** by Anthony W. Henry, MIT licence: `lib/vkx.p8` follows its API
  and memory map.
- **Prog8** by Irmen de Jong, GPL 3: the compiler; the shared libraries
  (`strings`, `conv` ...) come with it and are not in this repository.

See [NOTICE.md](NOTICE.md).

## Licence

MIT, Copyright (c) 2026 Anthony W. Henry (see [LICENSE](LICENSE)). The
parts ported from Veranda keep their copyright notice: Copyright (c) 2026
Marcin Spoczynski, MIT.
