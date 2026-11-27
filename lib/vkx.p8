; vkx: VIDKIT on Veranda - an "excursion" that parks Veranda, plays one
; media file with VIDKIT and brings Veranda back.
;
; Why: VIDKIT and Veranda use the same memory. VIDKIT's zero page is $22-$7F
; (and the ROM maths library's $A9-$D3, which its float code calls), its
; variables are in golden RAM $0400-$058F, and it streams with interrupts on
; through whatever handler $0314 points to. Veranda keeps its kernel's zero
; page at $22-$4F, all its system variables in $0400-$07FF, and its own
; interrupt handler in $0314 - which would write the pointer's state into
; VIDKIT's variables mid-play. So they take turns, as Veranda itself does for
; a desk accessory (its docs/APPFORMAT.md):
;
;   1. save zero page $22-$7F and $A9-$D3, golden RAM $0400-$07FF, the
;      vectors $0314-$0333, bank 0's $BF00 page (VIDKIT's file name) and
;      VERA's display and layer registers into a RAM bank of our own
;   2. the ROM's vectors (RESTOR), ROM bank 4 (VIDKIT's float code), VSYNC
;      the only VERA interrupt
;   3. VIDKIT: INIT, LOAD_MEDIA, PLAY_MEDIA (or PLAY_TO_TIMER), CLOSE_MEDIA
;      - a video: first Veranda's palette faded to its paper colour, then to
;        black, and the VRAM Veranda can't redraw (the pointer's sprite
;        pictures $16C00-$1ABFF, the sprite attributes) saved; afterwards
;        the video faded to black
;   4. everything put back; a video: SetVideoMode, the sprite pictures back,
;      the program's redraw routine (the palette still black), and a fade
;      up to Veranda's palette
;
; The program's own variables are safe throughout: the "veranda" target puts
; Prog8's zero page variables at $D4-$FF, which none of this touches.
;
; VIDKIT itself comes in as three banked overlay records of the program
; (tools/vidkit_split.py; app.hdr: overlays = banked, api = 2): Veranda puts
; them in three consecutive RAM banks when the program starts.
;
; Use:
;     if not vkx.setup() ...                  ; once, in main.start
;     vkx.redraw = &draw_everything           ; after a video
;     ubyte r = vkx.play("INTRO")             ; INTRO.SPV / .WAV / .ZCM in the
;                                             ; current directory
; Call play() from the main loop (appMain, a key, a menu routine after
; vr.GotoFirstMenu / vr.RecoverAllMenus), never from the interrupt, and with
; no file of Veranda's open.

%import vr
%import vidkit_layout

