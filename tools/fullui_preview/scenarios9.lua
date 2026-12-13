-- scenarios9.lua: round 13's states (preview/v12): the moments (xi_ui_moments) - an area's title card, the fight
-- starting (the red breath at the edges), the monster you fought defeated (a capsule under the plate), the Layout
-- page's Moments switch.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Mo = require('xi_ui_moments');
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
        MOCK.buffs = { 33, 40, 41, 43, 42, 612, 580, 71, 69, 251, 116, 13, 4, 134, 3 };
        Toast.queue = {};
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting = {};
    end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v12/' .. name, float = true, setup = setup, frames = 3, moments = true };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    add('zone_card', function () base({ party = true }); Mo.hold('zone', { name = "Southern San d'Oria" }); end);
    add('zone_card_long', function () base({ party = true }); Mo.hold('zone', { name = 'Abyssea - Konschtat' }); end);
    add('engage_pulse', function () base({ target = 210, status = 1, party = true }); Mo.hold('engage'); end, { real_band = true });
    add('defeated', function () base({ target = 210, status = 1, party = true }); Mo.hold('defeat', { name = 'Apex Toad' }); end, { real_band = true });
    add('layout_moments', function () base({ party = true }); Fl.open('Layout', ctx); K.scroll('fu_layout').y = 236; end);
    -- the command deck: swiped up from the dock, every action in the dock's own look
    local Dk = require('xi_ui_dock');
    add('deck', function () base({ target = 210, status = 1, party = true }); Fl.dock_full = true; Dk.deck_group = 1; end,
        { real_band = true, teardown = function () Fl.dock_full = false; end });
    add('deck_ws', function () base({ target = 210, status = 1, party = true }); MOCK.members[0].tp = 1240; Fl.dock_full = true; Dk.deck_group = 2; end,
        { real_band = true, teardown = function () Fl.dock_full = false; MOCK.members[0].tp = 640; end });
    add('deck_magic', function () base({ target = 210, status = 1, party = true }); Fl.dock_full = true; Dk.deck_group = 4; end,
        { real_band = true, teardown = function () Fl.dock_full = false; end });
    -- the logic, not a picture: a zone change gives a title (the first zone seen does not), the fight starting gives
    -- the pulse, the target falling to 0 gives "defeated" (a target that changes does not)
    add('moments_logic', function () base({ party = true }); end, { frames = 1, teardown = function ()
        local function kinds() local t = {}; for _, c in ipairs(Mo.cards) do t[c.kind] = true; end return t; end
        local fail = function (m) ERRORS[#ERRORS + 1] = 'moments_logic: ' .. m; end
        local c = { status = 0, tidx = 0, party = ctx.party };
        Mo.mute = false; Mo.clear(); Mo.zone_id = nil;
        Mo.update(c);
        if (kinds().zone) then fail('a title for the first zone seen (Full UI turning on is no arrival)'); end
        MOCK.members[0].zone = 230; Mo.update(c);
        if (not kinds().zone) then fail('no title on a zone change'); end
        MOCK.members[0].zone = 133;
        Mo.clear(); c.status = 1; Mo.update(c);
        if (kinds().engage) then fail('a red pulse when the fight starts (r17f1: off, Onzozo)'); end
        Mo.clear(); c.tidx = 210; Mo.update(c);
        MOCK.mobs[210].hpp = 0; G.mobs_invalidate(); Mo.update(c);
        if (not kinds().defeat) then fail('no "defeated" when the target fell'); end
        MOCK.mobs[210].hpp = 72; G.mobs_invalidate();
        Mo.clear(); c.tidx = 214; Mo.update(c); c.tidx = 210; MOCK.mobs[210].hpp = 0; G.mobs_invalidate(); Mo.update(c);
        if (kinds().defeat) then fail('"defeated" on a target change'); end
        MOCK.mobs[210].hpp = 72; G.mobs_invalidate();
        Mo.clear(); Mo.mute = true;
    end });
    return list;
end
