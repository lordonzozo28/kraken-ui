-- xi_ui_spellfav.lua (pg-macro): the player's starred spells, per job, for the Magic page (xi_ui_actions).
-- Kept in the float layer's cfg (F.cfg.spell_favs = { [job] = { [family] = true } }), saved with F.save, the same file
-- as the pins and the tray (config/addons/fullui/<character>.lua). A star is a spell family ("Cure", "Fire"), so a new
-- tier learned is starred with it. Nothing here casts.
--   SF.job()            the main job's short name ('WHM'), '' when not known
--   SF.is(fam), SF.toggle(fam), SF.count()
local G = require('xi_ui_game');

local SF = {};

local function float() return package.loaded['xi_ui_float']; end
local mem = {};   -- (no float layer: the stars for the session only)

function SF.store()
    local F = float();
    if (F and type(F.cfg) == 'table') then
        if (type(F.cfg.spell_favs) ~= 'table') then F.cfg.spell_favs = {}; end
        return F.cfg.spell_favs, F;
    end
    return mem, nil;
end

function SF.job()
    if (SF.job_override) then return SF.job_override; end   -- (tests)
    local ok, p = pcall(G.player);
    return (ok and type(p) == 'table' and type(p.job) == 'string') and p.job or '';
end

local function set_for(create)
    local st = SF.store();
    local j = SF.job();
    if (j == '') then return nil; end
    if (st[j] == nil and create) then st[j] = {}; end
    return st[j];
end

function SF.is(fam) local s = set_for(false); return s ~= nil and s[fam] == true; end

function SF.count()
    local s = set_for(false);
    local n = 0;
    for _, v in pairs(s or {}) do if (v == true) then n = n + 1; end end
    return n;
end

-- on / off; saved at once (a star is a choice the player made: it must survive a restart)
function SF.toggle(fam)
    local s = set_for(true);
    if (s == nil or type(fam) ~= 'string' or fam == '') then return nil; end
    if (s[fam]) then s[fam] = nil; else s[fam] = true; end
    local _, F = SF.store();
    if (F and F.save) then pcall(F.save, F.ctx); end
    return s[fam] == true;
end

return SF;
