# Gear Builder phase 1 bundle (BLM)

Copy `Rinna_100001/` over the phone's `config/addons/luashitacast/Rinna_100001/` (adds GearBuilder.lua and builder/;
no job profile changes). MD5s in `Rinna_100001/MD5.txt`. Checked: equiv.lua with these exact files against BLM.lua,
2,560 scenarios, 0 differences; all 5 fallbacks wear what BLM.lua wears.

Nothing changes in play after the copy. switch.lua is read only when GearBuilder.lua runs, i.e. after
`/lac load GearBuilder` as BLM (chat: "BLM: 37 rules, 44 sets."). `/lac load` or a job change goes back to BLM.lua.
Undo: delete GearBuilder.lua and builder/.
