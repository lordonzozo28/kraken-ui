# Crystal & mythril (the iOS portrait pad and band)

RGBA PNGs sliced from Onzozo's pick of the concepts (xoa-art/crystal), drawn at their size or smaller.
Bundled into the iOS app as `crystal/` (tools/build_ios.py):

- the pad (runtime/portable/gfx_metal.m, GFX_TOUCH_ART): `dpad`, `face_triangle` / `face_square` /
  `face_circle` / `face_cross`, `stick_left` / `stick_right`, `pill` / `pill_lit`, and `panel_bg`
  behind the band and the pad
- the band (host/addons/gui.cpp, `xi.panel.art(name)`, `require('xi.crystal')`): `tile_normal`,
  `tile_ready` (gold), `tile_lit` (cyan), `tile_dim`, `dot` / `dot_off`

Job skins (xi.panel.set_skin): `crystal/<JOB>/` with the same names, bundled from `../xoa-art/jobskins_app`
(or `XOA_JOBSKINS`) by `build_posix.bundle_jobskins`; each picture a job lacks comes from `crystal/`.
The pad reloads its pictures (host/ios_main.c pad_art_load), the band's are made again (gui.cpp xi_gui_art).
