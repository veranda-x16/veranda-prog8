; vktape: the playing display for audio files, in Veranda's own screen.
;
; While VIDKIT streams audio Veranda is parked (vkx.p8): nothing may call
; the kernel. VIDKIT calls its frame driver every audio frame; vktape.driver
; writes straight into VRAM instead. Two looks:
;   - the disc (disc_on): an audio CD, a 64 x 64 16-colour sprite (VERA
;     sprite DISC_SPR, its picture in Veranda's sprite slot DISC_SLOT, its
;     colours palette entries 32-47), whose rainbow sheen turns by rotating
;     palette entries: a few writes a step, so it turns at any sample rate.
;     tools/mkdisc.py makes it (disc.rec, an overlay record; discpal.p8).
;     disc_load(bank) once (the picture into VRAM), disc_idle() draws its
;     1 bpp picture into the bitmap for while nothing plays; the sprite
;     shows over it from the driver's first call (vkx puts the sprites'
;     attributes back after the play, which hides it again); disc_restore()
;     after the play puts palette entries 32-47 back as they were.
;   - two tape reels (32 x 32, 1 bpp, reels.p8) turning in the front
;     screen's bitmap - only below vktape.threshold bytes a second: at higher
;     rates the reels stand still, so the stream keeps the CPU (as the X16
;     VIDKIT players show a simpler screen for high sample rates)
; and either way a progress bar from vkx.elapsed_jiffies() of
; vkx.audio_jiffies: filled cards of the bitmap (BAR_BITMAP), or cards of
; the colour map (BAR_MAP: VRAM $1AC00 + row * 256 + column * 2 + 1, the
; colour in the attribute's high nibble, as the kernel's ColorRect writes it)
;
; Either place things yourself (reel_x1, reel_x2, reel_y; bar_*) and draw
; their frames with Veranda's calls, or vktape.draw(x, y, label) draws a
; whole cassette and sets them. Then vkx.frame_driver = &vktape.driver.

%import vr
%import vkx
%import reels
%import discpal

