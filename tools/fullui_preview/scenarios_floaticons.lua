-- scenarios_floaticons.lua (floaticons, Onzozo 11 Dec: "can we generate icons for this stuff, like the floating text for
-- gold, XP, limit points, anything that would become floating text?"): every float with its painted icon, in the three
-- themes and every shape:
--   floaticons/floats[_ffxi|_light]   loot rows (gil, EXP with its chain, an item with the game's icon, a level up,
--                                     sparks), a tell banner, the defeat capsule, the EXP bar's numbers (limit points)
--   floaticons/off                    the same with Customize "Floating text icons" off: text as before
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local LF = require('xi_ui_lootfloat');
    local Toast = require('xi_ui_toast');
    local Mo = require('xi_ui_moments');
    local list = {};
    local function setup(theme, icons)
        return function ()
            MOCK.clock = MOCK.clock + 10;
            MOCK.my_status, MOCK.target_index = 0, 0;
            Fl.pop, Fl.bubbles = nil, {};
            Fl.cfg.theme = theme; if (Fl.Theme) then Fl.Theme.apply(theme); end
            Fl.cfg.float_icons = icons;
            Fl.cfg.no_motion = true;   -- (a still: every row at full strength, no rise)
            LF.clear(); Toast.queue = {}; Mo.clear();
            LF.push({ kind = 'gil', name = 'Gil', count = 1500 });
            LF.push({ kind = 'exp', name = 'exp', count = 640, chain = 2 });
            LF.push({ kind = 'obtain', name = 'Potion', id = 4112 });
            LF.push({ kind = 'level', name = 'Level 76!' });
            LF.push({ kind = 'sparks', name = 'sparks', unit = 'sparks', count = 1000 });
            if (LF.MAX < 6) then LF.MAX = 6; end
            LF.push({ kind = 'skill', name = 'Healing magic skill +0.2' });
            Toast.push({ kind = 'tell', who = 'Kolo', text = 'Want to do Omen tonight?' });
            Mo.hold('defeat', { name = 'Scarab Beetle' });
            Fl.exp_mock = { mode = 'limit', cur = 4200, need = 10000, lvl = 99, job = 'WAR', jobid = 1, merits = 3, merit_max = 30 };
            Fl.exp_pop_until = 1e12;
        end
    end
    local function teardown()
        Fl.cfg.theme = 'dark'; if (Fl.Theme) then Fl.Theme.apply('dark'); end
        Fl.cfg.float_icons = true;
        Fl.cfg.no_motion = false;
        LF.MAX = 5;
        Fl.exp_mock, Fl.exp_pop_until = nil, nil;
        LF.clear(); Toast.queue = {}; Mo.clear();
    end
    for _, v in ipairs({ { 'floats', 'dark', true }, { 'floats_ffxi', 'ffxi', true }, { 'floats_light', 'light', true }, { 'off', 'dark', false } }) do
        list[#list + 1] = { name = 'floaticons/' .. v[1], float = true, frames = 3, drawer_model = true, setup = setup(v[2], v[3]), teardown = teardown };
    end
    return list;
end
