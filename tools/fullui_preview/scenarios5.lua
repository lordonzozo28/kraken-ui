-- scenarios5.lua: round 7's states (preview/v5) - the staged shared xi_band and readout drawing in Full UI's iOS
-- look (run.lua: real_band), the party with trusts, the "more" sheet's Party page and the Trusts view, lifted
-- windows (the 2-column spell list, a 3-choice NPC list, yes / no). See run.lua (frame_float).
return function (MOCK, F, REG, K)
    local Fl = require('xi_ui_float');
    local Chat = F.Chat;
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
        MOCK.buffs = { 33, 40, 41, 43, 251, 116 };
        Toast.queue = {};
        Chat.clear();
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.pins, Fl.saved = {}, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        REG.trusts = false;
        G.mobs_invalidate();
        ctx.casting = {};
    end
    local saved_members;
    local function trusts_party()
        saved_members = saved_members or {};
        local T = { [1] = 'Shantotto II', [2] = 'Joachim', [3] = 'Kupipi', [4] = 'Apururu' };
        for i, nm in pairs(T) do saved_members[i] = saved_members[i] or MOCK.members[i].name; MOCK.members[i].name = nm; MOCK.members[i].zone = 133; end
        MOCK.members[5].name = saved_members[5] or MOCK.members[5].name;
    end
    local function restore() if (saved_members) then for i, nm in pairs(saved_members) do MOCK.members[i].name = nm; end end MOCK.members[4].zone = 230; end
    local function line(mode, text, age)
        local e = Chat.add(mode, text, 'Rinna');
        Fl.add_line(e, 'Rinna');
        local b = Fl.bubbles[#Fl.bubbles];
        if (b and age) then b.t = MOCK.clock - age; end
    end
    local SPELLS = {};
    for _, s in ipairs({ 'Geo-Regen', 'Geo-Refresh', 'Geo-Haste', 'Geo-Fury', 'Geo-Frailty', 'Geo-Malaise', 'Geo-Torpor', 'Geo-Languor' }) do SPELLS[#SPELLS + 1] = s; end
    for _, s in ipairs({ 'Indi-Regen', 'Indi-Refresh', 'Indi-Haste', 'Indi-Fury', 'Indi-Frailty', 'Indi-Acumen', 'Indi-Focus', 'Indi-Wilt' }) do SPELLS[#SPELLS + 1] = s; end
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v5/' .. name, float = true, setup = setup, frames = 3, real_band = true };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    add('lifted_spell_list', function () base({ status = 0 }); end, { lifted = { kind = 1, items = SPELLS } });
    add('lifted_three_choices', function () base({ target = 305 }); end, { lifted = { kind = 1, items = { 'Ask about the Crystal Warriors', 'Trade', 'Never mind' },
        title = 'What do you want, adventurer?' } });
    add('lifted_yes_no', function () base({ target = 301 }); end, { lifted = { kind = 1, items = { 'Yes', 'No' },
        title = 'Would you like to be teleported to Upper Jeuno for 1,000 gil?' } });
    add('party_trusts', function () base({ party = true }); trusts_party(); end, { teardown = restore });
    add('more_party_page', function () base({ party = true }); trusts_party(); Fl.open('Party', ctx); end, { teardown = restore });
    add('trusts_view', function () base({ party = true }); trusts_party(); REG.trusts = true; end, { teardown = function () restore(); REG.trusts = false; end });
    add('mob_targeted', function () base({ target = 210 }); end);
    add('chat_bubbles', function ()
        base();
        line(14, '<Selene> Anyone up for Sortie tonight? Need a Geomancer', 5);
        line(12, 'Garm>> hey Rinna, are you still farming here? I can join after this one', 3);
        line(1, 'Rinna : sure, inviting in a sec', 0.4);
    end);
    add('engaged_ios_band', function () base({ target = 210, status = 1 }); end);
    return list;
end
