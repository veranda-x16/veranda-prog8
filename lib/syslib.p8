%option no_symbol_prefixing, ignore_unused

; syslib for Prog8's "veranda" target: a Veranda application.
;
; How a Veranda application runs (Veranda's sdk/docs/GUIDE.md, section 1):
; Veranda loads it at $0801 and jumps there; main.start sets things up
; (draws, installs its menus, points vr.appMain, vr.keyVector ... at its
; routines) and RETURNS. From then on Veranda's main loop owns the machine
; and calls back into the program through those vectors. A program ends with
; sys.exit() (back to the desktop) and never returns to BASIC.
;
; This file gives Prog8 what it needs from every target (the cx16.r0-r15
; virtual registers, sys.exit, p8_sys_startup) and the start-up that hands
; control to Veranda's main loop, as Veranda's own C start-up (crt0.s) does.

%import shared_sys_functions

sys {
    const ubyte target = 255            ; a custom target
    const uword  MainLoop     = $88C3   ; Veranda's main loop (vr.MainLoop)
    const uword  EnterDeskTop = $892C   ; back to the desktop (vr.EnterDeskTop)

    asmsub start_flags() -> ubyte @A {
        ; r0L as Veranda left it when it started the program: ST_LD_DATA set when
        ; the shell started it to open a document (its name in vr.dataLongName,
        ; its folder in vr.curDirName). Prog8's start-up keeps it before anything
        ; can change r0; any time later, this returns it.
        %asm {{
            lda  p8_sys_startup.init_system._flags
            rts
        }}
    }

    asmsub reset_system() {
        ; Veranda programs don't reset the machine: back to the desktop.
        %asm {{
            jmp  EnterDeskTop
        }}
    }

    asmsub exit(ubyte returnvalue @A) {
        ; -- end the program: back to Veranda's desktop (the return value is ignored)
        %asm {{
            jmp  EnterDeskTop
        }}
    }

    asmsub exit2(ubyte resulta @A, ubyte resultx @X, ubyte resulty @Y) {
        %asm {{
            jmp  EnterDeskTop
        }}
    }

    asmsub exit3(ubyte resulta @A, ubyte resultx @X, ubyte resulty @Y, bool carry @Pc) {
        %asm {{
            jmp  EnterDeskTop
        }}
    }
}


p8_sys_startup {
    %option force_output

    asmsub  init_system() {
        ; first thing at the program's start, before main.start clears the variables
        %asm {{
            lda  cx16.r0L
            sta  _flags
            rts
            ; the flags in the code segment: main.start's BSS clear doesn't reach here
_flags      .byte 0
            ; !notreached!
        }}
    }

    asmsub  init_system_phase2() {
        %asm {{
            rts
        }}
    }

    asmsub  cleanup_at_exit() {
        ; main.start returned: Veranda's main loop takes over, with an empty stack
        ; (as Veranda's StartAppl leaves it, so the task switcher can put the
        ; program aside: Veranda's DECISIONS V86)
        %asm {{
            ldx  #$ff
            txs
            jmp  sys.MainLoop
        }}
    }
}


cx16 {
    ; the sixteen virtual 16-bit registers in the zeropage: GEOS's and Veranda's r0-r15
    &uword r0  = $0002
    &uword r1  = $0004
    &uword r2  = $0006
    &uword r3  = $0008
    &uword r4  = $000a
    &uword r5  = $000c
    &uword r6  = $000e
    &uword r7  = $0010
    &uword r8  = $0012
    &uword r9  = $0014
    &uword r10 = $0016
    &uword r11 = $0018
    &uword r12 = $001a
    &uword r13 = $001c
    &uword r14 = $001e
    &uword r15 = $0020

    &word r0s  = $0002
    &word r1s  = $0004
    &word r2s  = $0006
    &word r3s  = $0008
    &word r4s  = $000a
    &word r5s  = $000c
    &word r6s  = $000e
    &word r7s  = $0010
    &word r8s  = $0012
    &word r9s  = $0014
    &word r10s = $0016
    &word r11s = $0018
    &word r12s = $001a
    &word r13s = $001c
    &word r14s = $001e
    &word r15s = $0020

    &long r0r1sl  = $0002
    &long r2r3sl  = $0006
    &long r4r5sl  = $000a
    &long r6r7sl  = $000e
    &long r8r9sl  = $0012
    &long r10r11sl = $0016
    &long r12r13sl = $001a
    &long r14r15sl = $001e

    &ubyte r0L  = $0002
    &ubyte r1L  = $0004
    &ubyte r2L  = $0006
    &ubyte r3L  = $0008
    &ubyte r4L  = $000a
    &ubyte r5L  = $000c
    &ubyte r6L  = $000e
    &ubyte r7L  = $0010
    &ubyte r8L  = $0012
    &ubyte r9L  = $0014
    &ubyte r10L = $0016
    &ubyte r11L = $0018
    &ubyte r12L = $001a
    &ubyte r13L = $001c
    &ubyte r14L = $001e
    &ubyte r15L = $0020

    &ubyte r0H  = $0003
    &ubyte r1H  = $0005
    &ubyte r2H  = $0007
    &ubyte r3H  = $0009
    &ubyte r4H  = $000b
    &ubyte r5H  = $000d
    &ubyte r6H  = $000f
    &ubyte r7H  = $0011
    &ubyte r8H  = $0013
    &ubyte r9H  = $0015
    &ubyte r10H = $0017
    &ubyte r11H = $0019
    &ubyte r12H = $001b
    &ubyte r13H = $001d
    &ubyte r14H = $001f
    &ubyte r15H = $0021

    &byte r0sL  = $0002
    &byte r1sL  = $0004
    &byte r2sL  = $0006
    &byte r3sL  = $0008
    &byte r4sL  = $000a
    &byte r5sL  = $000c
    &byte r6sL  = $000e
    &byte r7sL  = $0010
    &byte r8sL  = $0012
    &byte r9sL  = $0014
    &byte r10sL = $0016
    &byte r11sL = $0018
    &byte r12sL = $001a
    &byte r13sL = $001c
    &byte r14sL = $001e
    &byte r15sL = $0020

    &byte r0sH  = $0003
    &byte r1sH  = $0005
    &byte r2sH  = $0007
    &byte r3sH  = $0009
    &byte r4sH  = $000b
    &byte r5sH  = $000d
    &byte r6sH  = $000f
    &byte r7sH  = $0011
    &byte r8sH  = $0013
    &byte r9sH  = $0015
    &byte r10sH = $0017
    &byte r11sH = $0019
    &byte r12sH = $001b
    &byte r13sH = $001d
    &byte r14sH = $001f
    &byte r15sH = $0021

    &bool r0bL  = $0002
    &bool r1bL  = $0004
    &bool r2bL  = $0006
    &bool r3bL  = $0008
    &bool r4bL  = $000a
    &bool r5bL  = $000c
    &bool r6bL  = $000e
    &bool r7bL  = $0010
    &bool r8bL  = $0012
    &bool r9bL  = $0014
    &bool r10bL = $0016
    &bool r11bL = $0018
    &bool r12bL = $001a
    &bool r13bL = $001c
    &bool r14bL = $001e
    &bool r15bL = $0020

    &bool r0bH  = $0003
    &bool r1bH  = $0005
    &bool r2bH  = $0007
    &bool r3bH  = $0009
    &bool r4bH  = $000b
    &bool r5bH  = $000d
    &bool r6bH  = $000f
    &bool r7bH  = $0011
    &bool r8bH  = $0013
    &bool r9bH  = $0015
    &bool r10bH = $0017
    &bool r11bH = $0019
    &bool r12bH = $001b
    &bool r13bH = $001d
    &bool r14bH = $001f
    &bool r15bH = $0021

    ; RAM bank and ROM bank selection
    &ubyte ram_bank = $0000
    &ubyte rom_bank = $0001

    ; VERA's registers, for programs that write VRAM themselves (Veranda's
    ; GUIDE.md section 9 does, for the tile layer and its palette rows)
    &ubyte VERA_ADDR_L      = $9f20
    &ubyte VERA_ADDR_M      = $9f21
    &ubyte VERA_ADDR_H      = $9f22
    &ubyte VERA_DATA0       = $9f23
    &ubyte VERA_DATA1       = $9f24
    &ubyte VERA_CTRL        = $9f25
    &ubyte VERA_IEN         = $9f26
    &ubyte VERA_ISR         = $9f27
    &ubyte VERA_DC_VIDEO    = $9f29
    &ubyte VERA_AUDIO_CTRL  = $9f3b
    &ubyte VERA_AUDIO_RATE  = $9f3c
    &ubyte VERA_AUDIO_DATA  = $9f3d
}
