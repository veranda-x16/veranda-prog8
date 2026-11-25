; vrlook: Veranda's look for Prog8 programs - the colour theme and a
; window's chrome, ported from Veranda's SDK (sdk/lib/theme.c, themedraw.c,
; vrwin.c: MIT licence, Copyright 2026 Marcin Spoczynski), which Prog8 can't
; link (it is cc65's library).
;
;   vrlook.theme_load()        the theme from the running system (SysPrefs)
;   vrlook.theme_palette()     Veranda Look 2's 16 palette entries (light or dark)
;   vrlook.theme_menus()       the menu bar and menus in the Veranda look (before DoMenu)
;   vrlook.rect(x, w, y, h, c) ColorRect, but nothing for 0 when no colour map is shown
;   vrlook.win(...)            a window: title band, toolbar, status bar, frame, shadow
;
; The colours are palette entries 0-15 of Look 2 (the constants below); the
; theme's own are vrlook.accent (title bands), desk (behind windows) and
; hilite (selections, an open menu).

%import vr

vrlook {
    %option ignore_unused

    ; Look 2's palette entries (theme.h)
    const ubyte PAPER   = 0
    const ubyte INK     = 1
    const ubyte CHROME  = 2
    const ubyte SIDEBAR = 3
    const ubyte SELECT  = 4
    const ubyte TITLE   = 5
    const ubyte YELLOW  = 6
    const ubyte RED     = 7
    const ubyte GREEN   = 8
    const ubyte PURPLE  = 9
    const ubyte ORANGE  = 10
    const ubyte CYAN    = 11
    const ubyte SKY     = 12
    const ubyte SKY2    = 13
    const ubyte SAGE    = 14
    const ubyte DUSK    = 15

    ; the theme (theme_load)
    ubyte accent
    ubyte desk
    ubyte hilite
    ubyte preset
    bool  dark
    uword paper
    uword ink
    bool  look2                         ; theme_palette was called: entries 2-15 are Look 2's

    uword[16] @nosplit light = [$0FFF, $0223, $0DDE, $0EEF, $09CF, $0ACE, $0FD5, $0F87,
                                $08D9, $0B9F, $0FA5, $06CE, $036A, $08BE, $07A8, $0DAC]
    uword[16] @nosplit darkpal = [$0334, $0EEF, $0223, $0223, $0357, $0346, $0A82, $0A44,
                                  $0385, $0649, $0A62, $0278, $0124, $0247, $0343, $0535]
    ; the presets: accent, desk, hilite (Veranda, Classic, Graphite, Mint, -, Sunroom)
    ubyte[18] presets = [TITLE, SKY2, SELECT,  0, 0, 0,  CHROME, SIDEBAR, CHROME,
                         GREEN, 0, GREEN,  0, 0, 0,  SIDEBAR, SAGE, TITLE]
    ; a custom theme saved before Look 2: the old UI palette's entries to Look 2's
    ubyte[16] old2 = [0, 0, 0, CYAN, 0, 0, 0, YELLOW, ORANGE, 0, RED, 0, CHROME, GREEN, TITLE, CHROME]

    ubyte[16] prefs

    sub theme_load() {
        void vr.SysPrefs(vr.PREFS_GET, &prefs)
        paper = mkword(prefs[1], prefs[0])
        ink = mkword(prefs[3], prefs[2])
        dark = (prefs[14] & 1) != 0
        preset = prefs[13] & 7
        if prefs[13] & $80 == 0 {
            preset = 5                      ; no theme saved: Sunroom
            from_preset()
        } else if prefs[14] & $80 != 0 {
            accent = prefs[10] & 15
            desk = prefs[11] & 15
            hilite = prefs[12] & 15
        } else if preset < 4 {
            from_preset()
        } else {
            preset = 4
            accent = old2[prefs[10] & 15]
            desk = old2[prefs[11] & 15]
            hilite = old2[prefs[12] & 15]
        }
    }

    sub from_preset() {
        ubyte p = preset
        if p > 5
            p = 0
        accent = presets[p * 3]
        desk = presets[p * 3 + 1]
        hilite = presets[p * 3 + 2]
    }

    uword pal_to = 0                    ; not 0: theme_palette writes here (32 bytes), not to VERA

    sub theme_palette() {
        ; palette entries 0-15: 0 and 1 the settings' paper and ink (light), the rest Look 2's.
        ; With pal_to set they go to memory instead (a palette being faded in: vkx's redraw)
        look2 = true
        cx16.VERA_CTRL = 0
        cx16.VERA_ADDR_L = 0
        cx16.VERA_ADDR_M = $FA
        cx16.VERA_ADDR_H = $11
        ubyte i
        uword v
        for i in 0 to 15 {
            if dark
                v = darkpal[i]
            else if i == 0
                v = paper
            else if i == 1
                v = ink
            else
                v = light[i]
            if pal_to != 0 {
                pokew(pal_to + (i as uword) * 2, v)
            } else {
                cx16.VERA_DATA0 = lsb(v)
                cx16.VERA_DATA0 = msb(v)
            }
        }
    }

    sub map_on() -> bool {
        ; the colour map is shown (VERA's layer 1 on)
        cx16.VERA_CTRL = 0
        return (cx16.VERA_DC_VIDEO & $20) != 0
    }

    sub rect(ubyte x, ubyte w, ubyte y, ubyte h, ubyte c) {
        if c != 0 or map_on()
            vr.ColorRect(x, w, y, h, c)
    }

    sub theme_menus() {
        ; the menu bar in the Veranda look, menus and dialog boxes in the UI font
        vr.uiLook = vr.LOOK_BAR
        if look2
            vr.uiLook |= hilite
        vr.uiFont = vr.FONT_UI
    }

    ; ---------------------------------------------------------------- text

    ubyte[72] sb                        ; a string for the kernel (below $A000)

    sub strw(str s) -> uword {
        ; s's width in the current font and style
        uword w = 0
        ubyte b = 0
        if vr.currentMode & vr.SET_BOLD != 0
            b = 1
        ubyte i = 0
        while s[i] != 0 {
            w += vr.GetCharWidth(s[i]) + b
            i++
        }
        return w
    }

    sub fit(str s, uword w) -> uword {
        ; s into sb, cut to w pixels ("..." at the end if it was cut); its width
        ubyte b = 0
        if vr.currentMode & vr.SET_BOLD != 0
            b = 1
        ubyte i = 0
        uword x = 0
        uword dots = 3 * (vr.GetCharWidth('.') + b)
        while s[i] != 0 and i < 70 {
            sb[i] = s[i]
            x += vr.GetCharWidth(s[i]) + b
            i++
        }
        sb[i] = 0
        if x <= w
            return x
        while i != 0 and x + dots > w {
            i--
            x -= vr.GetCharWidth(sb[i]) + b
        }
        sb[i] = '.'
        sb[i + 1] = '.'
        sb[i + 2] = '.'
        sb[i + 3] = 0
        return x + dots
    }

    sub clear(uword l, uword t, uword r, uword b) {
        vr.SetPattern(0)
        vr.WRectangle(l, t, r, b)
    }

    sub field_text(str s, uword x, uword y, uword w, bool bold) {
        ; s at (x, baseline y), cut to w pixels, its area cleared first
        vr.currentMode = 0
        if bold
            vr.currentMode = vr.SET_BOLD
        clear(x, y - 7, x + w - 1, y + 2)
        void fit(s, w)
        vr.WPutString(&sb, x, y)
        vr.currentMode = 0
    }

    ; ---------------------------------------------------------------- a window (vrwin.c)

    const ubyte VW_CLOSE  = 1           ; a close glyph in the title band
    const ubyte VW_FRAME  = 2           ; a frame round the window
    const ubyte VW_SHADOW = 4           ; a shadow right and below
    const ubyte VW_BACK   = 8           ; not in front: its title band chrome, its title plain

    const ubyte VW_OUT    = 0           ; win_hit's answers
    const ubyte VW_TITLE  = 1
    const ubyte VW_XCLOSE = 2
    const ubyte VW_TOOL   = 3
    const ubyte VW_BODY   = 4
    const ubyte VW_STATUS = 5

    ; the window: cards (x, y, w, h), toolbar and status bar card rows, flags
    ubyte wx
    ubyte wy
    ubyte ww
    ubyte wh
    ubyte wtool
    ubyte wstatus
    ubyte wflags
    uword wl
    uword wr
    uword wt
    uword wb
    ubyte wf

    sub win_set(ubyte x, ubyte y, ubyte w, ubyte h, ubyte tool, ubyte status, ubyte flags) {
        wx = x
        wy = y
        ww = w
        wh = h
        wtool = tool
        wstatus = status
        wflags = flags
        wf = 0
        if flags & VW_FRAME != 0
            wf = 1
        wl = (x as uword) << 3
        wr = wl + ((w as uword) << 3) - 1
        wt = (y as uword) << 3
        wb = wt + ((h as uword) << 3) - 1
    }

    sub band(uword y0, uword y1) {
        vr.SetPattern(0)
        vr.WRectangle(wl + wf, y0, wr - wf, y1)
    }

    sub win_title(str title) {
        bool front = wflags & VW_BACK == 0
        band(wt + wf, wt + 14)
        vr.WHorizontalLine($ff, wl, wr, wt + 15)
        if look2 {
            ubyte c = CHROME
            if front {
                c = accent
                if c == 0
                    c = TITLE
            }
            rect(wx, ww, wy, 2, c)
        }
        if wflags & VW_CLOSE != 0 {
            vr.WFrameRectangle($ff, wr - 17, wt + 3, wr - 7, wt + 13)
            vr.WDrawLine(vr.DRAW_INK, wr - 15, wt + 5, wr - 9, wt + 11)
            vr.WDrawLine(vr.DRAW_INK, wr - 9, wt + 5, wr - 15, wt + 11)
        }
        void vr.UseFont(vr.FONT_UI)
        vr.currentMode = 0
        if front
            vr.currentMode = vr.SET_BOLD
        uword n = fit(title, wr - wl - 48)
        vr.WPutString(&sb, (wl + wr - n) >> 1, wt + 2 + vr.baselineOffset)
        vr.currentMode = 0
        vr.UseSystemFont()
    }

    sub win_status(str left, str right) {
        ; the status bar's texts (either may be 0)
        uword y = wb - ((wstatus as uword) << 3) + 1
        uword n = 0
        band(y + 1, wb - wf)
        void vr.UseFont(vr.FONT_UI)
        vr.currentMode = 0
        if right != 0 {
            n = fit(right, wr - wl - 16)
            vr.WPutString(&sb, wr - 8 - n, y + 2 + vr.baselineOffset)
            n += 16
        }
        if left != 0 {
            void fit(left, wr - wl - 12 - n)
            vr.WPutString(&sb, wl + 6, y + 2 + vr.baselineOffset)
        }
        vr.UseSystemFont()
    }

    sub win(str title) {
        ; the whole window (win_set first): bands cleared, their colours, lines, title
        band(wt, wb)
        if look2
            rect(wx, ww, wy, wh, 0)
        if wtool != 0 {
            vr.WHorizontalLine($ff, wl, wr, wt + (((wtool + 2) as uword) << 3) - 1)
            if look2
                rect(wx, ww, wy + 2, wtool, CHROME)
        }
        if wstatus != 0 {
            vr.WHorizontalLine($ff, wl, wr, wb - ((wstatus as uword) << 3) + 1)
            if look2
                rect(wx, ww, wy + wh - wstatus, wstatus, CHROME)
        }
        if wflags & VW_FRAME != 0
            vr.WFrameRectangle($ff, wl, wt, wr, wb)
        if wflags & VW_SHADOW != 0 and not dark {
            vr.SetPattern(2)
            vr.WRectangle(wr + 1, wt + 3, wr + 3, wb + 3)
            vr.WRectangle(wl + 3, wb + 1, wr + 3, wb + 3)
        }
        win_title(title)
    }

    sub win_hit(uword x, uword y) -> ubyte {
        if x < wl or x > wr or y < wt or y > wb
            return VW_OUT
        ubyte cx = lsb((x - wl) >> 3)
        ubyte cy = lsb((y - wt) >> 3)
        if cy < 2 {
            if wflags & VW_CLOSE != 0 and cx >= ww - 3
                return VW_XCLOSE
            return VW_TITLE
        }
        if cy < 2 + wtool
            return VW_TOOL
        if cy >= wh - wstatus
            return VW_STATUS
        return VW_BODY
    }

    ; ---------------------------------------------------------------- the menu bar's items

    sub bar_end(uword names, ubyte n) -> uword {
        ; where the kernel ends the bar's first n items (the SDK's vr_bar_end): the
        ; mark (24 pixels) and item 0 bold, 6 pixels each side, each end on a card;
        ; names: a table of string addresses (@nosplit)
        uword e = 0
        ubyte i
        if n == 0
            return 0
        void vr.UseFont(vr.FONT_UI)
        for i in 0 to n - 1 {
            uword p = peekw(names + i * 2)
            if i == 0
                e += 24 + 6
            else
                e += 6 + 6
            while @(p) != 0 {
                e += vr.GetCharWidth(@(p))
                if i == 0
                    e++
                p++
            }
            e = (e + 7) & $FFF8
        }
        vr.UseSystemFont()
        return e
    }

    sub text_w_ui(str s) -> uword {
        ; s's width in the UI font (menus' widths)
        void vr.UseFont(vr.FONT_UI)
        uword w = 0
        ubyte i = 0
        while s[i] != 0 {
            w += vr.GetCharWidth(s[i])
            i++
        }
        vr.UseSystemFont()
        return w
    }
}
