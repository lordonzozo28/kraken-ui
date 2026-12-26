-- (port) no phone_base/ (Onzozo's own phone mirror, kept private): nothing to compare
do local f = io.open('phone_base/libs/xi_band.lua', 'rb'); if (f == nil) then print('band_equal: skipped (no phone_base/)'); os.exit(0); end f:close(); end
-- band_equal.lua (round 7): the staged shared xi_band.lua and readout.lua against the phone's copies (phone_base/)
-- with Full UI's iOS look off (xi.ui.fullui_ios false, and an older host without it): every draw call the same.
-- Run from the worktree's root: luajit tools/fullui_preview/band_equal.lua
local HERE = 'tools/fullui_preview';
local FONTW = dofile(HERE .. '/fontw.lua');
local function textw(s, wt) local t = FONTW[wt] or FONTW.bold; local w = 0; for i = 1, #s do w = w + (t[s:byte(i)] or 10); end return w; end
local B = dofile(HERE .. '/band_real.lua');
local bad = 0;
for _, p in ipairs({ { 'phone_base/libs/xi_band.lua', 'kraken-ui/ashita/addons/libs/xi_band.lua', 'page' },
        { 'phone_base/readout/readout.lua', 'kraken-ui/ashita/addons/readout/readout.lua', 'readout' } }) do
    local ok, msg = B.equal(p[1], p[2], textw, p[3]);
    print((ok and 'equal: ' or 'DIFFERENT: ') .. msg);
    if (not ok) then bad = bad + 1; end
end
-- (round 8) the job bands that draw their own tiles, and trustsets: the phone's copy on the phone's xi_band
-- against the staged copy on the staged xi_band
local BA = dofile(HERE .. '/band_addon.lua');
for _, b in ipairs({ 'geoband', 'meleeband', 'bardband', 'archmage', 'trustsets' }) do
    local ok, same, why = pcall(BA.equal, 'phone_base/' .. b .. '_' .. b .. '.lua', 'phone_base/libs/xi_band.lua',
        'kraken-ui/ashita/addons/' .. b .. '/' .. b .. '.lua', 'kraken-ui/ashita/addons/libs/xi_band.lua', textw);
    if (ok and same) then print('equal: ' .. why);
    else print('DIFFERENT: ' .. b .. ': ' .. tostring(ok and why or same)); bad = bad + 1; end
end
os.exit(bad == 0 and 0 or 1);
