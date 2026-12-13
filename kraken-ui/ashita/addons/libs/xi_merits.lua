--[[ xi_merits.lua (packets lane): merit points and job points, read from the server's own packets and spent with the
client's own 0x0BE / 0x0BF (Onzozo approved "merit and job point spending, with a two-tap confirm", 2026-12-08).

Where: only in a Mog House, as the game's own menu (the server checks it too). Read, not assumed: the server's last
full merit list (0x08C) since the last zone carried "next" costs, which it sends only in a Mog House (LandSandBoat
0x08c_merit.cpp: outside one every "next" is 0).

    M.on_packet(dir, id, data, injected)
    M.in_mog_house()            true, or false + why
    M.merits()                  { { cat, rows = { { id, name, count, next } } } } in the game's order, only merits the
                                server listed (the ones this character has)
    M.points()                  { merits = n, limit = n } as the server last said (0x063 type 2), or from memory
    M.raise(id) / M.lower(id)   one 0x0BE; true or false + why
    M.jp(job)                   { { pt, name, level, next } } for a job (0x08D, sent after the game asks with 0x0C0)
    M.jp_info(job)              { cp, jp, spent } (0x063 type 5)
    M.ask_jp()                  one 0x0C0 (what the game sends when its Job Points menu opens), once a zone
    M.spend_jp(job, pt)         one 0x0BF; true or false + why

Packets (two references each: LandSandBoat c2s/s2c headers, atom0s XiPackets; Windower fields.lua a third):
  out 0x0BE  0x04 Kind 3 (edit), 0x05 1 raise / 0 lower, 0x06 Param2 u16, 0x08 u32 0.
             Param2 = the merit's index / 2: LandSandBoat, which runs the retail client, reads `Merit(Param2 << 1)`;
             atom0s calls it "merit index". So the first send is checked: the server's single-merit answer (0x08C,
             count 1) must name the merit we meant (its index, or index + 1 when it went to 0); if not, M.broken
             stops every later merit send and says which merit changed (a merit can be lowered back in the same menu).
  out 0x0BF  0x04 Index u16 = job * 32 + point (Windower: bits 5 type + 11 job; LandSandBoat / atom0s jobpoint_t).
  out 0x0C0  no body: asks for the job point list.
  in  0x08C  0x04 count u16, 0x06 pad, then count x { index u16, next u8, count u8 }
  in  0x08D  0x04 64 x u32: index 5 bits, job 11 bits, next 10 bits, level 6 bits
  in  0x063  0x04 type u16: 2 merits (0x08 limit points u16, 0x0A merit points: low 7 bits), 5 job points (from 0x0C:
             per job 0-23 { capacity u16, job points u16, spent u16 })
--]]
local S = require('xi_ui_send');
local D = require('xi_merit_data');
local okG, G = pcall(require, 'xi_ui_game');
if (not okG) then G = nil; end

local M = { list = {}, mh = false, full_at = nil, pts = nil, jps = {}, jpi = {}, asked_jp = false, check = nil, broken = nil, flog = nil, sim = nil };
M.CHECK_WAIT = 5;

local function u8(s, o) return s:byte(o + 1) or 0; end
local function u16(s, o) return u8(s, o) + u8(s, o + 1) * 256; end
local function u32(s, o) return u16(s, o) + u16(s, o + 2) * 65536; end
local function note(s) if (M.flog) then pcall(M.flog, 'merits: ' .. s); end end
local function clock() if (xi and xi.clock) then return xi.clock(); end return os.clock(); end

-- names by index
local NAME, CAT = {}, {};
for _, c in ipairs(D.merits) do for _, r in ipairs(c.list) do NAME[r[1]] = r[2]; CAT[r[1]] = c.cat; end end
M.NAME = NAME;

local function single_answer(idx, cnt)
    local c = M.check;
    if (c == nil) then return; end
    local ok = (idx == c.id) or (idx == c.id + 1);
    if (ok) then
        M.verified = true;
        note(('checked: %s answered (count %d)'):format(NAME[c.id] or c.id, cnt));
    else
        M.broken = ('Sent for %s, but the game changed %s. Lower it back in the game\'s menu; merit sends are off.'):format(
            NAME[c.id] or tostring(c.id), NAME[idx - idx % 2] or tostring(idx));
        note('MISMATCH: ' .. M.broken);
    end
    M.check = nil;
end

