%option ignore_unused

; vrkit: small helpers for Prog8 programs on Veranda, over the raw API in vr.p8.
;
; Word arrays handed to Veranda (process tables, icon tables ...) must be
; declared @nosplit: Prog8 splits uword arrays into low and high bytes otherwise.
;
; Menus. A Veranda menu is a table in GEOS's layout: a 7-byte header (top,
; bottom: bytes; left, right: words; flags: the orientation, the pointer
; constraint and the item count) then 5 bytes an item (the text's address,
; the type, the routine's or the sub menu's address). Prog8's arrays can't
; mix bytes and words, so the tables are built at run time into a buffer:
;
;     ubyte[vrkit.MENU_HDR + 2 * vrkit.MENU_ITEM] file_menu
;     vrkit.menu(file_menu, 14, 14 + 2 * 14, 0, 70, vr.VERTICAL | vr.UN_CONSTRAINED)
;     vrkit.item("about", vr.MENU_ACTION, &about)
;     vrkit.item("quit", vr.MENU_ACTION, &quit)
;
; vrkit.item adds 1 to the count in the flags byte as it goes. A routine is
; a plain Prog8 sub without parameters; Veranda calls it from its main
; loop, so it may call anything. After an action the menu stays open until
; the routine calls vr.GotoFirstMenu(), vr.ReDoMenu() or vr.DoPreviousMenu().

vrkit {
    const ubyte MENU_HDR  = 7
    const ubyte MENU_ITEM = 5

    uword @shared cur_menu        ; the table vrkit.item adds to
    uword @shared next_item

    sub menu(uword table, ubyte top, ubyte bottom, uword left, uword right, ubyte flags) {
        ; start a menu table (flags: vr.HORIZONTAL or vr.VERTICAL, | vr.UN_CONSTRAINED or
        ; vr.CONSTRAINED ...; the count is added by vrkit.item)
        cur_menu = table
        @(table) = top
        @(table + 1) = bottom
        pokew(table + 2, left)
        pokew(table + 4, right)
        @(table + 6) = flags & %11100000
        next_item = table + MENU_HDR
    }

    sub item(str text, ubyte type, uword target) {
        ; add an item: type vr.MENU_ACTION (target: a sub), vr.SUB_MENU (target:
        ; another table) or vr.DYN_SUB_MENU (target: a sub that leaves a table in r0)
        pokew(next_item, text)
        @(next_item + 2) = type
        pokew(next_item + 3, target)
        next_item += MENU_ITEM
        @(cur_menu + 6) ++
    }

    ; Text width in the current font, for sizing menus and centring titles.
    sub text_width(str text) -> uword {
        uword w = 0
        ubyte i = 0
        while text[i] != 0 {
            w += vr.GetCharWidth(text[i])
            i++
        }
        return w
    }
}
