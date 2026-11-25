#!/usr/bin/env python3
"""mkp8api.py - make Prog8's Veranda API module from Veranda's API table.

    python3 mkp8api.py path/to/veranda/api/veranda.api out/vr.p8

Reads api/veranda.api (the single source Veranda itself generates its
jump table, veranda.inc and veranda.h from) and writes one Prog8 module
with one block, `vr`:

  calls      every kernel call at its jump table address.
             - all inputs in a, x, y, carry or whole r0-r15 words:
               an extsub with typed parameters, e.g.
                   vr.WPutString(text, x, y)
             - inputs or outputs in a register's high byte (r2H ...):
               a raw extsub `vr.k_NAME` and a Prog8 sub `vr.NAME` that
               loads the registers and calls it (unused subs cost nothing:
               Prog8 removes them)
             - inline parameters, or the N flag as an input: the raw
               extsub only, named as the call (set the registers yourself)
  vars       Veranda's system variables as memory-mapped variables
             (&ubyte, &uword, &ubyte[n]); r0-r15 are Prog8's cx16.r0-r15
  consts     every constant
  paths      the card's folders as strings

Every call is declared clobbers(A,X,Y) (less its return registers): the
kernel's calls follow GEOS and keep no register. r0-r15 are never kept
either (the API's rule: "r0-r15 are not restored, as after any call").
"""

import sys

REGS = ['r%d' % i for i in range(16)]
TYPES = {'u8': 'ubyte', 'i8': 'byte', 'u16': 'uword', 'i16': 'word', 'ptr': 'uword', 'flag': 'bool'}
# Prog8 words that can't be parameter names
RESERVED = set('''and or not xor to downto step in if else return repeat for while do until
break continue when sub asmsub extsub inline true false byte ubyte word uword bool str float long
const void goto unroll defer alias struct on call pointer if_cs if_cc if_eq if_ne if_z if_nz
if_pl if_mi if_vs if_vc if_neg if_pos as sizeof offsetof memory
abs sgn sqrt min max clamp len lsb msb lsw msw mkword mklong peek peekw peekf peekl poke pokew pokef pokel
rol ror rol2 ror2 swap setlsb setmsb callfar callfar2 call rsave rrestore divmod bankof'''.split())
MODULE_NAMES = set()   # the module's own variables and constants: parameters must not shadow them

errors = []


def err(msg):
    errors.append(msg)


def num(s):
    s = s.strip()
    neg = s.startswith('-')
    if neg:
        s = s[1:]
    v = int(s[1:], 16) if s.startswith('$') else int(s)
    return -v if neg else v


def parse_args(field):
    field = field.strip()
    if field in ('-', ''):
        return []
    if field == 'inline':
        return 'inline'
    out = []
    for tok in field.split():
        reg, name, typ = tok.split(':')
        out.append((reg, name, typ))
    return out


def parse(path):
    api = {'calls': [], 'vars': [], 'consts': [], 'paths': []}
    for line in open(path, encoding='utf-8'):
        line = line.split('#', 1)[0].rstrip()
        if not line.strip():
            continue
        kw, rest = line.split(None, 1)
        f = [x.strip() for x in rest.split('|')]
        if kw == 'call':
            name, kind, slot, fin, fout, desc = f
            api['calls'].append({'name': name, 'kind': kind,
                                 'slot': None if slot == '-' else num(slot),
                                 'in': parse_args(fin), 'out': parse_args(fout), 'desc': desc})
        elif kw == 'var':
            name, addr, size, desc = f
            api['vars'].append((name, num(addr), num(size), desc))
        elif kw == 'const':
            name, value, desc = f
            api['consts'].append((name, num(value), desc))
        elif kw == 'path':
            name, value, desc = f
            api['paths'].append((name, value, desc))
        elif kw == 'area':
            pass
        else:
            err('unknown line kind %s' % kw)
    return api


def layout(api):
    """The jump table addresses, exactly as Veranda's tools/apigen.py lays them out."""
    c = dict((n, v) for n, v, _ in api['consts'])
    cbase, nbase = c['CLASSIC_BASE'], c['NEW_BASE']
    nslot = 0
    for e in api['calls']:
        if e['kind'] in ('classic', 'drop'):
            e['addr'] = cbase + e['slot'] - 0xC100
        else:
            e['addr'] = nbase + 3 * nslot
            nslot += 1


