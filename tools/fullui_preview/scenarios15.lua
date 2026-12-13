-- scenarios15.lua (r17f): the safety net (xi_ui_generic) - never stuck in a game window Full UI has no page for.
-- A window with items the host keeps under the sheet (REG.classic): its rows as a list (drawn, and iOS's own rows with
-- REG.nat), each row a tap that chooses it (xi.ui.pick), Show original and Back always there; a yes / no; a number's
-- entry (no items: - + -10 +10, OK); a cutscene (status 4): the HUD waits, one pill brings it back; a cutscene's
-- choice the host does not lift: the generic list after Gen.GRACE. run.lua checks each (sc.generic).
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Fl = require('xi_ui_float');
    local Gen = require('xi_ui_generic');
    local Nat = require('xi_ui_native');
    local list = {};
    local function items(name, kind, caps)
        local t = { name = name, kind = kind, pager = false };
        for i, c in ipairs(caps) do t[i] = { item = i, cap = c, cursor = i == 1 }; end
        return t;
    end
    local CHOICE = items('evtsel01', 1, { 'Ask about the war', 'Ask about the crystals', '', 'Tell me a story', '', 'Nothing' });
    local YESNO = items('evyesno', 1, { 'Yes', 'No' });
    local NUMBER = items('numinput', 3, {});
    -- (r17n) a card is never a fallback title over nothing: these windows carry the game's own words; the same windows
    -- with none are the hand-back states (v19/generic_*_noq: the game's own window and the cluster)
    local YESNO_NOQ = items('evyesno', 1, { 'Yes', 'No' });
    local NUMBER_NOQ = items('numinput', 3, {});
    YESNO.question = 'Will you take the airship to Jeuno?';
    NUMBER.question = 'How many will you buy?';
    local function add(name, t, o)
        o = o or {};
        list[#list + 1] = { name = 'v19/' .. name, float = true, frames = 3, lifted = o.lifted, want = (o.nat and not o.blind) and { 'list\tgeneric' } or nil,   -- (router: a window with rows that have no text is the game's own)
            generic = o.generic, gitems = t, handback = o.handback,
            setup = function (scr)
                base_sc.setup(scr);
                MOCK.my_status = o.status or 0;
                REG.front = t and t.name or nil;
                REG.classic = o.classic ~= false and o.lifted ~= nil;
                Gen.sim = t; Gen.said = {}; Gen.clear();
                Gen.GRACE = 0;
                Fl.event_show = nil;
                if (o.nat) then REG.nat = true; Nat.reset(); end
            end,
            teardown = function ()
                REG.front, REG.classic = nil, nil;
                Gen.sim = nil; Gen.clear(); Gen.GRACE = 0.25; Gen.drawn = nil;
                MOCK.my_status = 0; Fl.event_show = nil;
                if (o.nat) then REG.nat = nil; Nat.reset(); end
            end };
    end
    add('generic_choice', CHOICE, { lifted = { kind = 1, items = { 'Ask about the war', 'Ask about the crystals', '', 'Tell me a story', '', 'Nothing' } }, generic = 6 });
    add('generic_choice_native', CHOICE, { lifted = { kind = 1, items = { 'Ask about the war', 'Ask about the crystals', '', 'Tell me a story', '', 'Nothing' } }, generic = 6, nat = true, blind = true });
    add('generic_yesno', YESNO, { lifted = { kind = 1, items = { 'Yes', 'No' } }, generic = 2 });
    add('generic_number', NUMBER, { lifted = { kind = 3 }, generic = 0 });
    add('generic_yesno_noq', YESNO_NOQ, { lifted = { kind = 1, items = { 'Yes', 'No' } }, handback = true });
    add('generic_number_noq', NUMBER_NOQ, { lifted = { kind = 3 }, handback = true });
    add('event_cutscene', nil, { status = 4, event = true });
    add('event_choice', CHOICE, { status = 4, generic = 6 });
    return list;
end
