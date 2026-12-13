-- check_review.lua (the gamer review, 8 Dec): run.lua's "review check" block. Logic a player would trip on, each as a
-- check that fails on the code before the review:
--   targets  one resolver for every command (xi_ui_actions A.enemy_token / A.player_token): a Cure whose resource
--            carries the enemy bit is still a player's spell; a party member chosen under "Cast on" is their party
--            slot, never a bare name; a member in another zone is not offered; a nuke or a weapon skill with the cursor
--            on a party member while engaged goes to <bt>; an ability a player can take never uses <stpc>
--   petbar   Leave, Release, Dismiss, Deactivate and Full Circle send nothing on the first tap and their command on
--            the second (xi_ui_petbar P.run)
-- Returns the summary line; failures go to ERRORS (run.lua's).
return function (E)
    local MOCK, REG = E.MOCK, E.REG;
    local n = { targets = 0, petbar = 0, names = 0, fit = 0, alert = 0 };
    local function err(t) ERRORS[#ERRORS + 1] = 'review: ' .. t; end
    local function want(kind, got, exp, what)
        if (got ~= exp) then err(('%s: %s (wanted %s)'):format(what, tostring(got), tostring(exp))); else n[kind] = n[kind] + 1; end
    end
    local A = require('xi_ui_actions');
    local G = require('xi_ui_game');
    local keep = { t = MOCK.target_index, st = MOCK.my_status, solo = MOCK.solo };
    MOCK.solo = false;
    if (G.mobs_invalidate) then G.mobs_invalidate(); end
    local party = G.party();
    local other, mob = party[2], nil;
    for i in pairs(MOCK.mobs or {}) do mob = mob or i; end
    local cure, cure63, dia = { name = 'Cure', targets = 31 }, { name = 'Cure IV', targets = 63 }, { name = 'Dia', targets = 32 };
    local ws, ja = { name = 'Shattersoul', targets = 32 }, { name = 'Manawell', targets = 5 };
    if (other == nil or mob == nil) then err('the fake game has no second party member or no monster'); else
        -- the cursor on a monster, engaged
        MOCK.target_index, MOCK.my_status = mob, 1;
        want('targets', A.cast_cmd(cure63, 'me'), '/ma "Cure IV" <me>', 'a Cure with the enemy bit, Cast on: Me');
        want('targets', A.cast_cmd(cure63, other.name), '/ma "Cure IV" ' .. G.slot_token(other.slot), 'a Cure with the enemy bit, Cast on: a member');
        want('targets', A.cast_cmd(cure, other.name), '/ma "Cure" ' .. G.slot_token(other.slot), 'Cure, Cast on: a member (their slot, not the name)');
        want('targets', A.cast_cmd(cure), '/ma "Cure" <me>', 'Cure from the tray, the cursor on a monster');
        want('targets', A.cast_cmd(cure, 'nobody of that name'), '/ma "Cure" <me>', 'Cure on a member who left');
        want('targets', A.cast_cmd(dia), '/ma "Dia" <t>', 'a nuke, the cursor on a monster');
        want('targets', A.ws_cmd(ws), '/ws "Shattersoul" <t>', 'a weapon skill, the cursor on a monster');
        want('targets', A.ja_cmd(ja), '/ja "Manawell" <me>', 'an ability a player can take, the cursor on a monster');
        -- the cursor on a party member, still engaged
        MOCK.target_index = other.tidx;
        want('targets', A.cast_cmd(dia), '/ma "Dia" <bt>', 'a nuke, the cursor on a party member while engaged');
        want('targets', A.ws_cmd(ws), '/ws "Shattersoul" <bt>', 'a weapon skill, the cursor on a party member while engaged');
        want('targets', A.cast_cmd(cure), '/ma "Cure" <t>', 'Cure from the tray, the cursor on a party member');
        want('targets', A.ja_cmd(ja), '/ja "Manawell" <t>', 'an ability a player can take, the cursor on a party member');
        want('targets', A.ja_cmd(ja, other.name), '/ja "Manawell" ' .. G.slot_token(other.slot), 'an ability, Cast on: a member');
        -- not engaged: the cursor is the player's own choice
        MOCK.my_status = 0;
        want('targets', A.cast_cmd(dia), '/ma "Dia" <t>', 'a nuke, the cursor on a party member, not engaged');
        -- a member in another zone: their slot is not used
        local z = MOCK.members[other.slot] and MOCK.members[other.slot].zone;
        if (MOCK.members[other.slot]) then
            MOCK.members[other.slot].zone = (MOCK.members[0].zone or 0) + 7;
            want('targets', A.cast_cmd(cure, other.name), '/ma "Cure" <me>', 'Cure on a member in another zone');
            MOCK.members[other.slot].zone = z;
        end
        want('targets', A.target_of(63), '<stpc>', 'target_of: self + party + enemy bits');
        want('targets', A.target_of(32), '<t>', 'target_of: the enemy bit alone');
        want('targets', A.purpose('Cure', 63), 'Heal', 'a Cure with the enemy bit is a heal');
    end
    MOCK.target_index, MOCK.my_status, MOCK.solo = keep.t, keep.st, keep.solo;

    -- the pet bar: the commands that send the pet away ask twice
    local P = require('xi_ui_petbar');
    for job, list in pairs(P.CMDS) do
        for _, it in ipairs(list) do
            local away = ({ Leave = true, Release = true, Dismiss = true, Deactivate = true, ['Full Circle'] = true })[it.n];
            if (away) then
                P.armed = nil;
                local n0 = #REG.cmds;
                local ok1, e1 = pcall(P.run, nil, nil, { n = it.n, k = it.k, t = it.t, arm = it.arm });
                local first = #REG.cmds - n0;
                local ok2, e2 = pcall(P.run, nil, nil, { n = it.n, k = it.k, t = it.t, arm = it.arm });
                local second = #REG.cmds - n0;
                if (not ok1 or not ok2) then err(('pet bar %s %s: %s'):format(job, it.n, tostring(e1 or e2)));
                elseif (first ~= 0) then err(('pet bar %s %s: sent on the first tap (%s)'):format(job, it.n, tostring(REG.cmds[#REG.cmds])));
                elseif (second ~= 1) then err(('pet bar %s %s: %d commands after the second tap (wanted 1)'):format(job, it.n, second));
                else n.petbar = n.petbar + 1; end
                P.armed, P.flash = nil, nil;
            elseif (it.arm) then err(('pet bar %s %s is armed but does not send the pet away'):format(job, it.n)); end
        end
    end

    -- Drop's Yes: the game's question names the item as a whole name
    local Bags = require('xi_ui_bags');
    n.names = 0;
    for _, c in ipairs({
        { 'throw away the potion?', 'potion', true }, { 'throw away the hi-potion?', 'potion', false },
        { 'throw away 3 potions?', 'potion', false }, { 'throw away 3 potions?', 'potions', true },
        { 'throw away the potion +1?', 'potion', false }, { 'throw away the hi-potion and the potion?', 'potion', true },
        { 'throw away the bronze sword?', 'bronze sword', true }, { 'throw away the bronze sword +1?', 'bronze sword', false },
        { '', 'potion', false }, { 'throw away the potion?', '', false } }) do
        want('names', Bags.names_item(c[1], c[2]), c[3], ('"%s" names "%s"'):format(c[1], c[2]));
    end

    -- a line cut to fit ends on a whole character (never half of a multi-byte one)
    local K = E.K;
    n.fit = 0;
    local long = ('\195\169'):rep(40);   -- forty two-byte letters
    for w = 30, 200, 7 do
        local f = K.fit(long, 15, w);
        local body = f:gsub('%.%.%.$', '');
        if (#body % 2 ~= 0) then err(('K.fit at width %d cut inside a character (%d bytes)'):format(w, #body)); else n.fit = n.fit + 1; end
    end

    -- a game window with no rows is still a card with a way out: Close, the game's Escape
    local W = require('xi_ui_world');
    n.alert = 0;
    do
        local pressed;
        local env = { x = 0, y = 0, w = 320, h = 400, now = 0, nat = { use = function () return true; end,
            alert = function (_, _, _, _, acts, cb) pressed = acts; cb(1); end },
            press = function (k) pressed = { key = k, acts = pressed }; end, pick = function () pressed = 'pick'; end };
        -- (r17g) a choice counts only while its window is up: the window drawn just now (W.live)
        do local okG, Gx = pcall(require, 'xi_ui_game'); W.drawn_name, W.drawn_at = 'nosuchwindow', (okG and Gx.now) and Gx.now() or 0; end
        local ok, r = pcall(W.draw_alert, nil, env, { question = '' }, {}, 'nosuchwindow');
        if (not ok) then err('an alert with no rows: ' .. tostring(r));
        elseif (not (r and r.tappable == 1 and r.buttons[1].title == 'Close')) then err('an alert with no rows has no Close');
        elseif (not (type(pressed) == 'table' and pressed.key == 'escape')) then err('Close on an alert with no rows did not press the game\'s Escape');
        else n.alert = 1; end
    end
    return ('review check: %d target commands, %d pet commands that ask twice, %d item-name matches, %d cuts on a character, %d alert with a way out'):format(n.targets, n.petbar, n.names, n.fit, n.alert);
end
