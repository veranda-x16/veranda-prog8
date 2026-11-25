; Regression test: Veranda calls a Prog8 program back on every path an
; application uses. Logs (make test checks the last):
;   CB START, CB TICK x3 + CB PROCESS OK (a process: InitProcesses' table,
;   which must be @nosplit), CB APPMAIN OK (vr.appMain), CB KEY OK
;   (vr.keyVector: a key put in the KERNAL's buffer), CB ABOUT OK (a menu
;   routine), CB QUIT then CALLBACKS PASS (sys.exit: back to the desktop).

%import vr
%import vrkit
%import conv
%zeropage basicsafe
main {
    ubyte[vrkit.MENU_HDR + 1 * vrkit.MENU_ITEM] bar
    ubyte[vrkit.MENU_HDR + 2 * vrkit.MENU_ITEM] m
    uword passes
    ubyte ticks
    uword[2] @nosplit procs
    extsub $FEC3 = kbdbuf_put(ubyte key @A) clobbers(X)
    sub start() {
        vrkit.menu(m, 14, 42, 0, 70, vr.VERTICAL)
        vrkit.item("about", vr.MENU_ACTION, &about)
        vrkit.item("quit", vr.MENU_ACTION, &quit)
        vrkit.menu(bar, 0, 14, 0, 72, vr.HORIZONTAL)
        vrkit.item("Test", vr.SUB_MENU, &m)
        vr.DoMenu(&bar, 0)
        vr.appMain = &tick
        vr.keyVector = &key
        procs[0] = &every10
        procs[1] = 10
        vr.InitProcesses(&procs, 1)
        vr.RestartProcess(0)
        void sys.start_flags()
        vr.LogText("CB START")
    }
    sub every10() {
        vr.LogText("CB TICK")
        ticks++
        if ticks == 3 {
            vr.BlockProcess(0)
            vr.LogText("CB PROCESS OK")
        }
    }
    sub tick() {
        passes++
        if passes >= 200 and ticks >= 3 and passes < 60000 {
            passes = 60000
            vr.LogText("CB APPMAIN OK")
            kbdbuf_put('q')
        }
    }
    sub key() {
        vr.LogText("CB KEY OK")
        if vr.keyData == 'q' {
            about()
            quit()
        }
    }
    sub about() {
        vr.LogText("CB ABOUT OK")
    }
    sub quit() {
        vr.LogText("CB QUIT")
        vr.LogText("CALLBACKS PASS")
        sys.exit(0)
    }
}
