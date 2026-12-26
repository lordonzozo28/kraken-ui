-- scenarios_flat.lua (r17f2): the band in a fight with its weapon skills' TP rings at 500, 1500, 2500 and 3000 TP
-- (the three laps: gold to 1000, a second colour to 2000, a third to 3000), in Dark glass, FFXI blue and Light glass.
-- States: flat/band_tp<tp>_<theme>. Preview tooling only (render_flat.py draws them into preview/r17f2/flat).
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local Dk = require('xi_ui_dock');
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    local list = {};
    local function base(tp, theme)
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo, MOCK.alliance_on = false, false;
        MOCK.my_status, MOCK.target_index = 1, 210;
        MOCK.castpct, MOCK.pool_on = nil, false;
        MOCK.main_job, MOCK.sub_job = 1, 12;   -- WAR/SAM: weapon skills on the band's first row
        MOCK.members[0].job = 1;
        MOCK.members[0].tp = tp;
        F.Toast.queue = {};
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles, Fl.combat = nil, nil, false, {}, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.drawer_open, Fl.cfg.band_pin, Fl.cfg.hinted, Fl.cfg.band_labels = false, false, true, true;
        Fl.band_full = true;
        Fl.combat_out, Fl.cfg.combat_pin = false, false;
        Dk.board.edit, Dk.board.query, Dk.board.page = false, '', 1;
        K.scroll_reset('fu_band_grid'); K.scroll_reset('fu_band_row');
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        G.mobs_invalidate();
        ctx.casting, ctx.chain = {}, nil;
        Fl.cfg.theme = theme;
    end
    local function undo()
        MOCK.main_job, MOCK.sub_job = 4, 5; MOCK.members[0].job = 4; MOCK.members[0].tp = 640;
        Fl.band_full = false; Fl.cfg.theme = nil; Dk.board.page = nil;
    end
    for _, th in ipairs({ 'dark', 'ffxi', 'light' }) do
        for _, tp in ipairs({ 500, 1500, 2500, 3000 }) do
            list[#list + 1] = { name = ('flat/band_tp%d_%s'):format(tp, th), float = true, frames = 3, real_band = true, theme = th,
                setup = function () base(tp, th); end, teardown = undo };
        end
    end
    return list;
end
