#!/usr/bin/env python3
"""mkdisc.py: the audio CD for vktape's disc look.

  mkdisc.py DISC.REC [--pal discpal.p8] [--preview disc.png]

writes
  DISC.REC            a banked overlay record (load it with LoadOverlay):
                        $A000  2048 bytes  the disc: 64 x 64, 4 bpp (VERA
                                           sprite format, the left pixel in
                                           the high nibble; 0 transparent)
                        $A800   512 bytes  the same disc in 1 bpp (8 bytes a
                                           line, the left pixel in bit 7, 1
                                           ink): the deck while nothing plays
  --pal               block discpal (lib/discpal.p8 holds a copy): the 16 colours (VERA's palette format,
                      2 bytes each) and the cycle (entries CYC0..CYC0+CYCN-1
                      of the 16, the rainbow sheen rotated while it plays)

The data surface's pixels take one of the CYCN cycle entries by angle (two
rounds a turn, as a real disc shows two opposite reflections, with a slight
twist outwards); rotating those palette entries turns the sheen - a few
palette writes a step instead of drawing.
"""
import math
import os
import sys

N = 64
C = (N - 1) / 2.0

TRANS, EDGE, RIM, HUB, MIRROR, WHITE = 0, 1, 2, 3, 14, 15
CYC0, CYCN = 4, 10

# $RGB, 4 bits each
COLOURS = [
    0x000,  # 0 transparent
    0x223,  # 1 the edges
    0xCCD,  # 2 the outer rim
    0x99A,  # 3 the clear hub
    # 4-13: the sheen, rotated while it plays (silver, a rainbow, silver)
    0x99A, 0xAAB, 0xCCD, 0xEEF, 0xFCE, 0xFE9, 0xAFC, 0x9DF, 0xCBF, 0xAAB,
    0xDDE,  # 14 the mirror band by the hub
    0xFFF,  # 15 white
]


def index_at(x, y):
    dx, dy = x + 0.5 - N / 2, y + 0.5 - N / 2
    r = math.hypot(dx, dy)
    if r > 31.3:
        return TRANS
    if r > 30.4:
        return EDGE
    if r > 29.0:
        return RIM
    if r > 11.2:
        a = math.degrees(math.atan2(dy, dx)) % 360.0
        k = int((a * 2 + r * 4) / 36.0) % CYCN
        return CYC0 + k
    if r > 10.2:
        return EDGE
    if r > 8.6:
        return MIRROR
    if r > 5.6:
        return HUB
    if r > 4.4:
        return EDGE
    return TRANS


def ink_at(x, y):
    # the 1 bpp disc: its edges, and a few sheen lines
    i = index_at(x, y)
    if i == EDGE:
        return 1
    if i in (CYC0 + 3,):            # a thin band of the sheen, dotted
        return (x + y) & 1
    return 0


def main():
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("rec")
    ap.add_argument("--pal")
    ap.add_argument("--preview")
    args = ap.parse_args()
    d = os.path.dirname(args.rec)
    if d:
        os.makedirs(d, exist_ok=True)
    pix = [[index_at(x, y) for x in range(N)] for y in range(N)]
    rec = bytearray()
    for y in range(N):
        for x in range(0, N, 2):
            rec.append((pix[y][x] << 4) | pix[y][x + 1])
    for y in range(N):
        for xb in range(N // 8):
            b = 0
            for k in range(8):
                b = (b << 1) | ink_at(xb * 8 + k, y)
            rec.append(b)
    assert len(rec) == 2560
    with open(args.rec, "wb") as f:
        f.write(rec)

    pal = []
    for c in COLOURS:
        r, g, b = (c >> 8) & 15, (c >> 4) & 15, c & 15
        pal += [(g << 4) | b, r]
    if args.pal:
      with open(args.pal, "w") as f:
        f.write("; made by tools/mkdisc.py: the disc's 16 colours (VERA's format)\n")
        f.write("discpal {\n    %option ignore_unused\n")
        f.write("    const ubyte CYC0 = %d\n    const ubyte CYCN = %d\n" % (CYC0, CYCN))
        f.write("    ubyte[32] colours = [%s]\n" % ", ".join("$%02X" % v for v in pal))
        f.write("}\n")

    if args.preview:
        from PIL import Image
        im = Image.new("RGB", (N * 2 + 8, N), (255, 255, 255))
        for y in range(N):
            for x in range(N):
                i = pix[y][x]
                if i:
                    c = COLOURS[i]
                    im.putpixel((x, y), (((c >> 8) & 15) * 17, ((c >> 4) & 15) * 17, (c & 15) * 17))
                if ink_at(x, y):
                    im.putpixel((N + 8 + x, y), (0, 0, 0))
        im.resize((im.width * 4, im.height * 4), Image.NEAREST).save(args.preview)


if __name__ == "__main__":
    main()