def pname(n):
    return n + '_' if (n in RESERVED or n in MODULE_NAMES) else n


def regname(reg):
    """Prog8's register name for a whole register, or None for a byte half."""
    if reg in ('a', 'x', 'y'):
        return reg.upper()
    if reg == 'c':
        return 'Pc'
    if reg in REGS:
        return 'R' + reg[1:]
    return None


def is_low_half(reg):
    return reg[-1:] == 'L' and reg[:-1] in REGS


def is_high_half(reg):
    return reg[-1:] == 'H' and reg[:-1] in REGS


def short(desc, n=100):
    d = desc.replace('[noc]', '').replace('[noreturn]', '').strip()
    return d if len(d) <= n else d[:n - 3].rstrip() + '...'


def clobbers(outs):
    used = set()
    for reg, _, _ in outs:
        if reg in ('a', 'x', 'y'):
            used.add(reg.upper())
    left = [r for r in ('A', 'X', 'Y') if r not in used]
    return 'clobbers(%s)' % ','.join(left) if left else ''


def p8_param(reg, name, typ):
    t = TYPES[typ]
    if reg == 'c':
        t = 'bool'
    if is_low_half(reg):
        return '%s %s @R%s' % (t, pname(name), reg[1:-1])
    return '%s %s @%s' % (t, pname(name), regname(reg))


def p8_return(reg, typ):
    t = TYPES[typ]
    if reg == 'c':
        return 'bool @Pc'
    return '%s @%s' % (t, regname(reg))


def gen(api, src):
    o = []
    o.append('; Veranda API for Prog8 - generated by tools/mkp8api.py from %s.' % src)
    o.append('; Do not edit: run mkp8api.py again. Every call, variable and constant of')
    o.append("; Veranda's api/veranda.api (docs/API.md explains them).")
    o.append('')
    o.append('vr {')
    o.append('    %option ignore_unused')
    o.append('')

    # ------------------------------------------------------------ constants
    o.append('    ; ---------------------------------------------------------------- constants')
    for name, v, desc in api['consts']:
        if v < 0:
            t = 'byte' if v >= -128 else 'word'
        else:
            t = 'ubyte' if v <= 255 else ('uword' if v <= 65535 else 'long')
        o.append('    const %-5s %-16s = %-8s ; %s' % (t, name, ('$%X' % v) if v >= 0 else str(v), short(desc, 70)))
    o.append('')

    # ------------------------------------------------------------ paths
    o.append("    ; ---------------------------------------------------------------- the card's folders")
    for name, value, desc in api['paths']:
        o.append('    str %-14s = "%s"' % (name, value))
    o.append('')

    # ------------------------------------------------------------ variables
    o.append("    ; ---------------------------------------------------------------- system variables")
    o.append('    ; (r0-r15 are cx16.r0-cx16.r15)')
    for name, addr, size, desc in api['vars']:
        if name in REGS:
            continue
        if size == 1:
            decl = '&ubyte'
        elif size == 2:
            decl = '&uword'
        elif size <= 256:
            decl = '&ubyte[%d]' % size
        else:   # Prog8 arrays stop at 256 bytes: its address as a constant
            o.append('    const uword %-16s = $%04X ; (%d bytes) %s' % (name, addr, size, short(desc, 60)))
            continue
        o.append('    %-11s %-16s = $%04X ; %s' % (decl, name, addr, short(desc, 70)))
    o.append('')

    # ------------------------------------------------------------ calls
    o.append('    ; ---------------------------------------------------------------- calls')
    for e in api['calls']:
        name, addr, fin, fout = e['name'], e['addr'], e['in'], e['out']
        desc = short(e['desc'])
        if e['kind'] == 'drop':
            o.append('    ; %s ($%04X): a GEOS call Veranda does not implement (x = UNSUPPORTED)' % (name, addr))
            continue
        raw_only = fin == 'inline' or any(r == 'n' for r, _, _ in fin)
        halves = (not raw_only) and (any(is_high_half(r) for r, _, _ in fin)
                                    or any(is_low_half(r) or is_high_half(r) for r, _, _ in fout))
        if raw_only:
            why = 'inline parameters' if fin == 'inline' else 'the N flag as an input'
            o.append('    ; %s: %s (%s: set the registers, then call)' % (name, desc, why))
            o.append('    extsub $%04X = %s() clobbers(A,X,Y)' % (addr, name))
            continue
        if not halves:
            params = ', '.join(p8_param(*a) for a in fin)
            rets = ', '.join(p8_return(r, t) for r, _, t in fout)
            cl = clobbers(fout)
            line = '    extsub $%04X = %s(%s)' % (addr, name, params)
            if cl:
                line += ' ' + cl
            if rets:
                line += ' -> ' + rets
            o.append('    ; %s' % desc)
            o.append(line)
            continue
        # a raw extsub and a sub that sets the byte halves
        rets_raw = [(r, n, t) for r, n, t in fout if regname(r)]
        cl = clobbers(rets_raw)
        line = '    extsub $%04X = k_%s()' % (addr, name)
        if cl:
            line += ' ' + cl
        if rets_raw:
            line += ' -> ' + ', '.join(p8_return(r, t) for r, _, t in rets_raw)
        o.append('    ; %s' % desc)
        o.append(line)
        params = ', '.join('%s %s' % (TYPES[t] if r != 'c' else 'bool', pname(n)) for r, n, t in fin)
        ret_t = ''
        if fout:
            r0, _, t0 = fout[0]
            ret_t = ' -> ' + ('bool' if r0 == 'c' else TYPES[t0])
        o.append('    sub %s(%s)%s {' % (name, params, ret_t))
        for r, n, t in fin:
            if r in ('a', 'x', 'y', 'c'):
                continue
            signed = t in ('i8', 'i16')
            reg = r if not signed else (r + 's' if r in REGS else r[:-1] + 's' + r[-1])
            o.append('        cx16.%s = %s' % (reg, pname(n)))
        # a, x, y and carry are loaded in asm right before the jsr
        o.extend(sub_body(name, fin, fout))
        o.append('    }')
    o.append('}')
    return '\n'.join(o) + '\n'