vkx {
    %option ignore_unused

    ; ---------------------------------------------------------------- play()'s results
    const ubyte NOT_FOUND = 0          ; no SPV, WAV or ZCM of that name, or one VIDKIT can't play
    const ubyte FINISHED  = 1          ; played to its end (or for limit_jiffies)
    const ubyte STOPPED   = 2          ; the user pressed ESC
    const ubyte BAD_ROM   = 3          ; VIDKIT needs ROM R48 or later
    const ubyte NEEDS_SD  = 4          ; a high-bandwidth (SPI) video: SD card only, not HostFS
    const ubyte SKIPPED   = 5          ; the user pressed skip_key (VIDKIT's KEY_EXTRA)

    ; ---------------------------------------------------------------- set by the program
    uword redraw                       ; a sub: draw the whole screen again (both screens: the
                                       ; default dispBufferOn) - called after a video, palette black
    uword frame_driver                 ; a sub: audio only, called every audio frame while it plays
                                       ; (VIDKIT's user frame driver: may write VRAM; be quick)
    long  limit_jiffies                ; > 0: play this long at most (VIDKIT's PLAY_TO_TIMER)
    long  start_frame                  ; > 0: a video starts at this frame (SET_START_FRAME)
    long  start_jiffies                ; > 0: audio starts here (SET_STARTTIME_JIFFIES); its
                                       ; elapsed time then counts from here
                                       ; (play() clears both: set them for each play)
    ubyte volume = 10                  ; VIDKIT's PCM volume, 0-15 (kept across plays; 0 is
                                       ; taken as unset, 10, unless keep_volume)
    bool  keep_volume                  ; set: a volume of 0 (muted) is kept for this play - e.g.
                                       ; a list going on by itself; play() clears it
    ubyte fade_steps = 12              ; palette fades: steps, one a jiffy
    uword control                      ; a sub: called every frame while media plays (VIDKIT's
                                       ; KeyController1), audio and video: poll the mouse
                                       ; (vkx.mouse_poll), set stop_request / pause_request
    bool  stop_request                 ; set (by control, or anything) to stop play
    bool  pause_request                ; set to pause, clear to go on (control keeps being called)
    ubyte skip_key                     ; not 0: this key (PETSCII, e.g. 9 Tab) ends a play as SKIPPED,
                                       ; through VIDKIT's KEY_EXTRA (SET_KEYEXTRA); 0: no such key

    ; a run of videos in one excursion (no window between them): after the first
    ; video finishes, the next name of `chain` (chain_len of them, videos only:
    ; the run ends at anything else), or with chain_repeat the same one again,
    ; until one is stopped. Each fades to black before the next. Set before play().
    ; A video ended by skip_key goes on to the next name (never the same one
    ; again); with chain_auto false, only a skip goes on (one that finishes ends it).
    const ubyte CHAIN_MAX = 16
    uword[CHAIN_MAX] chain             ; the names (without extensions), in the program's memory
    long[CHAIN_MAX] chain_start        ; > 0: that video starts at this frame (a bookmark)
    ubyte chain_len
    bool  chain_repeat
    bool  chain_auto = true            ; a video that finishes goes on to the next (false: a skip only)
    ubyte chain_played                 ; how many of chain played after the first (play() sets it)

    ; ---------------------------------------------------------------- what the last play() found
    bool  was_video
    bool  was_audio
    bool  was_spi                      ; a high-bandwidth (SD card only) video
    bool  loop_requested               ; F5 was pressed during play (VIDKIT's LOOP_FLAG) and it was not stopped
    long  frames                       ; a video's frame count
    long  end_frame                    ; a video: the frame it stopped at
    ubyte fps                          ; a video: its frames per second (the header's byte)
    bool  needs_sd                     ; NEEDS_SD: an SPI video found on the emulator's HostFS
    long  audio_rate                   ; audio: bytes a second (0: unknown)
    long  audio_bytes                  ; audio: the PCM data's size
    long  audio_jiffies                ; audio: its length (0: unknown)
    bool  paused                       ; inside a pause

    ; the pointer while media plays (vkx.mouse_poll; Veranda's own when it doesn't)
    uword mouse_x
    uword mouse_y
    ubyte mouse_buttons                ; bit 0 left, 1 right, 2 middle

    ubyte bank_a                       ; VIDKIT's banks: bank_a, +1, +2
    ubyte save_bank                    ; Veranda's state: save_bank (RAM, registers), +1, +2 (VRAM)

    ; ---------------------------------------------------------------- VIDKIT (inside an excursion only)
    ; golden RAM: VIDKIT's while it plays (docs: VIDKIT-API-MEMMAP), Veranda's otherwise
    &ubyte VK_IS_VIDEO      = $0422
    &ubyte VK_IS_SUPPORTED  = $0425
    &ubyte VK_IS_SPI_VIDEO  = $0427
    &ubyte VK_IS_PCM_ONLY   = $042D
    &ubyte VK_DISABLE_RESTORE = $043A
    &ubyte VK_LOOP_FLAG     = $0436
    &ubyte VK_MANEXIT       = $0465
    &ubyte VK_KEEP_OPEN     = $0466
    &ubyte VK_VOLUME        = $0520
    &ubyte VK_FPS           = $0506
    &uword VK_FRAMES_LO     = $050D
    &uword VK_FRAMES_HI     = $050F
    ; FRAME_CURRENT: zero page $34-$36, 24 bits

    ; the banks' jump tables (bank A = bank_a, B = +1, C = +2)
    const uword A_INIT          = $A000
    const uword A_LOAD_MEDIA    = $A006
    const uword A_PLAY_MEDIA    = $A009
    const uword A_SET_START_FRAME = $A00C
    const uword A_CLOSE_MEDIA   = $A01E
    const uword A_PLAY_TO_TIMER = $A033
    const uword A_SET_STARTTIME_JIFFIES = $A036
    const uword A_SET_KEYEXTRA  = $A03F   ; A: the extra exit key (MANEXIT returns it)
    const uword A_CLEAR_KEYEXTRA = $A042
    const uword B_SET_FRAME_DRIVER = $A012
    const uword B_HIDE_SPRITES  = $A024
    const uword B_HOOK_CONTROL1 = $AA1E   ; R7: KeyController1 (standard and SPI engines)
    &ubyte VK_PLAYDONE      = $32
    &ubyte VK_PCM_EOF       = $0491
    &ubyte VK_RATEBYTE      = $55      ; the PCM rate to restart with after a pause (errata: was $22)
    &ubyte VK_PCM_STEREO    = $0430
    &ubyte VK_PCM_16BIT     = $0431
    &ubyte VK_IS_WAV        = $042F

    ; the save bank's layout ($A000-$BFFF of save_bank)
    const uword S_ZP1    = $A000       ; zero page $22-$7F (94 bytes)
    const uword S_ZP2    = $A060       ; zero page $A9-$D3 (43 bytes)
    const uword S_VEC    = $A090       ; $0314-$0333 (32 bytes)
    const uword S_REGS   = $A0B0       ; banks, VERA's registers (below)
    const uword S_GOLDEN = $A200       ; $0400-$07FF
    const uword S_SPRATTR = $A600      ; VRAM $1FC00-$1FFFF (1 KB)
    const uword S_UNDER  = $AA00       ; audio: VRAM $12C00-$12DFF (the stand-in pointer's blank picture)
    const uword S_PALWORK = $AC00      ; pal_work (512 bytes)
    const uword S_PALSTEP = $AE00      ; pal_step (512 bytes)
    ; save_bank+1, +2: VRAM $16C00-$1ABFF (the sprite pictures, 16 KB)

    ubyte[256] bf00_save               ; bank 0's $BF00 page
    ubyte @shared saved_ram            ; the RAM and ROM banks before an excursion
    ubyte @shared saved_rom
    uword pal_veranda                  ; 512 bytes: Veranda's palette before a video
    const uword pal_work = S_PALWORK   ; 512 bytes: a fade's other end   } in the save bank: the
    const uword pal_step = S_PALSTEP   ; 512 bytes: a fade's next step   } palette routines map it in

    ; ================================================================= setup

    sub setup() -> bool {
        ; once, at the program's start: finds VIDKIT's banks (overlay records 1-3),
        ; completes them and takes three banks for the excursions
        void vr.LoadOverlay(1, 0)
        bank_a = cx16.r1L
        if bank_a == 0
            return false
        zero_tail(bank_a,     vidkit_layout.rec1_len, vidkit_layout.bank1_len)
        zero_tail(bank_a + 1, vidkit_layout.rec2_len, vidkit_layout.bank2_len)
        zero_tail(bank_a + 2, vidkit_layout.rec3_len, vidkit_layout.bank3_len)
        save_bank = vr.BankAlloc(3)
        pal_veranda = memory("vkx_pal_veranda", 512, 0)

        return save_bank != 0
    }

    sub zero_tail(ubyte bank, uword from, uword upto) {
        ; the bytes of the file a record left out (its trailing zeros)
        if from >= upto
            return
        ubyte old = cx16.ram_bank
        cx16.ram_bank = bank
        sys.memset($A000 + from, upto - from, 0)
        cx16.ram_bank = old
    }

    ; ================================================================= play

    sub play(str basename) -> ubyte {
        ; basename without its extension: VIDKIT looks for .SPV, .WAV, .ZCM
        ubyte result = NOT_FOUND
        bool keep = keep_volume
        keep_volume = false
        was_video = false
        was_audio = false
        was_spi = false
        loop_requested = false

        stop_request = false
        pause_request = false
        paused = false
        needs_sd = false
        audio_rate = 0
        audio_jiffies = 0
        mouse_x = vr.mouseXPos             ; where Veranda has the pointer
        mouse_y = vr.mouseYPosW
        mouse_x0 = mouse_x
        mouse_y0 = mouse_y
        screen_w = vr.screenWidth          ; (golden RAM is VIDKIT's during play)
        screen_h = vr.screenHeight
        enter()
        mouse_start()
        name_to_bf00(basename)
        if vk(bank_a, A_INIT) {
            leave()
            reopen_cmd()
            return BAD_ROM
        }
        VK_DISABLE_RESTORE = 1         ; Veranda's screen is ours to restore
        VK_KEEP_OPEN = 0
        void vk(bank_a, A_LOAD_MEDIA)
        was_video = VK_IS_VIDEO != 0 and VK_IS_SUPPORTED != 0
        was_audio = VK_IS_PCM_ONLY != 0
        was_spi = was_video and VK_IS_SPI_VIDEO != 0
        if not (was_video or was_audio) {
            void vk(bank_a, A_CLOSE_MEDIA)
            leave()
            reopen_cmd()
            return NOT_FOUND
        }
        if was_spi and is_hostfs() {
            needs_sd = true
            void vk(bank_a, A_CLOSE_MEDIA)
            leave()
            reopen_cmd()
            return NEEDS_SD
        }
        if volume > 15 or (volume == 0 and not keep)
            volume = 10
        VK_VOLUME = volume
        ; every frame: the program's control routine, the stop and pause requests
        ; (and for audio the end of the file, as VIDKIT's own AudioCheck does)
        cx16.r7 = &kc1
        void vk(bank_a + 1, B_HOOK_CONTROL1)
        key_extra()

        if was_video {
            fps = VK_FPS
            frames = mklong2(VK_FRAMES_HI, VK_FRAMES_LO)
            ; Veranda's screen out: to its paper colour, then to black
            pal_read(pal_veranda)
            pal_fill(pal_work, peekw(pal_veranda))
            fade(pal_veranda, pal_work)
            fade(pal_work, 0)
            save_vram()
            mouse_off()
            video_screen()
            if start_frame > 0 {
                cx16.r0 = lsw(start_frame)
                cx16.r1L = lsb(msw(start_frame))
                void vk(bank_a, A_SET_START_FRAME)
            }
        } else {
            pointer_takeover()
            audio_length()
            if frame_driver != 0
                void vk_xy(bank_a + 1, B_SET_FRAME_DRIVER, &driver_tramp)
            if start_jiffies > 0 {
                cx16.r4 = lsw(start_jiffies)
                cx16.r5 = msw(start_jiffies)
                void vk(bank_a, A_SET_STARTTIME_JIFFIES)
            }
        }

        play_now()

        result = ended()
        volume = VK_VOLUME
        chain_played = 0
        if was_video {
            video_out()
            ; a run of videos: the next straight after, Veranda left parked
            ; (a stop - Esc, the Stop button, stop_request - always ends it, F5 or not)
            while result == FINISHED or result == SKIPPED {
                uword next = 0
                bool again = (chain_repeat or loop_requested) and result == FINISHED
                if again
                    next = basename
                else if chain_played < chain_len and (chain_auto or result == SKIPPED)
                    next = chain[chain_played]
                if next == 0
                    break
                void vk(bank_a, A_CLOSE_MEDIA)
                name_to_bf00(next)
                void vk(bank_a, A_LOAD_MEDIA)
                if VK_IS_VIDEO == 0 or VK_IS_SUPPORTED == 0
                    break
                if VK_IS_SPI_VIDEO != 0 and is_hostfs()
                    break
                if not again
                    chain_played++
                VK_VOLUME = volume
                cx16.r7 = &kc1                     ; (LOAD_MEDIA puts VIDKIT's own back)
                void vk(bank_a + 1, B_HOOK_CONTROL1)
                key_extra()
                fps = VK_FPS
                frames = mklong2(VK_FRAMES_HI, VK_FRAMES_LO)
                video_screen()
                if not again and chain_start[chain_played - 1] > 0 {
                    cx16.r0 = lsw(chain_start[chain_played - 1])
                    cx16.r1L = lsb(msw(chain_start[chain_played - 1]))
                    void vk(bank_a, A_SET_START_FRAME)
                }
                play_now()
                result = ended()
                volume = VK_VOLUME
                video_out()
            }
        } else
            pointer_restore()
        void vk(bank_a, A_CLOSE_MEDIA)
        leave()
        reopen_cmd()
        if was_video
            mouse_on()
        ; Veranda has its pointer where it was, and will add the mouse's whole move
        ; since then at its next read (it follows the mouse relatively): where
        ; mouse_poll has drawn it meanwhile

        if was_video {
            pal_fill(pal_work, 0)
            pal_write(pal_work)
            void vr.SetVideoMode(vr.graphMode)     ; Veranda's layers and scale, both screens cleared
            pal_write(pal_work)
            restore_vram()                         ; the pointer's pictures and the sprites
            if redraw != 0
                void call(redraw)
            fade(0, pal_veranda)
        }
        start_frame = 0
        start_jiffies = 0
        sys.memset(&chain_start, CHAIN_MAX * 4, 0)
        return result
    }

    sub ended() -> ubyte {
        ; after play_now: FINISHED or STOPPED, and loop_requested. A stop wins over
        ; VIDKIT's F5 loop: LOOP_FLAG stays set after Esc, and taking it as a loop
        ; request then played the video again and again (Esc could never end it)
        if VK_MANEXIT == $FF or stop_request {
            VK_LOOP_FLAG = 0
            loop_requested = false
            return STOPPED
        }
        if skip_key != 0 and VK_MANEXIT == skip_key {
            VK_LOOP_FLAG = 0
            loop_requested = false
            return SKIPPED
        }
        loop_requested = VK_LOOP_FLAG != 0
        return FINISHED
    }

    sub play_now() {
        ; VIDKIT plays what is loaded (for limit_jiffies at most: PLAY_TO_TIMER,
        ; which uses its own KeyController1 in place of kc1)
        play_start = jiffies()
        VK_MANEXIT = 0                     ; (a skip of the video before must not stay)
        paused_total = 0
        play_offset = 0
        if not was_video
            play_offset = start_jiffies
        if limit_jiffies > 0 {
            cx16.r4 = lsw(limit_jiffies)
            cx16.r5 = msw(limit_jiffies)
            void vk(bank_a, A_PLAY_TO_TIMER)
        } else
            void vk(bank_a, A_PLAY_MEDIA)
        played_jiffies = elapsed_jiffies()
    }

    ubyte border                          ; DC_BORDER for the video playing (kc1 keeps it)

    sub video_screen() {
        ; VERA as a standalone VIDKIT player (PLAYLIST, PLAYPARTS) has it before
        ; each video, the first and every chained one: video memory $00000-$1AFFF
        ; cleared (the last video's frame and sprite buffers: a skip leaves a
        ; frame half written; as the players' verafx.clear), the KERNAL's
        ; layers, VGA on, and the border: palette entry 16 below 8 bits a
        ; pixel, else 0 (an 8 bpp video's palette, new each frame, would make
        ; any other entry flash in the bars round a boxed picture)
        vram_clear()
        kernal_layers()
        output_on()
        border = 0
        if @($0505) < 8                     ; the SPV header's bits a pixel
            border = $10
        cx16.VERA_CTRL = 0
        @($9f2c) = border                   ; DC_BORDER (DCSEL 0)
    }

    asmsub vram_clear() clobbers(A,X,Y) {
        ; VRAM $00000-$1AFFF to 0: 256 + 176 pages (the palette black meanwhile)
        %asm {{
            stz  $9f25
            stz  $9f20
            stz  $9f21
            lda  #$10                   ; bank 0, increment 1
            sta  $9f22
            lda  #0
            ldx  #0
-           ldy  #0
-           sta  $9f23
            dey
            bne  -
            dex
            bne  --
            ldx  #176
-           ldy  #0
-           sta  $9f23
            dey
            bne  -
            dex
            bne  --
            rts
        }}
    }

    sub output_on() {
        ; a video never starts on a blanked screen: Veranda's blanking (V184)
        ; clears DC_VIDEO's output mode (bits 0-1). If it is 0, VGA for the
        ; video; leave() puts Veranda's DC_VIDEO back whole (and its wake, at
        ; the next input, its own mode). Programs should also hold the
        ; blanking off for a run of plays: vr.blankDelay = 0, then back.
        cx16.VERA_CTRL = 0
        if (cx16.VERA_DC_VIDEO & 3) == 0
            cx16.VERA_DC_VIDEO |= 1
    }

    sub video_out() {
        ; a video ended: where it stopped, its last palette out to black, its sprites hidden
        end_frame = mklong2(@($36) as uword, mkword(@($35), @($34)))
        pal_read(pal_work)
        fade(pal_work, 0)
        void vk(bank_a + 1, B_HIDE_SPRITES)
    }

    ; ---------------------------------------------------------------- the pointer while media plays
    ; Veranda leaves the KERNAL's mouse on (mouse_config $FF): with the ROM's
    ; interrupt handler in charge (an excursion) the KERNAL moves sprite 0 to
    ; ITS coordinates (a 1016 x 504 range) on every move, and switches it on
    ; (its sprite_set_position sets the z-depth if clear).

    extsub $FF68 = k_mouse_config(ubyte shape @A, ubyte width @X, ubyte height @Y) clobbers(A,X,Y)

    sub mouse_off() {
        ; a video: no pointer at all - the KERNAL's mouse off (width 0: its range and
        ; position kept), sprite 0 off; the mouse's moves meanwhile are lost
        k_mouse_config(0, 0, 0)
    }

    sub mouse_on() {
        ; after a video: the KERNAL's mouse on again as Veranda had it, not
        ; centred (width 0): Veranda's last reading still holds, no jump
        k_mouse_config($FF, 0, 0)
    }

    const ubyte PTR_SPR = 2            ; audio: the pointer's stand-in (Veranda sprite 2, a program's: in front of 3-127, vktape's disc)
    ubyte[8] spr0

    sub pointer_takeover() {
        ; audio: the KERNAL keeps moving sprite 0, so sprite 0 shows a blank
        ; picture (zeros at VRAM $12C00: Veranda's save-under, unused with no menu
        ; open) and sprite PTR_SPR, Veranda's pointer copied, is the one mouse_poll
        ; moves. The attributes and those bytes saved first, put back after.
        ubyte old = cx16.ram_bank
        cx16.ram_bank = save_bank
        vram_at($1FC00)
        vram_to_bank(S_SPRATTR, 4)
        vram_at($12C00)
        vram_to_bank(S_UNDER, 2)
        cx16.ram_bank = old
        vram_at($12C00)
        repeat 512
            cx16.VERA_DATA0 = 0
        ubyte i
        vram_at($1FC00)
        for i in 0 to 7
            spr0[i] = cx16.VERA_DATA0
        vram_at($1FC00 + (PTR_SPR as long) * 8)
        for i in 0 to 7
            cx16.VERA_DATA0 = spr0[i]
        vram_at($1FC00)
        cx16.VERA_DATA0 = lsb($12C00 >> 5)
        cx16.VERA_DATA0 = msb($12C00 >> 5) | (spr0[1] & $80)
        ; and 8 x 8: Veranda's pointer sprite is larger than the zeros (its
        ; lower rows would show the save-under's bytes, a block that follows
        ; the KERNAL's coordinates). The KERNAL sets only position and z-depth.
        vram_at($1FC07)
        cx16.VERA_DATA0 = spr0[7] & $0F
    }

    sub pointer_restore() {
        ubyte old = cx16.ram_bank
        cx16.ram_bank = save_bank
        vram_at($12C00)
        bank_to_vram(S_UNDER, 2)
        vram_at($1FC00)
        bank_to_vram(S_SPRATTR, 4)
        cx16.ram_bank = old
    }

    sub kernal_layers() {
        ; the layers as a standalone VIDKIT player finds them (the KERNAL's
        ; screen_init): VIDKIT sets the mode with the KERNAL's screen_mode, which
        ; sizes the layers but keeps their VRAM bases - with Veranda's colour map
        ; on, layer 1 is Veranda's bitmap and would show through the video
        ; (interrupts off: with DCSEL 1 below, $9F2C is VSTOP; an interrupt that
        ; put DCSEL back to 0 in between turned a window write into the border)
        %asm {{
            php
            sei
        }}
        cx16.VERA_CTRL = 0
        @($9f34) = $60                      ; layer 1: text, 128 x 64 map, 1 bpp
        @($9f35) = lsb($1B000 >> 9)         ; its map at $1B000
        @($9f36) = lsb($1F000 >> 11) << 2   ; its font at $1F000
        @($9f37) = 0
        @($9f38) = 0
        @($9f39) = 0
        @($9f3a) = 0
        @($9f2e) = 0                        ; layer 0: map and tiles from 0, no scroll
        @($9f2f) = 0
        @($9f30) = 0
        @($9f31) = 0
        @($9f32) = 0
        @($9f33) = 0
        cx16.VERA_CTRL = 2                  ; the display window: the whole screen
        @($9f29) = 0                        ; HSTART, HSTOP: bits 9-2
        @($9f2a) = 640 >> 2
        @($9f2b) = 0                        ; VSTART, VSTOP: bits 8-1
        @($9f2c) = 480 >> 1
        cx16.VERA_CTRL = 0
        %asm {{
            plp
        }}
    }

    sub reopen_cmd() {
        ; Veranda keeps the DOS command channel open (logical file 15, secondary
        ; address 15, no name: its kernel/f/stream.s, CmdOpen) and remembers it
        ; in its own kernel; VIDKIT opens and closes logical file 15 while it
        ; plays (its fast mode, its file checks), and on CMDR-DOS closing the
        ; command channel closes every channel. Opened again here as Veranda
        ; opens it (already open: the KERNAL says so and nothing changes) -
        ; else Veranda's next status read takes the keyboard and waits for RETURN.
        k_clrchn()
        k_setnam(0, 0)
        k_setlfs(15, 8, 15)
        k_open()
        k_clrchn()
    }

    sub name_to_bf00(str name) {
        ; VIDKIT takes the name at bank 0's $BF00, 0-terminated, without extension
        ubyte old = cx16.ram_bank
        cx16.ram_bank = 0
        ubyte i = 0
        while name[i] != 0 and i < 95 {
            @($BF00 + i) = name[i]
            i++
        }
        @($BF00 + i) = 0
        cx16.ram_bank = old
    }


    ; ================================================================= while media plays

    long  play_start                   ; jiffies when play began
    long  paused_total                 ; jiffies spent paused
    long  play_offset                  ; audio: start_jiffies (where it began in the file)
    long  played_jiffies               ; how far it played (elapsed_jiffies() when play returned)
    uword mouse_x0                     ; Veranda's pointer when play began
    uword mouse_y0
    uword screen_w                     ; Veranda's screen size then
    uword screen_h
    uword kmouse_x0                    ; the KERNAL's mouse then
    uword kmouse_y0

    sub elapsed_jiffies() -> long {
        ; how long the media has played (pauses left out)
        return jiffies() - play_start - paused_total + play_offset
    }

    asmsub jiffies() -> long @R0R1 {
        ; the KERNAL's jiffy clock (24 bits)
        %asm {{
            jsr  $ffde                  ; RDTIM: a low, x middle, y high
            sta  cx16.r0
            stx  cx16.r0+1
            sty  cx16.r1
            stz  cx16.r1+1
            rts
        }}
    }

    sub mouse_start() {
        ; inside an excursion: the KERNAL's mouse position now goes with Veranda's pointer
        mouse_get()
        kmouse_x0 = cx16.r14
        kmouse_y0 = cx16.r15
    }

    asmsub mouse_get() clobbers(X,Y) -> ubyte @A {
        ; KERNAL mouse_get: x in r14, y in r15, the buttons in a
        %asm {{
            ldx  #cx16.r14
            jmp  $ff6b
        }}
    }

    sub mouse_poll() {
        ; from a control routine: mouse_x, mouse_y and mouse_buttons, and Veranda's
        ; pointer (sprite 0) moved to match
        mouse_buttons = mouse_get() & 7
        word nx = (mouse_x0 as word) + (cx16.r14 as word) - (kmouse_x0 as word)
        word ny = (mouse_y0 as word) + (cx16.r15 as word) - (kmouse_y0 as word)
        if nx < 0
            nx = 0
        if ny < 0
            ny = 0
        if nx > ((screen_w - 1) as word)
            nx = (screen_w - 1) as word
        if ny > ((screen_h - 1) as word)
            ny = (screen_h - 1) as word
        mouse_x = nx as uword
        mouse_y = ny as uword
        if not was_video {
            vram_at($1FC02 + (PTR_SPR as long) * 8) ; the stand-in's x and y
            cx16.VERA_DATA0 = lsb(mouse_x)
            cx16.VERA_DATA0 = msb(mouse_x)
            cx16.VERA_DATA0 = lsb(mouse_y)
            cx16.VERA_DATA0 = msb(mouse_y)
        }
    }

    sub audio_length() {
        ; the PCM data's size and rate from the file's header (golden RAM $0522)
        audio_rate = 0
        audio_bytes = 0
        if VK_IS_WAV != 0 {
            audio_bytes = peekl($054A)                      ; the data chunk's size
            audio_rate = peekl($053E)                       ; bytes a second
        } else {
            ; ZCM: the VERA rate byte at $0529 (Hz = rate * 48828.125 / 128)
            long hz = (@($0529) as long) * 48828 / 128
            audio_rate = hz
            if VK_PCM_STEREO != 0
                audio_rate *= 2
            if VK_PCM_16BIT != 0
                audio_rate *= 2
            if peekw($0522) == $FFFF
                audio_bytes = mklong2(peekw($0526), peekw($0524))           ; a HUGE ZCM: 32 bits
            else
                audio_bytes = (peekw($0526) as long) * 256 + @($0525)       ; standard: 24 bits
        }
        audio_jiffies = 0
        if audio_rate > 0
        {
            long secs = audio_bytes / audio_rate
            long rest = audio_bytes - secs * audio_rate      ; (no % on longs on the 6502 yet)
            audio_jiffies = secs * 60 + rest * 60 / audio_rate
        }
    }

    sub is_hostfs() -> bool {
        ; the emulator's HostFS: x16emu, and the directory's header names "HOST"
        ; (as VIDKIT's and the players' PENV.IS_HOST_FS find it)
        if @($9FBE) != '1' or @($9FBF) != '6'
            return false
        ubyte[4] name
        ubyte quotes = 0
        ubyte n = 0
        ubyte c
        k_setnam(1, "$")
        k_setlfs(11, 8, 0)
        k_open()
        k_chkin(11)
        while quotes < 2 and n < 200 {
            c = k_chrin()
            if k_readst() != 0
                break
            if c == 34
                quotes++
            n++
        }
        if quotes == 2 {
            void k_chrin()
            for n in 0 to 3
                name[n] = k_chrin()
        }
        k_clrchn()
        k_close(11)
        return quotes == 2 and name[0] == 'H' and name[1] == 'O' and name[2] == 'S' and name[3] == 'T'
    }

    extsub $FFBD = k_setnam(ubyte length @A, str name @XY)
    extsub $FFBA = k_setlfs(ubyte lfn @A, ubyte device @X, ubyte sa @Y)
    extsub $FFC0 = k_open() clobbers(A,X,Y)
    extsub $FFC6 = k_chkin(ubyte lfn @X) clobbers(A,X)
    extsub $FFCF = k_chrin() clobbers(X,Y) -> ubyte @A
    extsub $FFB7 = k_readst() -> ubyte @A
    extsub $FFCC = k_clrchn() clobbers(A,X)
    extsub $FFC3 = k_close(ubyte lfn @A) clobbers(A,X,Y)

    ; ---------------------------------------------------------------- VIDKIT's hooks

    asmsub kc1() {
        ; KeyController1, every frame: a video's border (video_screen), audio's
        ; end of file (as VIDKIT's AudioCheck),
        ; the program's control routine, the stop and pause requests; then
        ; kbdbuf_peek (z clear: a key waits, VIDKIT's own keys handle it)
        %asm {{
            lda  p8v_was_video
            beq  +
            ; a video: its border every frame (DCSEL and ADDRSEL put back as they were)
            lda  $9f25
            pha
            stz  $9f25
            lda  p8v_border
            sta  $9f2c
            pla
            sta  $9f25
+           lda  p8v_was_audio
            beq  +
            jsr  $ffb7                  ; READST
            beq  +
            lda  #1
            sta  $0491
            lda  #$ff
            sta  $32
            lda  #0                     ; (z set: no key)
            rts
+           lda  p8v_control
            ora  p8v_control+1
            beq  +
            lda  p8v_control
            ldy  p8v_control+1
            jsr  p8s_user_call
+           lda  p8v_stop_request
            beq  +
            lda  #$ff
            sta  $32
            sta  $0465
            lda  #0
            rts
+           lda  p8v_pause_request
            beq  +
            lda  #<p8s_pause_loop
            ldy  #>p8s_pause_loop
            jsr  p8s_user_call
+           jmp  $febd                  ; kbdbuf_peek
        }}
    }

    asmsub driver_tramp() {
        ; VIDKIT's frame driver for audio: the program's frame_driver, safely
        %asm {{
            lda  p8v_frame_driver
            ldy  p8v_frame_driver+1
            jmp  p8s_user_call
        }}
    }

    asmsub user_call(uword routine @AY) clobbers(A,X,Y) {
        ; calls Prog8 code from inside VIDKIT's play loop: keeps what VIDKIT has
        ; there (r0-r15, zero page $61-$7F: its Prog8 variables and scratch, the
        ; RAM bank, VERA's CTRL and port 0 address) and puts it back after
        %asm {{
            sta  _j+1
            sty  _j+2
            ldx  #31
-           lda  $02,x
            sta  p8v_keep_r,x
            dex
            bpl  -
            ldx  #$7f-$61
-           lda  $61,x
            sta  p8v_keep_zp,x
            dex
            bpl  -
            lda  $00
            sta  p8v_keep_io
            lda  $9f25
            sta  p8v_keep_io+1
            stz  $9f25
            lda  $9f20
            sta  p8v_keep_io+2
            lda  $9f21
            sta  p8v_keep_io+3
            lda  $9f22
            sta  p8v_keep_io+4
            jsr  _j
            stz  $9f25
            lda  p8v_keep_io+2
            sta  $9f20
            lda  p8v_keep_io+3
            sta  $9f21
            lda  p8v_keep_io+4
            sta  $9f22
            lda  p8v_keep_io+1
            sta  $9f25
            lda  p8v_keep_io
            sta  $00
            ldx  #$7f-$61
-           lda  p8v_keep_zp,x
            sta  $61,x
            dex
            bpl  -
            ldx  #31
-           lda  p8v_keep_r,x
            sta  $02,x
            dex
            bpl  -
            rts
_j          jmp  $ffff
        }}
    }
    ubyte[32] keep_r
    ubyte[31] keep_zp
    ubyte[5] keep_io

    sub pause_loop() {
        ; paused: the PCM stopped; the control routine still called (the mouse);
        ; space or clearing pause_request goes on, ESC or stop_request stops
        paused = true
        long since = jiffies()
        cx16.VERA_AUDIO_RATE = 0
        k_clrchn()          ; the keyboard: VIDKIT's input channel is the media file
                            ; (it selects its channel again before every read)
        while pause_request and not stop_request {
            if control != 0
                void call(control)
            ubyte k = k_getin()
            if k == 32
                pause_request = false
            else if k == 27
                stop_request = true
        }
        cx16.VERA_AUDIO_RATE = VK_RATEBYTE
        paused_total += jiffies() - since
        paused = false
    }
    extsub $FFE4 = k_getin() clobbers(X,Y) -> ubyte @A

    ; ================================================================= calling VIDKIT

    asmsub vk(ubyte bank @A, uword routine @XY) clobbers(A,X,Y) -> bool @Pc {
        ; jsr routine in RAM bank `bank` (the R registers set by the caller); the
        ; carry VIDKIT returns comes back; the RAM bank is put back
        %asm {{
            stx  _j+1
            sty  _j+2
            ldx  $00
            phx
            sta  $00
            jsr  _j
            pla                 ; (keeps the carry)
            sta  $00
            rts
_j          jmp  $ffff
        }}
    }

    sub key_extra() {
        ; VIDKIT's extra exit key: skip_key, or none (INIT clears it; set again
        ; after each LOAD_MEDIA, in case a load clears it too)
        if skip_key != 0
            void vk_a(bank_a, A_SET_KEYEXTRA, skip_key)
        else
            void vk(bank_a, A_CLEAR_KEYEXTRA)
    }

    asmsub vk_a(ubyte bank @A, uword routine @R14, ubyte areg @Y) clobbers(A,X,Y) -> bool @Pc {
        ; as vk, with a value in A for the routine
        %asm {{
            ldx  cx16.r14
            stx  _j+1
            ldx  cx16.r14+1
            stx  _j+2
            ldx  $00
            phx
            sta  $00
            tya
            jsr  _j
            pla
            sta  $00
            rts
_j          jmp  $ffff
        }}
    }

    asmsub vk_xy(ubyte bank @A, uword routine @R14, uword xy @R15) clobbers(A,X,Y) -> bool @Pc {
        ; as vk, with a pointer for the routine in X (low) and Y (high)
        %asm {{
            ldx  cx16.r14
            stx  _j+1
            ldx  cx16.r14+1
            stx  _j+2
            ldx  $00
            phx
            sta  $00
            ldx  cx16.r15
            ldy  cx16.r15+1
            jsr  _j
            pla
            sta  $00
            rts
_j          jmp  $ffff
        }}
    }

    ; ================================================================= Veranda parked and back

    asmsub enter() clobbers(A,X,Y) {
        %asm {{
            php
            sei
            lda  $00
            sta  p8v_saved_ram
            lda  $01
            sta  p8v_saved_rom
            lda  p8v_save_bank
            sta  $00
            ldx  #$7f-$22               ; zero page $22-$7F
-           lda  $22,x
            sta  $a000,x
            dex
            bpl  -
            ldx  #$d3-$a9               ; zero page $A9-$D3
-           lda  $a9,x
            sta  $a060,x
            dex
            bpl  -
            ldx  #31                    ; the vectors $0314-$0333
-           lda  $0314,x
            sta  $a090,x
            dex
            bpl  -
            ldx  #0                     ; golden RAM $0400-$07FF
-           lda  $0400,x
            sta  $a200,x
            lda  $0500,x
            sta  $a200+$100,x
            lda  $0600,x
            sta  $a200+$200,x
            lda  $0700,x
            sta  $a200+$300,x
            inx
            bne  -
            ; VERA: CTRL, IEN, AUDIO_CTRL, DC (DCSEL 0: VIDEO, HSCALE, VSCALE, BORDER;
            ; DCSEL 1: HSTART, HSTOP, VSTART, VSTOP), layer 0 and layer 1
            lda  $9f25
            sta  $a0b0+0
            lda  $9f26
            sta  $a0b0+1
            lda  $9f3b
            sta  $a0b0+2
            stz  $9f25
            ldx  #3
-           lda  $9f29,x
            sta  $a0b0+4,x
            dex
            bpl  -
            lda  #2
            sta  $9f25
            ldx  #3
-           lda  $9f29,x
            sta  $a0b0+8,x
            dex
            bpl  -
            stz  $9f25
            ldx  #13                    ; $9F2D-$9F3A
-           lda  $9f2d,x
            sta  $a0b0+12,x
            dex
            bpl  -
            stz  $00                    ; bank 0's $BF00 page
            ldx  #0
-           lda  $bf00,x
            sta  p8v_bf00_save,x
            inx
            bne  -
            lda  p8v_saved_ram
            sta  $00
            jsr  $ff8a                  ; RESTOR: the ROM's vectors $0314-$0333
            lda  #1
            sta  $9f26                  ; VERA: VSYNC only
            lda  #4
            sta  $01                    ; ROM bank 4: VIDKIT's float code
            plp
            cli
            rts
        }}
    }

    asmsub leave() clobbers(A,X,Y) {
        %asm {{
            php
            sei
            stz  $00                    ; bank 0's $BF00 page
            ldx  #0
-           lda  p8v_bf00_save,x
            sta  $bf00,x
            inx
            bne  -
            lda  p8v_save_bank
            sta  $00
            ldx  #$7f-$22
-           lda  $a000,x
            sta  $22,x
            dex
            bpl  -
            ldx  #$d3-$a9
-           lda  $a060,x
            sta  $a9,x
            dex
            bpl  -
            ldx  #31
-           lda  $a090,x
            sta  $0314,x
            dex
            bpl  -
            ldx  #0
-           lda  $a200,x
            sta  $0400,x
            lda  $a200+$100,x
            sta  $0500,x
            lda  $a200+$200,x
            sta  $0600,x
            lda  $a200+$300,x
            sta  $0700,x
            inx
            bne  -
            stz  $9f25
            ldx  #13
-           lda  $a0b0+12,x
            sta  $9f2d,x
            dex
            bpl  -
            lda  #2
            sta  $9f25
            ldx  #3
-           lda  $a0b0+8,x
            sta  $9f29,x
            dex
            bpl  -
            stz  $9f25
            ldx  #3
-           lda  $a0b0+4,x
            sta  $9f29,x
            dex
            bpl  -
            lda  $a0b0+2
            sta  $9f3b
            lda  $a0b0+1
            sta  $9f26
            lda  $a0b0+0
            sta  $9f25
            lda  p8v_saved_rom
            sta  $01
            lda  p8v_saved_ram
            sta  $00
            plp
            cli
            rts
        }}
    }

    ; ================================================================= VRAM

    sub save_vram() {
        ; the sprite attributes into save_bank, the sprite pictures into +1, +2
        ubyte old = cx16.ram_bank
        vram_at($1FC00)
        cx16.ram_bank = save_bank
        vram_to_bank(S_SPRATTR, 4)
        vram_at($16C00)
        cx16.ram_bank = save_bank + 1
        vram_to_bank($A000, 32)
        cx16.ram_bank = save_bank + 2
        vram_to_bank($A000, 32)
        cx16.ram_bank = old
    }

    sub restore_vram() {
        ubyte old = cx16.ram_bank
        vram_at($16C00)
        cx16.ram_bank = save_bank + 1
        bank_to_vram($A000, 32)
        cx16.ram_bank = save_bank + 2
        bank_to_vram($A000, 32)
        vram_at($1FC00)
        cx16.ram_bank = save_bank
        bank_to_vram(S_SPRATTR, 4)
        cx16.ram_bank = old
    }

    sub vram_at(long address) {
        cx16.VERA_CTRL = 0
        ; (on a long, Prog8's msb() is the top byte: the middle one is msb(lsw()))
        cx16.VERA_ADDR_L = lsb(address)
        cx16.VERA_ADDR_M = msb(lsw(address))
        cx16.VERA_ADDR_H = lsb(msw(address)) & 1 | $10          ; increment 1
    }

    asmsub vram_to_bank(uword dest @AY, ubyte pages @X) clobbers(A,X,Y) {
        %asm {{
            sta  _d+1
            sty  _d+2
            ldy  #0
-           lda  $9f23
_d          sta  $ffff,y
            iny
            bne  -
            inc  _d+2
            dex
            bne  -
            rts
        }}
    }

    asmsub bank_to_vram(uword src @AY, ubyte pages @X) clobbers(A,X,Y) {
        %asm {{
            sta  _s+1
            sty  _s+2
            ldy  #0
_s          lda  $ffff,y
            sta  $9f23
            iny
            bne  _s
            inc  _s+2
            dex
            bne  _s
            rts
        }}
    }

    ; ================================================================= the palette

    ; the palette routines map the save bank in at $A000 (pal_work, pal_step;
    ; a buffer below $A000 works too) and put the RAM bank back after

    sub pal_read(uword buf) {
        ubyte old = cx16.ram_bank
        cx16.ram_bank = save_bank
        vram_at($1FA00)
        uword i
        for i in 0 to 511
            @(buf + i) = cx16.VERA_DATA0
        cx16.ram_bank = old
    }

    sub pal_write(uword buf) {
        ubyte old = cx16.ram_bank
        cx16.ram_bank = save_bank
        vram_at($1FA00)
        pal_out(buf)
        cx16.ram_bank = old
    }

    sub pal_fill(uword buf, uword colour) {
        ; every entry one colour ($0RGB)
        ubyte old = cx16.ram_bank
        cx16.ram_bank = save_bank
        uword i
        for i in 0 to 510 step 2
            pokew(buf + i, colour)
        cx16.ram_bank = old
    }

    extsub $FFDE = RDTIM() -> ubyte @A

    sub fade(uword src, uword dst) {
        ; from one palette to another in fade_steps steps, one a jiffy; 0 = black.
        ; Each step is worked out first (it takes longer than a jiffy), then
        ; written at the jiffy's start in one fast copy, so the colours change
        ; at once, not part way down the screen
        ubyte s
        uword i
        ubyte a
        ubyte b
        ubyte hi
        ubyte lo
        ubyte old = cx16.ram_bank
        cx16.ram_bank = save_bank
        for s in 1 to fade_steps {
            for i in 0 to 511 {
                a = 0
                b = 0
                if src != 0
                    a = @(src + i)
                if dst != 0
                    b = @(dst + i)
                hi = mix(a >> 4, b >> 4, s)
                lo = mix(a & 15, b & 15, s)
                @(pal_step + i) = hi << 4 | lo
            }
            ubyte t = RDTIM()
            while RDTIM() == t { }
            vram_at($1FA00)
            pal_out(pal_step)
        }
        cx16.ram_bank = old
    }

    asmsub pal_out(uword buf @AY) {
        ; 512 bytes to VERA_DATA0 (its address set), quickly
        %asm {{
            sta  cx16.r0
            sty  cx16.r0+1
            ldx  #2
            ldy  #0
-           lda  (cx16.r0),y
            sta  cx16.VERA_DATA0
            iny
            bne  -
            inc  cx16.r0+1
            dex
            bne  -
            rts
        }}
    }

    sub mix(ubyte a, ubyte b, ubyte s) -> ubyte {
        ; a nibble s/fade_steps of the way from a to b
        if b >= a
            return a + (b - a) * s / fade_steps
        return a - (a - b) * s / fade_steps
    }
}
