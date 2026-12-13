-- scenarios10.lua: round 14's states (preview/v13): the drawer model (the picture whole, the sticks invisible, the
-- pad in a drawer from the foot), the band as iOS's emoji keyboard, the side drawer for the information pages, the
-- equipment drawer, the items' flags and record, nearby targets as chips, the two smoke stacks (chat and combat).
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Dk = require('xi_ui_dock');
    local Toast = F.Toast;
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    local function base(opts)
        opts = opts or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo = opts.party ~= true;
        MOCK.alliance_on = false;
        MOCK.my_status = opts.status or 0;
        MOCK.target_index = opts.target or 0;
        MOCK.castpct = nil;
        MOCK.pool_on = false;
        MOCK.buffs = { 33, 40, 41, 43, 42, 612, 580, 71 };
        Toast.queue = {};
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.drawer_open = opts.drawer == true;
        Fl.cfg.band_pin = opts.pin == true;
        Fl.band_full = opts.full == true;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        Dk.board.edit, Dk.board.query, Dk.board.jump = opts.edit == true, opts.query or '', nil;
        K.scroll_reset('fu_band_grid'); K.scroll_reset('fu_band_row');
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting = {};
    end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v13/' .. name, float = true, setup = setup, frames = 3 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    local fight = { target = 210, status = 1, party = true };
    -- the drawer model: idle (the picture whole), the drawer open, the band up over the drawer
    add('idle', function () base({ party = true }); end, { real_band = true });
    add('drawer_open', function () base({ party = true, drawer = true }); end, { real_band = true });
    add('fight', function () base(fight); end, { real_band = true });
    add('fight_drawer', function () local o = { drawer = true }; for k, v in pairs(fight) do o[k] = v; end base(o); end, { real_band = true });
    -- the band: one row, its sections across, Edit (wobble, badges), a search, the Utility section, pinned
    add('band_full', function () local o = { full = true }; for k, v in pairs(fight) do o[k] = v; end base(o); end, { real_band = true });
    add('band_edit', function () local o = { full = true, edit = true }; for k, v in pairs(fight) do o[k] = v; end base(o); end, { real_band = true });
    add('band_search', function () local o = { full = true, query = 'cu' }; for k, v in pairs(fight) do o[k] = v; end base(o); end, { real_band = true });
    add('band_utility', function () local o = { full = true }; for k, v in pairs(fight) do o[k] = v; end base(o); Dk.board.jump = 1e6; end, { real_band = true });
    add('band_pinned_drawer', function () base({ party = true, pin = true, drawer = true }); end, { real_band = true });
    -- the two smoke stacks: chat at the foot's left, fading; the combat stack pulled out to its left
    local function lines()
        local me = 'Milet';
        Fl.bubbles, Fl.combat = {}, {};
        Fl.add_line({ ch = 'party', mode = 13, who = 'Torvin', text = 'pulling the next one, hold TP' }, me);
        Fl.add_line({ ch = 'tell', mode = 12, who = 'Lyralinde', text = 'need a hand with the Apex toads after this?' }, me);
        Fl.add_line({ ch = 'party', mode = 13, who = 'Kaito', text = 'ok' }, me);
        for _, t in ipairs({ 'Milet hits the Apex Toad for 312 points of damage.', 'The Apex Toad misses Torvin.',
            'Torvin uses Savage Blade. The Apex Toad takes 1840 points of damage.', 'Kaito casts Cure III. Torvin recovers 412 HP.',
            'The Apex Toad uses Frog Chorus.', 'Milet casts Thunder IV. The Apex Toad takes 2210 points of damage.',
            'Milet hits the Apex Toad for 288 points of damage.' }) do
            Fl.add_line({ ch = 'battle', mode = 20, text = t }, me);
        end
    end
    add('stacks_chat', function () base({ party = true }); lines(); Fl.combat_out = false; end, { real_band = true });
    add('stacks_both', function () base(fight); lines(); Fl.combat_out = true; Fl.combat_out_t = MOCK.clock; end, { real_band = true, teardown = function () Fl.combat_out = false; end });
    add('stacks_pinned', function () base({ party = true, drawer = true }); lines(); Fl.cfg.combat_pin = true; end, { real_band = true, teardown = function () Fl.cfg.combat_pin = false; end });
    -- the side drawer for the information pages; the equipment drawer; the items' flags, record and selection
    local Eq = require('xi_ui_equip');
    local Bg = require('xi_ui_bags');
    add('side_status', function () base({ party = true }); Fl.open('Status', ctx); end);
    add('side_party', function () base({ party = true }); Fl.open('Party', ctx); end);
    add('side_menu', function () base({ party = true }); Fl.open('Menu', ctx); end);
    add('equip', function () base({ party = true }); Eq.sel = nil; Fl.open('Equipment', ctx); end);
    add('equip_slot', function () base({ party = true }); Fl.open('Equipment', ctx); Eq.sel = 4; end, { teardown = function () Eq.sel = nil; end });
    add('equip_change', function () base({ party = true }); Fl.open('Equipment', ctx); Eq.slot = 5; end, { teardown = function () Eq.slot = nil; end });
    add('items', function () base({ party = true }); Fl.open('Bags', ctx); Bg.sel = 0; Bg.filter = 1; Bg.detail = nil; Bg.selecting = false; end);
    add('items_select', function () base({ party = true }); Fl.open('Bags', ctx); Bg.sel = 0; Bg.filter = 1; Bg.detail = nil; Bg.selecting = true;
        Bg.picked = {}; for _, e in ipairs(G.bag_items(0)) do if (e.name == 'Hi-Potion' or e.name == 'Remedy') then Bg.picked['0:' .. e.slot] = e; end end end,
        { teardown = function () Bg.selecting = false; Bg.picked = {}; end });
    add('items_record', function () base({ party = true }); Fl.open('Bags', ctx); Bg.sel = 0; Bg.selecting = false;
        for _, e in ipairs(G.bag_items(0)) do if (e.name == 'Warp Ring') then Bg.detail = e; end end end, { teardown = function () Bg.detail = nil; end });
    return list;
end
