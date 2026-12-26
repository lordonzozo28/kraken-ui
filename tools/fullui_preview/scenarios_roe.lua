-- scenarios_roe.lua (12-11e roe2): Full UI's own Records of Eminence page (xi_pg_roe) on LIVE-SHAPED data: synthetic
-- packets in the documented layouts (roe_packets.lua) handed to the real decoder (xi_ui_roelive) through stand-ins for
-- the host's xi.game.roe / xi.game.currencies; names, categories, rewards and gates from the game's own DAT data
-- (xi_pg_roe_dat: the generated table here, the files on the phone). The progress and the sparks are made up.
--   roe/real_early_active, roe/real_early_browse   a level 75 Beastmaster alt (9 set, the Tutorial tree, other zones)
--   roe/real_late_active, roe/real_late_browse     late game: all 30 slots, sparks at the cap, the timed one, Unity
--   roe/real_late_confirm                          Remove asks first
--   roe/real_notread                               a malformed 0x111: "Not read on this build", the game's window
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local M = require('xi_pg_roe');
    local RL = require('xi_ui_roelive');
    local HERE = (debug.getinfo(1, 'S').source:match('^@(.*)/') or 'tools/fullui_preview');
    local P = dofile(HERE .. '/roe_packets.lua');
    local ctx = F.ctx;
    local NAME = 'Records of Eminence';
    local S = dofile(HERE .. '/roe_states.lua')(P);
    local list = {};
    local keep_roe, keep_cur;
    local function add(stem, which, setup)
        list[#list + 1] = { name = 'roe/' .. stem, float = true, frames = 3, drawer_model = true, setup = function ()
            MOCK.clock = MOCK.clock + 10;
            MOCK.target_index = 0;
            Fl.cfg.theme = 'dark';
            REG.front, REG.replace, REG.chat_text = nil, nil, nil;
            xi.game = xi.game or {};
            keep_roe, keep_cur = xi.game.roe, xi.game.currencies;
            xi.game.roe, xi.game.currencies = P.host(S[which]);
            RL.reset();
            RL.epoch = function () return S.EPOCH; end
            M.reset();
            ctx.pages[NAME] = ctx.pages[NAME] or M;
            setup();
            Fl.open(NAME, ctx);
        end, teardown = function () Fl.pop = nil; M.reset(); xi.game.roe, xi.game.currencies = keep_roe, keep_cur; RL.reset(); RL.epoch = function () return os.time(); end end };
    end
    add('real_early_active', 'early', function () M.tab = 1; end);
    add('real_early_browse', 'early', function () M.tab = 2; M.top = 3; end);
    add('real_late_active', 'late', function () M.tab = 1; end);
    add('real_late_browse', 'late', function () M.tab = 2; M.top = 9; end);
    add('real_late_confirm', 'late', function () M.tab = 1; M.confirm = { id = 3778 }; end);
    add('real_notread', 'bad', function () M.tab = 1; end);
    -- (roe3) the HUD tracker: the limited-time objective and 3 pinned ones, no page open
    list[#list + 1] = { name = 'roe/tracker', float = true, frames = 3, drawer_model = true, setup = function ()
        MOCK.clock = MOCK.clock + 10;
        Fl.cfg.theme = 'dark';
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        xi.game = xi.game or {};
        keep_roe, keep_cur = xi.game.roe, xi.game.currencies;
        xi.game.roe, xi.game.currencies = P.host(S.early);
        RL.reset();
        RL.epoch = function () return S.EPOCH; end
        Fl.cfg.roe_tracker, Fl.cfg.roe_pins = true, { 12, 488, 16 };
        Fl.pop = nil;
    end, teardown = function () Fl.cfg.roe_tracker, Fl.cfg.roe_pins = false, {}; xi.game.roe, xi.game.currencies = keep_roe, keep_cur; RL.reset(); RL.epoch = function () return os.time(); end end };
    return list;
end
