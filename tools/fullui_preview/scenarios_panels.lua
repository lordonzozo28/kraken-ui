-- scenarios_panels.lua (r17f, lane: panels; preview/v20/panels): the Mog House's job change as our own panel
-- (xi_ui_jobs: jobchang, jobcselu claimed), the compact Bags list (drawn and iOS's rows) with its flag pills, the item's
-- record, Select's toolbar, the band's Edit grid, the Equipment drawer and its slot bubble; each in the three themes.
-- The drawer model throughout (sc.drawer_model). run.lua's "panels check (r17f)" block reads sc.jobs / sc.items /
-- sc.equip / sc.theme: the job change's whole flow (pick:<Main/Sub row> then pick:<job>, Back and X as Escape, a
-- pending choice dropped after 3 s), the panel on the screen and clear of the HUD, every unlocked job tappable; the
-- list's rows 36-40 pt with Rare / Ex / Aug pills where the mock's items carry them; the bubble on the screen and off
-- the drawer.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Nat = require('xi_ui_native');
    local Dk = require('xi_ui_dock');
    local G = require('xi_ui_game');
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local by = {};
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do local stem = sc.name:match('^v14/(.*)$'); if (stem) then by[stem] = sc; end end
    local list = {};
    local THEMES = { { '', nil }, { '_ffxi', 'ffxi' }, { '_light', 'light' } };
    local JOBCHANG = { kind = 1, items = { 'Main Job', 'Support Job' } };
    local JOBCSELU = { kind = 1, items = G.JOB_NAMES };
    PANELS_LIFT = { jobchang = JOBCHANG, jobcselu = JOBCSELU };   -- (run.lua's flow check: the window the game shows next)
    -- the host's claim (lua_xi.c xi.ui.claim -> modern_fullui_claim): kept, so the check sees it was sent
    local function claim_on() xi.ui.claim = function (n) REG.claimed = n; end; Fl.claimed = nil; REG.claimed = nil; end
    local function claim_off() xi.ui.claim = nil; Fl.claimed = nil; REG.claimed = nil; end
    local function add(name, from, o)
        local sc0 = by[from];
        if (sc0 == nil) then error('scenarios_panels: no v14/' .. from); end
        for _, th in ipairs(o.themes or THEMES) do
            local nat = o.nat == true;
            list[#list + 1] = { name = 'v20/panels_' .. name .. th[1], float = true, frames = 3, drawer_model = true,
                real_band = sc0.real_band, lifted = o.lifted, want = o.want, theme = th[2] or 'dark',
                jobs = o.jobs, items = o.items, equip = o.equip, band = o.band, flow = o.flow and th[2] == nil,
                native_on = nat,
                setup = function (scr)
                    if (nat) then REG.nat = true; Nat.reset(); Nat.icon_root = (PREVIEW_ADDONS or '') .. '/../'; end
                    sc0.setup(scr);
                    Fl.cfg.theme = th[2];
                    if (o.extra) then o.extra(scr); end
                    if (o.inject) then Nat.inject = o.inject; end
                end,
                teardown = function (scr)
                    if (o.undo) then o.undo(); end
                    Fl.cfg.theme = nil;
                    if (nat) then REG.nat = nil; Nat.inject = nil; Nat.reset(); end
                    Dk.board.edit = false;
                    local Bg = package.loaded['xi_ui_bags'];
                    if (Bg) then Bg.selecting, Bg.picked, Bg.detail, Bg.filter = false, {}, nil, 1; end
                    if (sc0.teardown) then sc0.teardown(scr); end
                end };
        end
    end

    -- the job change: jobchang (Main / Sub), the list (jobcselu: Back), a job tapped and waiting for the game's list
    local function jobs(front, seg, pending)
        return function ()
            local J = require('xi_ui_jobs');
            claim_on();
            REG.front, REG.classic = front, true;
            J.seg, J.pending, J.closing = seg, nil, nil;
            J.list_for = (front == 'jobcselu') and seg or nil;
            if (pending) then J.pending = { job = pending, seg = seg, at = MOCK.clock + 100 }; J.list_for = seg; end
            K.spring_set('fu_jobs', 1);
        end
    end
    local function jobs_undo()
        local J = require('xi_ui_jobs');
        claim_off();
        REG.front, REG.classic = nil, nil;
        J.seg, J.pending, J.list_for, J.closing = 1, nil, nil, nil;
    end
    add('jobs_main', 'idle', { lifted = JOBCHANG, jobs = { front = 'jobchang', seg = 1 }, flow = true, extra = jobs('jobchang', 1), undo = jobs_undo });
    add('jobs_sub', 'idle', { lifted = JOBCHANG, jobs = { front = 'jobchang', seg = 2 }, flow = true, extra = jobs('jobchang', 2), undo = jobs_undo });
    add('jobs_list', 'idle', { lifted = JOBCSELU, jobs = { front = 'jobcselu', seg = 1 }, extra = jobs('jobcselu', 1), undo = jobs_undo });
    add('jobs_pending', 'idle', { lifted = JOBCHANG, jobs = { front = 'jobchang', seg = 2, pending = 21 }, themes = { THEMES[1] },
        extra = jobs('jobchang', 2, 21), undo = jobs_undo });
    -- left-handed: the panel mirrored
    add('jobs_left', 'idle', { lifted = JOBCHANG, jobs = { front = 'jobchang', seg = 1, left = true }, themes = { THEMES[1] },
        extra = function () jobs('jobchang', 1)(); Fl.cfg.left = true; end, undo = function () jobs_undo(); Fl.cfg.left = nil; end });

    -- the Bags list: everything; the gear (most of the flags); the record (Warp Ring: Rare, Ex); Select with two picked
    local function bags(filter, record, picks)
        return function ()
            local Bg = require('xi_ui_bags');
            Bg.sel, Bg.filter, Bg.detail, Bg.selecting, Bg.picked = 0, filter or 1, nil, picks ~= nil, {};
            K.scroll_reset('bags_0_' .. (filter or 1));
            for _, e in ipairs(G.bag_items(0)) do
                if (record and e.name == record) then Bg.detail = e; end
                for _, p in ipairs(picks or {}) do if (e.name == p) then Bg.picked['0:' .. e.slot] = e; end end
            end
        end
    end
    local function record_native()
        local Bg = require('xi_ui_bags');
        for _, e in ipairs(G.bag_items(0)) do if (e.name == 'Warp Ring') then Bg.record({}, Nat, e); end end
    end
    add('items', 'items', { items = { filter = 1 }, extra = bags(1) });
    add('items_gear', 'items', { items = { filter = 3 }, extra = bags(3) });
    add('items_record', 'items', { items = { record = 'Warp Ring' }, extra = bags(3, 'Warp Ring') });
    add('items_select', 'items', { items = { select = 2 }, extra = bags(1, nil, { 'Hi-Potion', 'Hi-Ether' }) });
    add('items_gear_native', 'items', { nat = true, items = { filter = 3, native = true }, want = { 'list\tbags_list' }, extra = bags(3) });
    add('items_record_native', 'items', { nat = true, items = { native = true }, want = { 'record\tbags_record', 'list\tbags_list' },
        extra = bags(3), inject = record_native });
    add('items_select_native', 'items', { nat = true, items = { select = 2, native = true }, want = { 'bar\tbags_bar', 'list\tbags_list' },
        extra = bags(1, nil, { 'Hi-Potion', 'Hi-Ether' }) });

    -- the band's Edit: iOS's grid (sections one under another, headers apart: run.lua's native layout check) and drawn
    add('band_edit_native', 'band_edit', { nat = true, band = true, want = { 'list\tband_edit' } });
    add('band_edit', 'band_edit', { band = true });

    -- the Equipment drawer: the 4 x 4, a slot's bubble (an armour slot, the weapon, an empty one)
    local Eq = function () return F.ctx.pages and F.ctx.pages.Equipment or require('xi_ui_equip'); end
    add('equip', 'equip', { equip = { sel = nil } });
    add('equip_slot', 'equip_slot', { equip = { sel = 4 }, extra = function () Eq().sel = 4; end, undo = function () Eq().sel = nil; end });
    add('equip_slot_weapon', 'equip_slot_weapon', { equip = { sel = 0 }, extra = function () Eq().sel = 0; end, undo = function () Eq().sel = nil; end });
    add('equip_slot_ring', 'equip_slot', { equip = { sel = 14 }, themes = { THEMES[1] }, extra = function () Eq().sel = 14; end, undo = function () Eq().sel = nil; end });
    return list;
end
