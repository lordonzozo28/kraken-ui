--[[
  xi_tp -- the TP bonus stripe (addons/libs/xi_tp.lua), meleeband's: weapon skills count your TP
  plus the TP Bonus of the weapons in hand, and Moonshade Earring's +250 where the job's weapon
  skill sets wear it. The bar shows your TP, then a striped extension for the bonus.

    T.BONUS[weapon] -> TP bonus
    T.bonus(main, sub, range, moonshade) -> number
    T.text(tp, bonus) -> 'TP 1200+250' or 'TP 1200'
    T.stripe(dl, bx, by, bw, tp, bonus, now)   the striped extension, drawn over a 6 px TP bar
--]]

require('common');
local imgui = require('imgui');
local skin  = require('xi_skin');
local rgba  = skin.rgba;

local T = {};
T.BONUS = { ['Godhands'] = 500, ['Fusetto +2'] = 1000, ['Centovente'] = 1000, ['Thibron'] = 1000 };
-- the Aeonic weapons (TP Bonus +500 each)
for _, n in ipairs({ 'Aeneas', 'Sequence', 'Lionheart', 'Tri-edge', 'Chango', 'Anguta', 'Trishula', 'Heishi Shorinken',
    'Dojikiri Yasutsuna', 'Tishtrya', 'Khatvanga', 'Fail-Not', 'Fomalhaut' }) do T.BONUS[n] = 500; end
T.MOONSHADE = 250;

function T.bonus(main, sub, range, moonshade)
    return (T.BONUS[main or ''] or 0) + (T.BONUS[sub or ''] or 0) + (T.BONUS[range or ''] or 0) + (moonshade and T.MOONSHADE or 0);
end

function T.text(tp, bonus)
    if ((bonus or 0) > 0) then return ('TP %d+%d'):format(tp, bonus); end
    return ('TP %d'):format(tp);
end

function T.stripe(dl, bx, by, bw, tp, bonus, now)
    if ((bonus or 0) <= 0 or tp >= 3000) then return; end
    local x0 = bx + math.floor(bw * math.min(1, tp / 3000));
    local x1 = bx + math.floor(bw * math.min(1, (tp + bonus) / 3000));
    if (x1 <= x0) then return; end
    dl:AddRectFilled({ x0, by }, { x1, by + 6 }, rgba(255, 226, 140, 110), 0);
    imgui.PushClipRect({ x0, by }, { x1, by + 6 }, true);
    local off = ((now or os.clock()) * 12) % 6;
    for sx = x0 - 6 + off, x1, 6 do dl:AddLine({ sx, by + 6 }, { sx + 6, by }, rgba(255, 250, 220, 200), 1.5); end
    imgui.PopClipRect();
end

return T;
