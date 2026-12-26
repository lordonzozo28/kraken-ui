-- scenarios_caps.lua (r17n): values at the game's cap drawn in the cap blue (K.cap_col), from data only. The Status page
-- (xi_ui_float's profile): the main level at 99 in the header, then the skill tables (combat, magic, crafts) with some
-- skills capped (the game's 0x8000 bit in the skill word, mock.lua's M.skills / M.crafts as the host returns them) and
-- some not; the same character at level 75 (nothing capped); the Menu's own Status list (band layout) with merit points
-- at their max and job points spent at 2100. Dark glass, FFXI blue and Light glass.
-- States: caps/<state>_<theme>_<shape>. Preview tooling only.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    local list = {};
    local CAP = 32768;   -- the game's capped bit (0x8000)
    -- BLM 99 / RDM 49: skill id -> raw word (the Ashita combatskills_t order)
    local SK99 = { [2] = 200 + CAP, [12] = 404, [11] = 375, [29] = 333, [28] = 0 + CAP,   -- dagger capped, staff / club not
        [33] = 297, [34] = 288, [35] = 404 + CAP, [36] = 459 + CAP, [37] = 449 + CAP, [32] = 0 + CAP };   -- a skill the job lacks: 0 with the bit
    local SK75 = { [2] = 180, [12] = 230, [11] = 226, [29] = 210, [35] = 239, [36] = 250, [37] = 247, [33] = 160, [34] = 150 };
    -- crafts: (skill << 5) | rank, the bit when at the cap of the present rank
    local function craft(skill, rank, capped) return skill * 32 + rank + (capped and CAP or 0); end
    local CR = { [0] = craft(12, 1, false), [8] = craft(60, 6, true), [7] = craft(43, 4, false), [1] = craft(10, 1, true) };

    local function base(theme, o)
        o = o or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo, MOCK.alliance_on = true, false;
        MOCK.my_status, MOCK.target_index = 0, 0;
        MOCK.castpct, MOCK.pool_on = nil, false;
        MOCK.main_lvl = o.lvl or 99;
        MOCK.members[0].lvl = o.lvl or 99;
        MOCK.skills = o.skills or SK99;
        MOCK.crafts = CR;
        MOCK.merit_max, MOCK.merits = o.merit_max, o.merits;
        MOCK.jp = o.jp;
        F.Toast.queue = {};
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting = {};
        Fl.cfg.theme = theme;
        K.scroll_reset('fu_status');
    end
    local function undo()
        MOCK.main_lvl, MOCK.skills, MOCK.crafts, MOCK.merit_max, MOCK.merits, MOCK.jp = nil, nil, nil, nil, nil, nil;
        MOCK.members[0].lvl = 99;
        Fl.cfg.theme = nil;
        local Mn = ctx.pages and ctx.pages.Menu;
        if (Mn) then Mn.view = nil; end
        K.scroll_reset('fu_status'); K.scroll_reset('menu_status');
    end
    -- the Status page; skills: scrolled to its foot (the skill tables)
    local function status(skills)
        return function ()
            Fl.open('Status', ctx);
            if (skills) then K.scroll('fu_status').y = 100000; end
        end
    end
    for _, th in ipairs({ 'dark', 'ffxi', 'light' }) do
        list[#list + 1] = { name = 'caps/status_top_' .. th, float = true, frames = 3, theme = th,
            setup = function () base(th); status(false)(); end, teardown = undo };
        list[#list + 1] = { name = 'caps/status_skills_' .. th, float = true, frames = 3, theme = th,
            setup = function () base(th); status(true)(); end, teardown = undo };
    end
    list[#list + 1] = { name = 'caps/status_lvl75_top_dark', float = true, frames = 3, theme = 'dark',
        setup = function () base('dark', { lvl = 75, skills = SK75, jp = 0 }); status(false)(); end, teardown = undo };
    list[#list + 1] = { name = 'caps/status_lvl75_skills_dark', float = true, frames = 3, theme = 'dark',
        setup = function () base('dark', { lvl = 75, skills = SK75, jp = 0 }); status(true)(); end, teardown = undo };
    -- the Menu's own Status list (the band layout's): level, merit points at their max (MeritPointsMax read: 30),
    -- job points spent 2100, then the skills; scrolled: the skill rows
    local Menu = require('xi_ui_menu');
    local function menu_status(y)
        return function ()
            base('dark', { merit_max = 30, merits = 30, jp = 2100 });
            Menu.view = 'status'; K.scroll_reset('menu_view');
            if (ctx.expand) then ctx.expand(true); end
            if (y) then K.scroll('menu_view').y = y; end
        end
    end
    list[#list + 1] = { name = 'caps/menu_status_dark', page = 'Menu', setup = menu_status(nil), teardown = undo };
    list[#list + 1] = { name = 'caps/menu_status_progress_dark', page = 'Menu', frames = 1, setup = menu_status(560), teardown = undo };
    list[#list + 1] = { name = 'caps/menu_status_skills_dark', page = 'Menu', frames = 1, setup = menu_status(100000), teardown = undo };
    return list;
end
