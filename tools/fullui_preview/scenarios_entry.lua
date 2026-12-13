-- scenarios_entry.lua (r17f integrator): the typing route for sheets (F.text_entry): a window's text field picked,
-- the game's input line up, the compose bar showing the field's label (no chat channel) and its placeholder; run.lua's
-- "text entry check" asserts the pick, the label and that Send is the game's Enter.
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Fl = require('xi_ui_float');
    local list = {};
    for _, c in ipairs({ { 'scname', 3, 'Name', 'A name to search', '' }, { 'sccomite', 2, 'Comment', 'Search comments', 'Look' } }) do
        list[#list + 1] = { name = 'v20/entry_' .. c[1], float = true, frames = 3, entry = c,
            setup = function (scr)
                base_sc.setup(scr);
                REG.front = c[1];
                Fl.text_entry(c[2], { label = c[3], placeholder = c[4], window = c[1] });
                REG.front = 'inline'; REG.chat_text = c[5];   -- (the game opened its input line)
            end,
            teardown = function () REG.front, REG.chat_text = nil, nil; Fl.entry = nil; end };
    end
    return list;
end
