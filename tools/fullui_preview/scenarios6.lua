-- scenarios6.lua: round 8's states (preview/v6) - the safe area's top, player-only bubbles among system and addon
-- lines, the job bands' own tiles in Full UI's iOS look (the real geoband), the floating job page as its action
-- tiles only (before: round 7's, the gear and the Status box beside them), the Trusts view in the iOS look (the
-- real trustsets), the popover's Status page. See run.lua (frame_float, opts.addon) and band_addon.lua.
return function (MOCK, F, REG, K, STAGE)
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
    local saved;
    local function two_trusts()   -- you, two trusts (Shantotto II, Joachim), a player
        saved = saved or {};
        local T = { [1] = 'Shantotto II', [2] = 'Joachim' };
        for i, nm in pairs(T) do saved[i] = saved[i] or MOCK.members[i].name; MOCK.members[i].name = nm; MOCK.members[i].zone = 133; end
    end
    local function restore() if (saved) then for i, nm in pairs(saved) do MOCK.members[i].name = nm; end end end
    local function line(mode, text, age)
        local e = Chat.add(mode, text, 'Rinna');
        Fl.add_line(e, 'Rinna');
        local b = Fl.bubbles[#Fl.bubbles];
        if (b and age and b.e == e) then b.t = MOCK.clock - age; end
    end
    local GEO_NEW = { path = STAGE .. '/addons/geoband/geoband.lua', kb = STAGE .. '/addons/libs/xi_band.lua', ios = true, gear = true };
    local GEO_OLD = { path = 'phone_base/geoband_geoband.lua', kb = 'phone_base/r7/xi_band.lua', ios = true, gear = true }   -- (what the phone has now: round 7's xi_band, its own geoband);
    local TRUSTS = { path = STAGE .. '/addons/trustsets/trustsets.lua', kb = STAGE .. '/addons/libs/xi_band.lua', ios = true };
    local list = {};
    local function add(name, setup, extra)
        local sc = { name = 'v6/' .. name, float = true, setup = setup, frames = 3 };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    add('idle_trusts', function () base({ party = true }); two_trusts(); REG.trusts = true; end,
        { addon = TRUSTS, teardown = function () restore(); REG.trusts = false; end });
    add('engaged', function () base({ target = 210, status = 1, party = true }); two_trusts(); end, { addon = GEO_NEW, real_band = false, teardown = restore });
    add('chat_mixed', function ()
        base();
        line(121, 'Records of Eminence: Defeat 10 enemies in Rolanberry Fields.', 6);
        line(121, 'Progress: 50/200.', 6);
        line(1, '[trustsets] Summoning 2 of Exp party.', 5);
        line(14, '<Selene> Anyone up for Sortie tonight? Need a Geomancer', 5);
        line(20, 'Rinna hits the Goblin Smithy for 312 points of damage.', 4);
        line(150, 'Moogle : Kupo! Welcome home, Rinna!', 4);
        line(12, 'Garm>> hey Rinna, are you still farming here?', 3);
        line(121, '[fullui float] sit=idle host=nothing drawn=0', 2);
        line(1, 'Rinna : sure, inviting in a sec', 0.4);
    end);
    add('geo_job_before', function () base({ party = true }); two_trusts(); Fl.job_up = true; end, { addon = GEO_OLD, teardown = restore });
    add('geo_job_after', function () base({ party = true }); two_trusts(); Fl.job_up = true; end, { addon = GEO_NEW, teardown = restore });
    add('more_status_page', function () base({ party = true }); Fl.open('Status', ctx); end);
    return list;
end
