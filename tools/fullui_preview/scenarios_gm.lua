-- scenarios_gm.lua (hotfix gm, Onzozo's 12-11e phone, inner screen turned): the Records of Eminence window reached by the
-- menu driver after our RoE page's "The game's window": quest00 then quest01 in front, drawn by the game with rows Full
-- UI could not read (quest00: 1 row, "item 2 empty ... dropped"; quest01: 0 rows). The phone showed no Up / Down / OK /
-- Back cluster, our HP / MP / TP capsule, a status chip and a "<" on the window's title bar, and our tray / Rest / bar
-- over the game's chat window (logwindo), which the host's clip for the window in front lets through.
--   v21/gm_roe_quest00   quest00 in front, its one row read (the phone's first frame)
--   v21/gm_roe_quest01   quest01 over it, no row read (the phone's case: the cluster must still be there)
--   v21/gm_roe_stale     quest01, our RoE page left open (a stale F.pop): put away, the cluster up
-- The windows are the phone's own "hud windows:" line (the game's 950 x 668 menu layer). run.lua's KEEP_CHECK and
-- GM_CHECK (below, sc.items_check) on every frame of these states.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local MW, MH = 950, 668;
    local PHONE = {
        { name = 'menu    helpwind', x0 = 130, y0 = 16, x1 = 820, y1 = 46 },
        { name = 'menu    titlewin', x0 = 16, y0 = 16, x1 = 128, y1 = 46 },
        { name = 'menu    partywin', x0 = 822, y0 = 558, x1 = 934, y1 = 652 },
        { name = 'menu    netstat ', x0 = 822, y0 = 16, x1 = 934, y1 = 46 },
        { name = 'menu    buff    ', x0 = 142, y0 = 48, x1 = 382, y1 = 52 },
        { name = 'menu    logwindo', x0 = 16, y0 = 550, x1 = 382, y1 = 652 },
        { name = 'menu    targetwi', x0 = 822, y0 = 512, x1 = 934, y1 = 556 },
        { name = 'menu    socialme', x0 = 822, y0 = 48, x1 = 934, y1 = 250 },
        { name = 'menu    quest00 ', x0 = 16, y0 = 48, x1 = 382, y1 = 296 },
        { name = 'menu    quest01 ', x0 = 16, y0 = 48, x1 = 382, y1 = 296 },
    };
    local list, saved_mm = {}, nil;
    local function setup(front, rows, stale)
        return function (scr)
            MOCK.clock = MOCK.clock + 10;
            MOCK.solo, MOCK.alliance_on, MOCK.my_status, MOCK.target_index = true, false, 0, 0;
            MOCK.buffs = { 33, 40, 580 };
            if (F.Toast) then F.Toast.queue = {}; end
            Fl.pop, Fl.search, Fl.bubbles = nil, nil, {};
            Fl.cfg.theme = 'dark';
            REG.trusts = false;
            local w = {};
            for _, p in ipairs(PHONE) do
                local c = {}; for k, v in pairs(p) do c[k] = v; end
                local n = p.name:gsub('^menu%s+', ''):gsub('%s+$', '');
                if (front == 'quest00' and n == 'quest01') then c = nil; end
                if (c) then c.front = (n == front); w[#w + 1] = c; end
            end
            REG.windows = w;
            saved_mm = saved_mm or xi.ui.menu_map;
            xi.ui.menu_map = function () return { x0 = 0, y0 = 0, x1 = 1, y1 = 1, u0 = 0, v0 = 0, u1 = 1, v1 = 1, mw = MW, mh = MH, seen = true }; end
            local t = { name = 'menu    ' .. front .. string.rep(' ', 8 - #front), kind = 0, pager = false, game_draws = true };
            if (rows > 0) then
                local sx, sy = scr.W / MW, scr.H / MH;
                t[1] = { item = 1, cap = '', x0 = math.floor(24 * sx), y0 = math.floor(70 * sy), x1 = math.floor(374 * sx), y1 = math.floor(92 * sy), cursor = true };
            end
            REG.items = t;
            REG.front = 'menu    ' .. front;
            if (stale) then Fl.pop = 'Records of Eminence'; Fl.open_t = -100; end
        end
    end
    local function down()
        REG.items, REG.front, REG.windows = nil, nil, nil;
        if (saved_mm) then xi.ui.menu_map = saved_mm; end
        Fl.pop = nil;
    end
    local function add(stem, front, rows, stale)
        list[#list + 1] = { name = 'v21/gm_' .. stem, float = true, frames = 4, drawer_model = true, setup = setup(front, rows, stale), teardown = down,
            items_check = function (c) if (GM_CHECK) then GM_CHECK(c); end end };
    end
    add('roe_quest00', 'quest00', 1);
    add('roe_quest01', 'quest01', 0);
    add('roe_stale', 'quest01', 0, true);
    return list;
end
