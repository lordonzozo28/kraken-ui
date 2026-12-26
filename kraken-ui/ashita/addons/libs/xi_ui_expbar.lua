--[[
  xi_ui_expbar -- (r17p, Onzozo 9 Dec: "I also don't have like my EXP progress marker anywhere") what the character is
  progressing, as a thin bar along the bottom of the home capsule (xi_ui_float draw_home), always there in the game;
  a long press on the capsule shows the numbers.

  From the player's own data only (Ashita's IPlayer through host/addons/lua/ashita_memory.lua, player_t's fields),
  never an estimate. Which bar, in order:
    limit    limit mode on (IsLimitModeEnabled): limit points toward the next merit point (10,000 each, the game's
             fixed rule), merits held / the cap (MeritPoints / MeritPointsMax)
    ep       level 99 and the main job is the mastered job (MasteryJob) with exemplar points to go
             (MasteryExp / MasteryExpNeeded, master level from GetJobMasterLevel)
    cp       level 99 and job points open for the main job (any capacity, job points or points spent):
             capacity points toward the next job point (30,000 each, the game's fixed rule)
    exp      everything else: ExpCurrent / ExpNeeded (a level 75 character's plain EXP bar)
  A field the client does not fill reads 0: that bar is not chosen (no bar is drawn from guesses).

    local EB = require('xi_ui_expbar')
    local st = EB.read(player)       -- the state (nil: nothing to show)
    EB.frac(st)                      -- 0..1
    EB.line(st)                      -- "Lv.75 BST  12,345 / 34,000 EXP"
    EB.draw(dl, x, y, w, h, st, now, still)   -- the bar, its fill eased on a gain (flat, no shine)
--]]

local K = require('xi_ui_ios');

local EB = {};
EB.LP_PER_MERIT = 10000;   -- the game's own: 10,000 limit points make a merit point
EB.CP_PER_JP = 30000;      -- the game's own: 30,000 capacity points make a job point
EB.EASE = 0.45;            -- s: the fill catching up on a gain

local JOBS = { 'WAR', 'MNK', 'WHM', 'BLM', 'RDM', 'THF', 'PLD', 'DRK', 'BST', 'BRD', 'RNG', 'SAM', 'NIN', 'DRG', 'SMN', 'BLU', 'COR', 'PUP', 'DNC', 'SCH', 'GEO', 'RUN' };

local function call(o, m, ...)
    if (o == nil or o[m] == nil) then return nil; end
    local ok, v = pcall(o[m], o, ...);
    if (not ok) then return nil; end
    return v;
end
local function num(v) return tonumber(v) or 0; end

-- the state from an IPlayer (or a table with the same Get* methods: the checks' mocks)
function EB.read(p)
    if (p == nil) then return nil; end
    local job = num(call(p, 'GetMainJob'));
    local lvl = num(call(p, 'GetMainJobLevel'));
    if (job <= 0 or lvl <= 0) then return nil; end
    local st = { job = JOBS[job] or '?', jobid = job, lvl = lvl };
    st.merits, st.merit_max = num(call(p, 'GetMeritPoints')), num(call(p, 'GetMeritPointsMax'));
    if (call(p, 'GetIsLimitModeEnabled') == true) then
        st.mode, st.cur, st.need = 'limit', num(call(p, 'GetLimitPoints')), EB.LP_PER_MERIT;
        return st;
    end
    if (lvl >= 99) then
        local mj, mneed = num(call(p, 'GetMasteryJob')), num(call(p, 'GetMasteryExpNeeded'));
        if (mj == job and mneed > 0) then
            st.mode, st.cur, st.need = 'ep', num(call(p, 'GetMasteryExp')), mneed;
            st.ml = num(call(p, 'GetJobMasterLevel', job));
            return st;
        end
        local cp, jp, spent = num(call(p, 'GetCapacityPoints', job)), num(call(p, 'GetJobPoints', job)), num(call(p, 'GetJobPointsSpent', job));
        if (cp + jp + spent > 0) then
            st.mode, st.cur, st.need, st.jp, st.jp_spent = 'cp', cp, EB.CP_PER_JP, jp, spent;
            return st;
        end
    end
    local need = num(call(p, 'GetExpNeeded'));
    if (need <= 0) then return nil; end
    st.mode, st.cur, st.need = 'exp', num(call(p, 'GetExpCurrent')), need;
    return st;
end

function EB.frac(st)
    if (st == nil or (st.need or 0) <= 0) then return 0; end
    return math.max(0, math.min(1, st.cur / st.need));
end

local function fmt(n)
    local s = tostring(math.floor(n or 0));
    return (s:reverse():gsub('(%d%d%d)', '%1,'):reverse():gsub('^,', ''));
end
EB.fmt = fmt;
EB.UNIT = { exp = 'EXP', limit = 'limit points', cp = 'capacity points', ep = 'exemplar points' };
EB.COL = { exp = 'teal', limit = 'purple', cp = 'blue', ep = 'pink' };

-- the numbers, one line (and a second for the extras)
function EB.line(st)
    if (st == nil) then return '', ''; end
    local head = ('Lv.%d %s'):format(st.lvl, st.job);
    if (st.mode == 'ep' and (st.ml or 0) > 0) then head = head .. (' ML%d'):format(st.ml); end
    local a = ('%s  %s / %s %s'):format(head, fmt(st.cur), fmt(st.need), EB.UNIT[st.mode] or '');
    local b = '';
    if (st.mode == 'limit') then b = ('Merit points %d / %d'):format(st.merits or 0, st.merit_max or 0);
    elseif (st.mode == 'cp') then b = ('Job points %s (spent %s)'):format(fmt(st.jp), fmt(st.jp_spent)); end
    return a, b;
end

-- the bar; the fill eases up on a gain, jumps on a drop (a level, a merit, a job point: a new bar) or a change of bar
local shown = { f = nil, mode = nil, lvl = nil, from = 0, to = 0, at = 0 };
function EB.reset() shown = { f = nil, mode = nil, lvl = nil, from = 0, to = 0, at = 0 }; end
function EB.shown_frac(st, now, still)
    local f = EB.frac(st);
    if (shown.f == nil or still or st.mode ~= shown.mode or st.lvl ~= shown.lvl or f < shown.to) then
        shown.f, shown.from, shown.to, shown.at, shown.mode, shown.lvl = f, f, f, now, st.mode, st.lvl;
        return f;
    end
    if (f > shown.to) then shown.from, shown.to, shown.at = shown.f, f, now; end
    local u = math.min(1, (now - shown.at) / EB.EASE);
    u = 1 - (1 - u) * (1 - u);   -- (ease out)
    shown.f = shown.from + (shown.to - shown.from) * u;
    return shown.f;
end

function EB.draw(dl, x, y, w, h, st, now, still)
    if (st == nil or w <= 0) then return nil; end
    local C = K.C;
    local f = EB.shown_frac(st, now or 0, still);
    local tone = C[EB.COL[st.mode] or 'teal'] or C.tint;
    K.rect(dl, x, y, w, h, K.alpha(C.label3 or C.label2, 90), h * 0.5);
    if (f > 0) then K.rect(dl, x, y, math.max(h, w * f), h, tone, h * 0.5); end
    return { x, y, w, h, f = f };
end

return EB;