vktape {
    %option ignore_unused

    long  threshold = 120000           ; bytes a second: below it the reels turn
    ubyte frames_a_step = 3            ; driver calls between reel steps
    bool  reels_on = true              ; any reels at all

    const ubyte BAR_NONE   = 0
    const ubyte BAR_BITMAP = 1
    const ubyte BAR_MAP    = 2

    ; where things are (cards across, lines down)
    ubyte reel_x1
    ubyte reel_x2
    uword reel_y
    ubyte bar_style = BAR_BITMAP
    ubyte bar_x                        ; first card
    ubyte bar_w                        ; cards
    uword bar_y                        ; BAR_BITMAP: its top line (8 lines high)
    ubyte bar_row                      ; BAR_MAP: its card row
    ubyte bar_colour = 4               ; BAR_MAP: the palette entry (Look 2's SELECT)

    const ubyte W_CARDS = 30           ; draw()'s cassette: 240 x 144 pixels
    const uword H_LINES = 144
    const long  SCREEN_BG = $9600      ; Veranda's back screen in VRAM (VRAM_BG)

    ; the disc
    bool  disc_on                      ; the disc instead of the reels
    uword disc_x                       ; its top left, in pixels (disc_idle: x a multiple of 8)
    uword disc_y
    ubyte disc_bank                    ; disc.rec's RAM bank (disc_load)
    ubyte disc_step_j = 3              ; jiffies between sheen steps
    const ubyte DISC_SPR = 3           ; VERA sprite (vkx's pointer stand-in, sprite 2, stays in front)
    const long  DISC_SLOT = $16C00 + 3 * 2048   ; Veranda's sprite slot 3 (slots 2-7 are a program's)
    const ubyte DISC_PAL = 2           ; palette offset: entries 32-47 (free in Veranda's normal screen)
    bool  disc_shown
    ubyte disc_phase
    ubyte disc_last_j

    ubyte filled                       ; cards of the bar filled
    ubyte reel_step
    ubyte calls

    sub reset() {
        ; before a play: the bar empty, the reels from the start
        filled = 0
        reel_step = 0
        calls = 0
        disc_shown = false
        disc_phase = 0
    }

    ; ---------------------------------------------------------------- the disc

    sub disc_load(ubyte bank) {
        ; outside a play: the disc's picture (disc.rec's first 2 KB) into its sprite slot
        disc_bank = bank
        disc_on = true
        ubyte old = cx16.ram_bank
        cx16.ram_bank = bank
        vkx.vram_at(DISC_SLOT)
        vkx.bank_to_vram($A000, 8)
        cx16.ram_bank = old
    }

    sub disc_idle() {
        ; outside a play: the disc in 1 bpp at disc_x, disc_y on both screens
        ubyte old = cx16.ram_bank
        cx16.ram_bank = disc_bank
        blit_n(lsb(disc_x / 8), disc_y, $A800, 0, 8, 64)
        blit_n(lsb(disc_x / 8), disc_y, $A800, SCREEN_BG, 8, 64)
        cx16.ram_bank = old
    }

    ubyte[32] pal_saved                ; palette entries 32-47 as they were before disc_show
    bool  pal_changed

    sub disc_show() {
        ; in a play (the driver's first call): its colours (the entries there
        ; before kept for disc_restore), then the sprite on
        ubyte i
        cx16.VERA_CTRL = 0
        cx16.VERA_ADDR_L = lsb((DISC_PAL as uword) * 32)
        cx16.VERA_ADDR_M = $FA
        cx16.VERA_ADDR_H = $11
        if not pal_changed {
            for i in 0 to 31
                pal_saved[i] = cx16.VERA_DATA0
            cx16.VERA_ADDR_L = lsb((DISC_PAL as uword) * 32)
            cx16.VERA_ADDR_M = $FA
            cx16.VERA_ADDR_H = $11
            pal_changed = true
        }
        for i in 0 to 31
            cx16.VERA_DATA0 = discpal.colours[i]
        vkx.vram_at($1FC00 + (DISC_SPR as long) * 8)
        cx16.VERA_DATA0 = lsb(lsw(DISC_SLOT >> 5))
        cx16.VERA_DATA0 = msb(lsw(DISC_SLOT >> 5))          ; 4 bpp
        cx16.VERA_DATA0 = lsb(disc_x)
        cx16.VERA_DATA0 = msb(disc_x)
        cx16.VERA_DATA0 = lsb(disc_y)
        cx16.VERA_DATA0 = msb(disc_y)
        cx16.VERA_DATA0 = 3 << 2                            ; in front of the layers
        cx16.VERA_DATA0 = $F0 | DISC_PAL                    ; 64 x 64
        disc_shown = true
    }

    sub disc_restore() {
        ; after a play (vkx.play has returned): palette entries 32-47 as they
        ; were before disc_show; nothing when it did not run
        if not pal_changed
            return
        ubyte i
        cx16.VERA_CTRL = 0
        cx16.VERA_ADDR_L = lsb((DISC_PAL as uword) * 32)
        cx16.VERA_ADDR_M = $FA
        cx16.VERA_ADDR_H = $11
        for i in 0 to 31
            cx16.VERA_DATA0 = pal_saved[i]
        pal_changed = false
    }

    sub disc_turn() {
        ; the sheen one step on: the cycle's colours, rotated by disc_phase
        disc_phase++
        if disc_phase == discpal.CYCN
            disc_phase = 0
        cx16.VERA_CTRL = 0
        cx16.VERA_ADDR_L = lsb((DISC_PAL as uword) * 32 + discpal.CYC0 * 2)
        cx16.VERA_ADDR_M = $FA
        cx16.VERA_ADDR_H = $11
        ubyte k = disc_phase
        repeat discpal.CYCN {
            ubyte c = (discpal.CYC0 + k) * 2
            cx16.VERA_DATA0 = discpal.colours[c]
            cx16.VERA_DATA0 = discpal.colours[c + 1]
            k++
            if k == discpal.CYCN
                k = 0
        }
    }

    sub draw(ubyte xc, uword y0, str label) {
        ; a whole cassette at card xc (8-pixel columns), line y0, on both screens
        uword px = (xc as uword) * 8
        uword right = px + W_CARDS * 8 - 1
        vr.SetPattern(0)
        vr.WRectangle(px, y0, right, y0 + H_LINES - 1)
        vr.WFrameRectangle($ff, px, y0, right, y0 + H_LINES - 1)
        vr.WFrameRectangle($ff, px + 4, y0 + 4, right - 4, y0 + H_LINES - 5)
        vr.WPutString(label, px + 16, y0 + 20)
        vr.WFrameRectangle($ff, px + 40, y0 + 34, right - 40, y0 + 82)
        vr.WHorizontalLine($ff, px + 72, right - 72, y0 + 74)
        vr.WFrameRectangle($ff, px + 72, y0 + H_LINES - 30, right - 72, y0 + H_LINES - 5)
        reel_x1 = xc + 7
        reel_x2 = xc + 19
        reel_y = y0 + 42
        bar_style = BAR_BITMAP
        bar_x = xc + 5
        bar_w = W_CARDS - 10
        bar_y = y0 + 96
        vr.WFrameRectangle($ff, (bar_x as uword) * 8 - 2, bar_y - 2, ((bar_x + bar_w) as uword) * 8 + 1, bar_y + 9)
        reset()
        reels_at(0, true)
    }

    sub reels_at(ubyte f, bool both) {
        ; both reels at frame f; both: on the back screen too
        if not reels_on
            return
        uword src = reels.frame[f]
        blit(reel_x1, reel_y, src, 0)
        blit(reel_x2, reel_y, src, 0)
        if both {
            blit(reel_x1, reel_y, src, SCREEN_BG)
            blit(reel_x2, reel_y, src, SCREEN_BG)
        }
    }

    sub blit(ubyte x_card, uword y, uword src, long screen) {
        ; 32 x 32, 4 bytes a line, into the bitmap at card x_card, line y
        blit_n(x_card, y, src, screen, 4, 32)
    }

    sub blit_n(ubyte x_card, uword y, uword src, long screen, ubyte w, ubyte h) {
        ; w bytes by h lines into the bitmap at card x_card, line y
        ; (the back screen runs past 64 KB: 17-bit VRAM addresses)
        long a = screen + (y as long) * 80 + x_card
        repeat h {
            cx16.VERA_CTRL = 0
            cx16.VERA_ADDR_L = lsb(a)
            cx16.VERA_ADDR_M = msb(lsw(a))
            cx16.VERA_ADDR_H = $10 | (lsb(msw(a)) & 1)
            repeat w {
                cx16.VERA_DATA0 = @(src)
                src++
            }
            a += 80
        }
    }

    sub driver() {
        ; VIDKIT's frame driver (vkx.frame_driver = &vktape.driver)
        long el = vkx.elapsed_jiffies()
        if el < 0
            el = 0                     ; (PLAY_TO_TIMER restarts the jiffy clock)
        if disc_on {
            if not disc_shown {
                disc_show()
                disc_last_j = lsb(el)
            }
            if lsb(el) - disc_last_j >= disc_step_j {
                disc_last_j = lsb(el)
                disc_turn()
            }
        } else {
            calls++
            if reels_on and vkx.audio_rate < threshold and calls >= frames_a_step {
                calls = 0
                reel_step++
                if reel_step == reels.FRAMES
                    reel_step = 0
                reels_at(reel_step, false)
            }
        }
        if bar_style == BAR_NONE or vkx.audio_jiffies == 0
            return
        ubyte want = bar_w
        if el < vkx.audio_jiffies
            want = lsb(el * bar_w / vkx.audio_jiffies)
        if want > bar_w
            want = bar_w
        while filled < want {
            fill_card(bar_x + filled)
            filled++
        }
    }

    sub fill_card(ubyte x_card) {
        if bar_style == BAR_MAP {
            ; the colour map's attribute byte: the colour in its high nibble
            cx16.VERA_CTRL = 0
            cx16.VERA_ADDR_L = x_card * 2 + 1
            cx16.VERA_ADDR_M = $AC + bar_row
            cx16.VERA_ADDR_H = 1
            cx16.VERA_DATA0 = bar_colour << 4
            return
        }
        uword a = bar_y * 80 + x_card
        repeat 8 {
            cx16.VERA_CTRL = 0
            cx16.VERA_ADDR_L = lsb(a)
            cx16.VERA_ADDR_M = msb(a)
            cx16.VERA_ADDR_H = 0
            cx16.VERA_DATA0 = $ff
            a += 80
        }
    }
}