def sub_body(name, fin, fout):
    """The call and the return of a wrapper sub (the halves are set already)."""
    b = []
    reg_in = [(r, n) for r, n, t in fin if r in ('a', 'x', 'y', 'c')]
    # the register inputs: load them in asm right before the jsr
    loads = []
    for r, n in reg_in:
        v = 'p8v_' + pname(n)
        if r == 'a':
            loads.append('lda  %s' % v)
        elif r == 'x':
            loads.append('ldx  %s' % v)
        elif r == 'y':
            loads.append('ldy  %s' % v)
    carry = [n for r, n in reg_in if r == 'c']
    b.append('        %asm {{')
    if carry:
        b.append('            lda  p8v_%s' % pname(carry[0]))
        b.append('            cmp  #1             ; carry = the flag')
    for l in loads:
        b.append('            ' + l)
    b.append('            jsr  p8s_k_%s' % name)
    if fout:
        r0, _, t0 = fout[0]
        if r0 == 'a':
            b.append('            sta  p8v_result')
        elif r0 == 'x':
            b.append('            stx  p8v_result')
        elif r0 == 'y':
            b.append('            sty  p8v_result')
        elif r0 == 'c':
            b.append('            lda  #0')
            b.append('            rol  a')
            b.append('            sta  p8v_result')
    b.append('        }}')
    if fout:
        r0, _, t0 = fout[0]
        if r0 in ('a', 'x', 'y', 'c'):
            b.insert(0, '        %s result' % ('bool' if r0 == 'c' else TYPES[t0]))
            b.append('        return result')
        else:
            b.append('        return cx16.%s' % r0)
    return b


def main():
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    api = parse(sys.argv[1])
    layout(api)
    MODULE_NAMES.update(n for n, _, _, _ in api['vars'])
    MODULE_NAMES.update(n for n, _, _ in api['consts'])
    MODULE_NAMES.update(n for n, _, _ in api['paths'])
    if errors:
        for e in errors:
            print('mkp8api:', e, file=sys.stderr)
        sys.exit(1)
    text = gen(api, 'api/veranda.api')
    with open(sys.argv[2], 'w', encoding='utf-8') as f:
        f.write(text)
    n = sum(1 for e in api['calls'] if e['kind'] != 'drop')
    print('mkp8api: %d calls, %d variables, %d constants, %d paths -> %s'
          % (n, len(api['vars']) - 16, len(api['consts']), len(api['paths']), sys.argv[2]))


if __name__ == '__main__':
    main()
