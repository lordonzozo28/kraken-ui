-- config_fixture.lua (fullui-config): xi.ui.config_* as lua_xi.c gives them, for the previews. Values: a fresh
-- character's (the game's defaults as cfgtab gives them). Names: the game reads its own strings; these stand-ins are
-- for the previews only (GUESS: the real Log / Font Colors / Chat Filters / Effects names come from the game).
local M = { sets = {}, off = false };
local V = { [7] = 0, [9] = 70, [10] = 55, [55] = 50, [56] = 50, [57] = 50, [154] = 1, [202] = 0, [19] = 1, [58] = 0, [59] = 1,
    [60] = 51, [165] = 0, [153] = 4, [62] = 25, [63] = 0, [64] = 1, [66] = 0, [67] = 0, [157] = 0, [158] = 0, [190] = 0, [191] = 0,
    [192] = 1, [194] = 1, [195] = 1, [201] = 0, [206] = 1, [24] = 0, [65] = -1, [180] = 0, [181] = 1, [18] = 0, [164] = 0,
    [14] = 0, [15] = 12, [16] = 4, [156] = 100, [17] = 10, [182] = 0, [183] = 8, [184] = 4, [197] = -1, [198] = -1,
    [185] = -1, [186] = 0xffff, [187] = 0x1f, [188] = 0, [139] = 0, [140] = 0, [141] = 0, [142] = 0, [143] = 0, [144] = 0, [145] = 0 };
local LOHI = { [9] = { 0, 100 }, [10] = { 0, 100 }, [55] = { 0, 100 }, [56] = { 0, 100 }, [57] = { 0, 100 }, [60] = { 25, 51 },
    [62] = { 0, 25 }, [64] = { 0, 3 }, [67] = { 0, 5 }, [18] = { 0, 7 }, [15] = { 4, 20 }, [16] = { 0, 20 }, [156] = { 0, 100 },
    [17] = { 3, 30 }, [183] = { 4, 20 }, [184] = { 0, 20 }, [197] = { -1, 100 }, [198] = { -1, 30 }, [65] = { -1, 60 } };
local COL = { 0xffffff, 0xff8080, 0xffd080, 0x80ff80, 0x80c0ff, 0xc080ff, 0xffffff, 0xe0e0e0, 0xffff80, 0x80ffff, 0xff80ff, 0xc0c0c0 };
local COL_IDS = { 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 155, 176, 179, 203, 204 };
for i, id in ipairs(COL_IDS) do V[id] = 0x80000000 + COL[(i - 1) % #COL + 1] - 0x100000000; end
local STR = { [36] = 'Say', [37] = 'Emotes', [38] = 'Shout', [39] = 'Yell', [40] = 'Tell', [41] = 'Party', [42] = 'Linkshell',
    [43] = 'Linkshell 2', [44] = 'Unity', [45] = 'Assist (J)', [46] = 'Assist (E)', [47] = 'Messages', [196] = 'Bazaar',
    [48] = 'Damage dealt', [49] = 'Damage taken', [50] = 'Spells', [51] = 'Abilities', [52] = 'Items', [53] = 'Status',
    [54] = 'Damage dealt', [55] = 'Damage taken', [56] = 'Spells', [57] = 'Abilities', [58] = 'Items', [59] = 'Status',
    [60] = 'System', [61] = 'Help', [62] = 'Server', [202] = 'Messages', [203] = 'Synthesis' };
local CHAT = {};
for i = 1, 55 do CHAT[i] = { name = 'Filter ' .. i, sid = 0, state = (i % 7 == 0) and 1 or 0 }; end
local CHAT_NAMES = { 'Your attacks', 'Your attacks missed', 'Others\' attacks', 'Others\' attacks missed', 'Party\'s attacks',
    'Alliance\'s attacks', 'Monsters\' attacks', 'Your spells', 'Others\' spells', 'Party\'s spells' };
for i, n in ipairs(CHAT_NAMES) do CHAT[i].name = n; end
local FX = {};
for i = 1, 18 do FX[i] = { name = 'Effect ' .. i, sid = 152 + i, on = i % 3 ~= 0 }; end
local FX_NAMES = { 'Your spell effects', 'Party spell effects', 'Others\' spell effects', 'Your weapon skills', 'Party weapon skills', 'Others\' weapon skills' };
for i, n in ipairs(FX_NAMES) do FX[i].name = n; end
local CHARINFO = 0;

function M.install(ui)
    ui.config_get = function ()
        if (M.off) then return nil, 'off'; end
        local lo, hi, def, v = {}, {}, {}, {};
        for id, x in pairs(V) do v[id] = x; local r = LOHI[id]; lo[id] = r and r[1] or 0; hi[id] = r and r[2] or -1; def[id] = x; end
        def[27] = 0x80ffffff - 0x100000000;
        return { ok = true, seq = 1, v = v, lo = lo, hi = hi, def = def, chat = CHAT, effects = FX, charinfo = CHARINFO, stylelock = true, str = STR };
    end
    ui.config_set = function (id, x) M.sets[#M.sets + 1] = { id, x }; if (V[id] == nil) then return false, 'not a setting the Config menu sets'; end V[id] = x; return true; end
    ui.config_cycle = function (w, row) M.sets[#M.sets + 1] = { w, row }; local t = (w == 'chat') and CHAT or FX; local e = t[row + 1]; if (not e) then return false, 'no row'; end
        if (w == 'chat') then e.state = (e.state + 1) % 2; else e.on = not e.on; end return true; end
    ui.config_charinfo = function (x) CHARINFO = x; return true; end
    ui.config_stylelock = function (x) V[191] = x; return true; end
end
return M;
