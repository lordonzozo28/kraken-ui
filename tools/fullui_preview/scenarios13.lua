-- scenarios13.lua: round 17's states (preview/v17). Step 1: the smaller band (36 / 38 pt icons on a 46 / 48 pt pitch,
-- names off with a hold callout, more rows): round 15's band states again (scenarios11's), names off unless asked,
-- and the callout held on the grid and on the collapsed row.
return function (MOCK, F, REG, K, STAGE)
    local Dk = require('xi_ui_dock');
    local Fl = require('xi_ui_float');
    local list = {};
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local want = { band_full_nolabels = 'band_full', band_full = 'band_full_names', fight = 'band_row', band_edit = 'band_edit',
        band_search = 'band_search', band_pinned_drawer = 'band_row_drawer', band_chain = 'band_chain', band_geo = 'band_geo', band_brd = 'band_brd', band_war = 'band_war' };
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do
        local stem = sc.name:match('^v14/(.*)$');
        local to = stem and want[stem];
        if (to) then
            local s0, t0 = sc.setup, sc.teardown;
            local names = (to == 'band_full_names');
            local function add(name, extra)
                list[#list + 1] = { name = 'v17/' .. name, float = true, frames = sc.frames, real_band = sc.real_band, kb = sc.kb,
                    setup = function (scr) s0(scr); Fl.cfg.band_labels = names; if (extra) then extra(); end end,
                    teardown = function (scr) Dk.board.preview_callout = nil; Fl.cfg.band_labels = false; if (t0) then t0(scr); end end };
            end
            add(to);
            if (to == 'band_full') then add('band_callout', function () Dk.board.preview_callout = 3; end); end
            if (to == 'band_row') then add('band_row_callout', function () Dk.board.preview_callout = 2; end); end
            if (to == 'band_war') then add('band_callout_ws', function () Dk.board.preview_callout = 1; end); end
        end
    end
    return list;
end
