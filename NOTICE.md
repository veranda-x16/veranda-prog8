# Credits and licences

- **Veranda** (github.com/veranda-x16/veranda), MIT licence, Copyright 2026
  Marcin Spoczynski: `lib/vr.p8` is generated from its `api/veranda.api`;
  `lib/vrlook.p8` ports its SDK's `theme.c`, `themedraw.c` and `vrwin.c`.
- **Veranda MOD Player** (github.com/veranda-x16/mod-player), MIT licence:
  `apps/vidplayer` ports its window's layout, look and pictures
  (`examples/veranda/vmp_ui.c`, `vmp_pat.c`, `vmp_pics.c`).
- **VIDKIT** (Anthony W. Henry), MIT licence: the library the player streams
  with, packed into it as overlays; `lib/vkx.p8` follows its API and
  memory map.
- **Prog8** (Irmen de Jong), GPL 3: the compiler; the shared libraries
  (`strings`, `conv` ...) come with it.
