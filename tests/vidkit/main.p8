; Test: VIDKIT excursions from a Veranda program, run from an SD card image
; holding 8BG.WAV and BAB256.SPV. Logs (the test checks the last):
;   VKX SETUP OK
;   AUDIO <result> <control calls>, ALEN <audio jiffies> <rate / 100>,
;     APAUSE <jiffies paused> <elapsed at the end>     (finished, paused once)
;   ASTOP <result> <elapsed>                           (stopped after ~60 jiffies)
;   VIDEO <result> <end frame>, VCTRL <control calls>  (stopped by control at 4 s)
;   VKX BACK OK (Veranda's main loop runs again), VKX TEST DONE

%import vr
%import vrkit
%import vkx
%import vktape
%import conv
%import strings

main {
    ubyte[vrkit.MENU_HDR + 1 * vrkit.MENU_ITEM] bar
    ubyte[vrkit.MENU_HDR + 1 * vrkit.MENU_ITEM] m
    uword passes
    uword ctl_calls
    ubyte stage
    ubyte mode                 ; what the control routine does: 1 pause once, 2 stop, 0 count only
    bool  pause_done
    long  pause_at

    sub start() {
        draw()
        if not vkx.setup() {
            vr.LogText("VKX SETUP FAILED")
            return
        }
        vr.LogText("VKX SETUP OK")
        vkx.redraw = &draw
        vkx.frame_driver = &vktape.driver
        vkx.control = &control
        vr.appMain = &tick
    }

    sub draw() {
        vr.SetPattern(2)
        vr.WRectangle(0, 16, 639, 479)
        vr.SetPattern(0)
        vr.WRectangle(40, 40, 599, 439)
        vr.WFrameRectangle($ff, 40, 40, 599, 439)
        vr.WPutString("VIDKIT on Veranda: excursion test", 60, 70)
        vrkit.menu(m, 14, 28, 0, 60, vr.VERTICAL)
        vrkit.item("quit", vr.MENU_ACTION, &quit)
        vrkit.menu(bar, 0, 14, 0, 50, vr.HORIZONTAL)
        vrkit.item("Test", vr.SUB_MENU, &m)
        vr.DoMenu(&bar, 0)
    }

    sub control() {
        ; every frame while media plays
        ctl_calls++
        vkx.mouse_poll()
        long el = vkx.elapsed_jiffies()
        if mode == 1 {
            if not pause_done and not vkx.pause_request and el > 90 {
                vkx.pause_request = true
                pause_at = vkx.jiffies()
            }
            if vkx.pause_request and vkx.jiffies() - pause_at > 30 {
                vkx.pause_request = false
                pause_done = true
            }
        } else if mode == 2 {
            if el > 60
                vkx.stop_request = true
        } else if mode == 3 {
            if el > 240                              ; a video: four seconds
                vkx.stop_request = true
        }
    }

    sub log2(str what, ubyte r, uword n) {
        ubyte[48] line
        void strings.copy(what, line)
        void strings.append(line, conv.str_ub(r))
        void strings.append(line, " ")
        void strings.append(line, conv.str_uw(n))
        vr.LogText(line)
    }

    sub tick() {
        passes++
        ubyte r
        when stage {
            0 -> if passes > 60 {
                    stage = 1
                    vktape.draw(15, 140, "8BG.WAV")
                    mode = 1
                    ctl_calls = 0
                    r = vkx.play("8BG")
                    log2("AUDIO ", r, ctl_calls)
                    log2("ALEN ", 0, lsw(vkx.audio_jiffies))
                    log2("ARATE ", 0, lsw(vkx.audio_rate / 100))
                    log2("APAUSE ", 0, lsw(vkx.paused_total))
                    log2("AELAPSED ", 0, lsw(vkx.elapsed_jiffies()))
                    passes = 0
                }
            1 -> if passes > 60 {
                    stage = 2
                    vktape.draw(15, 140, "8BG.WAV again")
                    mode = 2
                    r = vkx.play("8BG")
                    log2("ASTOP ", r, lsw(vkx.elapsed_jiffies()))
                    passes = 0
                }
            2 -> if passes > 60 {
                    stage = 3
                    mode = 3
                    ctl_calls = 0
                    r = vkx.play("BAB256")
                    log2("VIDEO ", r, lsw(vkx.end_frame))
                    log2("VCTRL ", 0, ctl_calls)
                    vr.WPutString("Back from the video.", 60, 100)
                    passes = 0
                }
            3 -> if passes > 60 {
                    stage = 4
                    vr.LogText("VKX BACK OK")
                    vr.LogText("VKX TEST DONE")
                }
        }
    }

    sub quit() {
        sys.exit(0)
    }
}
