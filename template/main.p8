; A Veranda application in Prog8: a window, a menu bar, about and quit.
;
; Build with the Makefile (make, make run, make test). main.start sets the
; program up and returns; from then on Veranda's main loop runs it through
; the menu's routines and the vectors (vr.appMain, vr.keyVector ...).

%import vr
%import vrkit
%zeropage basicsafe

main {
    ; the menu tables (vrkit.menu / vrkit.item fill them in)
    ubyte[vrkit.MENU_HDR + 1 * vrkit.MENU_ITEM] bar
    ubyte[vrkit.MENU_HDR + 2 * vrkit.MENU_ITEM] app_menu

    const uword WIN_L = 40
    const uword WIN_T = 40
    const uword WIN_R = 599
    const uword WIN_B = 439

    sub start() {
        draw_window()

        vrkit.menu(app_menu, 14, 14 + 2 * 14, 0, 70, vr.VERTICAL | vr.UN_CONSTRAINED)
        vrkit.item("about", vr.MENU_ACTION, &about)
        vrkit.item("quit", vr.MENU_ACTION, &quit)

        vrkit.menu(bar, 0, 14, 0, 72, vr.HORIZONTAL | vr.UN_CONSTRAINED)
        vrkit.item("Template", vr.SUB_MENU, &app_menu)

        vr.DoMenu(&bar, 0)
        vr.keyVector = &key
        vr.LogText("PROG8 TEMPLATE RUNNING")
        ; return: Veranda's main loop takes over
    }

    sub draw_window() {
        vr.SetPattern(2)                                ; the desk: a grey
        vr.WRectangle(0, 16, 639, 479)
        vr.SetPattern(0)                                ; the window: paper
        vr.WRectangle(WIN_L, WIN_T, WIN_R, WIN_B)
        vr.WFrameRectangle($ff, WIN_L, WIN_T, WIN_R, WIN_B)
        vr.WHorizontalLine($ff, WIN_L, WIN_R, WIN_T + 18)   ; under the title
        uword title_w = vrkit.text_width("Prog8 on Veranda")
        vr.WPutString("Prog8 on Veranda", (WIN_L + WIN_R - title_w) / 2, WIN_T + 13)
        vr.WPutString("A Veranda application written in Prog8.", WIN_L + 16, WIN_T + 50)
        vr.WPutString("Try the menu, or press Q to quit.", WIN_L + 16, WIN_T + 70)
    }

    sub about() {
        vr.GotoFirstMenu()                              ; close the open sub menu
        vr.WPutString("Built with Prog8 12.3.5 for Veranda.", WIN_L + 16, WIN_T + 110)
    }

    sub quit() {
        sys.exit(0)                                     ; back to the desktop
    }

    sub key() {
        if vr.keyData == 'q' or vr.keyData == 'Q'
            quit()
    }
}
