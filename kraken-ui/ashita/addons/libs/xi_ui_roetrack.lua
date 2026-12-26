--[[ xi_ui_roetrack.lua (12-11e roe3): the Records of Eminence tracker on the HUD. OFF by default (Customize
"Records of Eminence tracker", cfg.roe_tracker; /fullui roe tracker on | off).

  What: the limited-time objective (its countdown: the 4-hour JST block) and 1-3 objectives pinned from the RoE page
  (a pin on each set row; cfg.roe_pins, ids), each a line: name, n / goal and a thin bar. Only from what xi_ui_roelive
  read and checked: the active list not read, nothing is drawn (never a number of ours).
  Where: placed by xi_ui_float (F.draw_roetrack) clear of this frame's HUD and last frame's (the avoid list) and of the
  game's kept windows (F.kept); not under a sheet, a talk, a cutscene, typing or a lifted window. Touches: one tap on
  it opens the RoE page; nothing else.

  local RT = require('xi_ui_roetrack')
  RT.rows() -> { { id, name, progress, goal, timed, ends } } (empty: nothing to draw)
  RT.size(compact) -> w, h      RT.draw(dl, x, y, w, rows, now_epoch)
  RT.pin(cfg, id) -> true | false, why     RT.unpin(cfg, id)     RT.pinned(cfg, id)
--]]
local K = require('xi_ui_ios');
local RL = require('xi_ui_roelive');

local RT = { MAX_PINS = 3, ROW = 30, PAD = 6 };

local function cfg_of() local F = package.loaded['xi_ui_float']; return F and F.cfg or {}; end

function RT.on() return cfg_of().roe_tracker == true; end

function RT.pinned(cfg, id) for _, p in ipairs((cfg or cfg_of()).roe_pins or {}) do if (p == id) then return true; end end return false; end

function RT.pin(cfg, id)
    cfg = cfg or cfg_of();
    if (RT.pinned(cfg, id)) then return true; end
    local s = RL.state();
    local on = false; for _, a in ipairs(s.active or {}) do if (a.id == id) then on = true; end end
    if (not on) then return false, 'Not set'; end
    cfg.roe_pins = cfg.roe_pins or {};
    -- (pins of objectives no longer set give their place)
    local keep = {};
    for _, p in ipairs(cfg.roe_pins) do for _, a in ipairs(s.active or {}) do if (a.id == p) then keep[#keep + 1] = p; end end end
    if (#keep >= RT.MAX_PINS) then cfg.roe_pins = keep; return false, ('%d pinned at most'):format(RT.MAX_PINS); end
    keep[#keep + 1] = id;
    cfg.roe_pins = keep;
    return true;
end

function RT.unpin(cfg, id)
    cfg = cfg or cfg_of();
    local keep = {};
    for _, p in ipairs(cfg.roe_pins or {}) do if (p ~= id) then keep[#keep + 1] = p; end end
    cfg.roe_pins = keep;
end

function RT.rows()
    local s = RL.state();
    local DB = RL.db();
    if (DB == nil or not s.parts.active.ok) then return {}; end
    local out = {};
    local function row(id, p, timed)
        local r = DB.obj[id];
        if (r == nil) then return; end
        out[#out + 1] = { id = id, name = r.name, progress = p, goal = r.nums[2] or 0, timed = timed };
    end
    if (s.timed) then row(s.timed.id, s.timed.progress, true); end
    local n = 0;
    for _, p in ipairs(cfg_of().roe_pins or {}) do
        for _, a in ipairs(s.active or {}) do
            if (a.id == p and n < RT.MAX_PINS) then row(a.id, a.progress, false); n = n + 1; end
        end
    end
    return out;
end

function RT.size(compact, nrows) return compact and 206 or 236, RT.PAD * 2 + RT.ROW * (nrows or 1); end

local function countdown(secs)
    secs = math.max(0, math.floor(secs or 0));
    local h, m = math.floor(secs / 3600), math.floor(secs % 3600 / 60);
    if (h > 0) then return ('%dh %02dm'):format(h, m); end
    return ('%dm'):format(m);
end
RT.countdown = countdown;

-- the capsule: no zone here (xi_ui_float makes its one tap zone over the rect)
function RT.draw(dl, x, y, w, rows, t)
    t = t or RL.epoch();
    local C, T = K.C, K.T;
    local h = RT.PAD * 2 + RT.ROW * #rows;
    K.rect(dl, x, y, w, h, K.fade(C.surface or C.grouped, 0.88), 12);
    local yy = y + RT.PAD;
    for _, r in ipairs(rows) do
        local cnt = (r.goal > 0) and ('%d/%d'):format(r.progress, r.goal) or tostring(r.progress);
        local right = r.timed and (cnt .. '  ' .. countdown(RL.timed_ends(t) - t)) or cnt;
        local rw = K.tw(right, T.caption);
        local lx = x + 10;
        if (r.timed) then K.glyph(dl, 'bolt', lx + 5, yy + 8, 11, C.orange, 1.6); lx = lx + 14; end
        K.text(dl, lx, yy + 1, T.caption, C.label, K.fit(r.name, T.caption, w - 20 - (lx - x - 10) - rw - 8, 'semibold'), 'semibold');
        K.text(dl, x + w - 10 - rw, yy + 1, T.caption, r.timed and C.orange or C.label2, right);
        local done = r.goal > 0 and r.progress >= r.goal;
        K.bar(dl, x + 10, yy + 20, w - 20, 3, (r.goal > 0) and (r.progress / r.goal) or 0, done and C.green or (r.timed and C.orange or C.tint));
        yy = yy + RT.ROW;
    end
    return { x, y, w, h };
end

return RT;