function M.on_packet(dir, id, data, injected)
    if (type(data) ~= 'string' or dir ~= 'in') then return; end
    if (id == 0x08C and #data >= 8) then
        local n = u16(data, 4);
        local any_next = false;
        for i = 0, n - 1 do
            local o = 8 + i * 4;
            if (o + 4 > #data) then break; end
            local idx, nx, cnt = u16(data, o), u8(data, o + 2), u8(data, o + 3);
            if (idx > 0) then
                local base = idx - idx % 2;
                if (idx % 2 == 1) then M.list[base] = { next = nx, count = 0 };
                else M.list[base] = { next = nx, count = cnt }; end
                if (nx > 0) then any_next = true; end
                if (n == 1) then single_answer(idx, cnt); end
            end
        end
        if (n > 1) then
            -- a full list (5 packets of up to 61): any "next" above 0 since the zone means a Mog House
            if (any_next) then M.mh = true; end
            M.full_at = clock();
        end
    elseif (id == 0x08D and #data >= 8) then
        for o = 4, #data - 4, 4 do
            local lo, hi = u16(data, o), u16(data, o + 2);
            local job, pt = math.floor(lo / 32), lo % 32;
            if (job >= 1 and job <= 22) then
                M.jps[job] = M.jps[job] or {};
                M.jps[job][pt] = { next = hi % 1024, level = math.floor(hi / 1024) };
            end
        end
    elseif (id == 0x063 and #data >= 8) then
        local t = u16(data, 4);
        if (t == 2 and #data >= 0x0C) then
            M.pts = { limit = u16(data, 8), merits = u16(data, 0x0A) % 128, at = clock() };
        elseif (t == 5) then
            for j = 0, 23 do
                local o = 0x0C + j * 6;
                if (o + 6 <= #data) then M.jpi[j] = { cp = u16(data, o), jp = u16(data, o + 2), spent = u16(data, o + 4) }; end
            end
        end
    elseif (id == 0x00A) then
        M.mh, M.full_at, M.asked_jp = false, nil, false;
    end
end

function M.in_mog_house()
    if (M.sim and M.sim.mh ~= nil) then return M.sim.mh, M.sim.mh and nil or 'Only in a Mog House'; end
    if (M.full_at == nil) then return false, 'Open the merit list in your Mog House'; end
    if (not M.mh) then return false, 'Only in a Mog House'; end
    return true;
end

function M.points()
    if (M.pts) then return M.pts; end
    if (G and G.player) then local ok, p = pcall(G.player); if (ok and p) then return { merits = p.merits, limit = p.limit }; end end
    return { merits = 0, limit = 0 };
end

function M.merits()
    local out = {};
    for _, c in ipairs(D.merits) do
        local rows = {};
        for _, r in ipairs(c.list) do
            local st = M.list[r[1]];
            if (st) then rows[#rows + 1] = { id = r[1], name = r[2], count = st.count, next = st.next }; end
        end
        if (#rows > 0) then out[#out + 1] = { cat = c.cat, rows = rows }; end
    end
    return out;
end

local function edit(id, up)
    local ok, why = M.in_mog_house();
    if (not ok) then return false, why; end
    if (M.broken) then return false, 'Merit sends are off (see the note)'; end
    if (M.check and clock() - M.check.at < M.CHECK_WAIT) then return false, 'Waiting for the game'; end
    local st = M.list[id];
    if (NAME[id] == nil or st == nil or id % 2 == 1) then return false, 'Unknown merit'; end
    if (up) then
        if (st.next == 0) then return false, 'At its cap'; end
        if (M.points().merits < st.next) then return false, ('Needs %d merit point%s'):format(st.next, st.next == 1 and '' or 's'); end
    elseif (st.count == 0) then return false, 'Nothing to lower'; end
    local sent, w = S.send('merits', 0x0BE, S.le(3, 1) .. S.le(up and 1 or 0, 1) .. S.le(id / 2, 2) .. S.le(0, 4));
    if (not sent) then return false, 'Not sent: ' .. tostring(w); end
    M.check = { id = id, at = clock(), up = up };
    note(('%s %s (index %d, param %d)'):format(up and 'raise' or 'lower', NAME[id], id, id / 2));
    return true;
end
function M.raise(id) return edit(id, true); end
function M.lower(id) return edit(id, false); end

function M.jp(job)
    local names = D.jp[job] or {};
    local st = M.jps[job] or {};
    local out = {};
    for pt = 0, 31 do
        if (names[pt]) then
            local s = st[pt];
            out[#out + 1] = { pt = pt, name = names[pt], level = s and s.level, next = s and s.next };
        end
    end
    return out;
end
function M.jp_info(job) return M.jpi[job]; end

function M.ask_jp()
    if (M.asked_jp) then return false; end
    if (not M.in_mog_house()) then return false; end
    local sent = S.send('merits', 0x0C0, '');
    M.asked_jp = sent;
    return sent;
end

-- (r17k review) job point spends were OFF for want of a second reference. (warps guard round) Now read: LandSandBoat
-- src/map/job_points.h JobPointsCategoryIndexByJpType(jp) = jp >> 5 (the job, 1-22), JobPointTypeIndex(jp) = jp & 0x1F
-- (the point, 0-9), and 0x0bf_job_points_spend.cpp casts Index straight to xi::JobPoint, Mog House only, main job only
-- (job_points.cpp: MJob == the category). Agrees with Windower's fields.lua (Type bit[5], Job bit[11]). M.JP_OFF stays as
-- the switch.
M.JP_OFF = false;
function M.spend_jp(job, pt)
    if (M.JP_OFF) then return false, 'Not in this build yet'; end
    local ok, why = M.in_mog_house();
    if (not ok) then return false, why; end
    local names = D.jp[job];
    if (names == nil or names[pt] == nil) then return false, 'Unknown job point'; end
    local s = M.jps[job] and M.jps[job][pt];
    if (s == nil) then return false, 'Not read yet'; end
    if (s.next == 0) then return false, 'At its cap'; end
    local info = M.jpi[job];
    if (info and info.jp < s.next) then return false, ('Needs %d job points'):format(s.next); end
    local sent, w = S.send('merits', 0x0BF, S.le(job * 32 + pt, 2) .. '\0\0');
    if (not sent) then return false, 'Not sent: ' .. tostring(w); end
    note(('spend job point %s %s (index %d)'):format(D.jp[job].job, names[pt], job * 32 + pt));
    return true;
end

return M;
