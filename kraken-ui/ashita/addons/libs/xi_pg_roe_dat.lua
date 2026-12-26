--[[ xi_pg_roe_dat.lua (12-11e roe2): the game's own Records of Eminence data, read at run time from the DATs the game
itself reads for its RoE window. READ ONLY: a file is opened, read and closed; nothing is sent.

  objectives  file 55672 (ROM/307/16.DAT on the 2026-12 client). Every byte rotated (left 3 = right 5 undone, as the
              item DATs). 0x400-aligned records: +0x00 u16 0xE000 | id (12 bits: the id the RoE packets use),
              +0x08 six u32 { repeatable, goal, sparks, exp, capacity, accolades }, +0x20 a d_msg-like entry
              (u32 n, n x (u32 offset, u32 kind), the first offset 4 + 8n): its first text the name.
  categories  file 55673 (ROM/307/24.DAT), rotated the same. 0x1400-byte blocks: u16 0xF200 | id, u32 n, then n x 0x14
              children { u32 child (0xF2xx a category, 0xExxx an objective), u32 gate (byte 3 the kind, bytes 0-2 the
              value) }; the category's name the first text after the children. Gate kinds: 1 the objective <value>
              done first; 4 the zone <value> (where it counts: Combat (Region), Harvesting); 6 Unity; 0 none.
              The root is 0x200 (no name), its category children are the top level in the game's order.

  Reading rules: ~/Git/xoa-fullui/art/roe/tools/roedat.py + roecat.py, the same in both. When the files cannot be
  opened here (a host without xi.res.file_path, a sandboxed install), the generated table xi_pg_roe_names.lua (the
  same data from this machine's install, by art/roe/tools/gen_names.py) stands in. Non-ASCII bytes of a name: '?'.

    local RD = require('xi_pg_roe_dat')
    RD.load() -> DB, from      DB = { obj = { [id] = { name, cat = { top, ..., sub }, cid, nums = {6}, gate = { kind, value },
                                      pre = { objective ids done first (its own and its categories') }, zone = id | nil } },
                                      top = { names }, cats = raw categories }, from 'file' | 'table' | 'sim' | nil (none)
    RD.raw_file() -> { cats, obj, top } read from the DATs (nil, why when not readable)
  The result is cached for the session (RD.reset() drops it). --]]
local RD = { cache = nil, from = nil, why = nil, sim = nil };

RD.FID_OBJ, RD.FID_CAT = 55672, 55673;
RD.ROOT = 0x200;

function RD.path(fid)
    if (xi and xi.res and type(xi.res.file_path) == 'function') then
        local ok, p = pcall(xi.res.file_path, fid);
        if (ok and type(p) == 'string' and p ~= '') then return p; end
    end
    return nil;
end

local byte, char, concat = string.byte, string.char, table.concat;
local ROT = {};
for c = 0, 255 do ROT[c] = (math.floor(c / 32) + (c * 8)) % 256; end   -- (c >> 5 | c << 3) & 0xFF

local function reader(d)
    local function b(o) return ROT[byte(d, o + 1) or 0]; end
    local function u16(o) return b(o) + b(o + 1) * 256; end
    local function u32(o) return b(o) + b(o + 1) * 256 + b(o + 2) * 65536 + b(o + 3) * 16777216; end
    local function text(o, lim)
        local t = {};
        for i = o, math.min(lim, #d) - 1 do
            local c = b(i);
            if (c == 0) then break; end
            t[#t + 1] = (c >= 0x80) and '?' or char(c);
        end
        return concat(t);
    end
    return b, u16, u32, text;
end

local function read_file(fid)
    local p = RD.path(fid);
    if (p == nil) then return nil, 'no path for file ' .. fid; end
    local f = io.open(p, 'rb');
    if (f == nil) then return nil, 'cannot open ' .. p; end
    local d = f:read('*a');
    f:close();
    if (type(d) ~= 'string' or #d < 0x400) then return nil, 'file ' .. fid .. ' too short'; end
    return d;
end

-- the objectives file: { [id] = { name, nums } } (as roedat.records)
function RD.parse_obj(d)
    local _, u16, u32, text = reader(d);
    local out = {};
    for o = 0, #d - 0x41, 0x400 do
        local w = u16(o);
        if (math.floor(w / 4096) == 0xE) then
            local e = o + 0x20;
            local n = u32(e);
            if (n > 0 and n <= 32 and u32(e + 4) == 4 + 8 * n) then
                local name = '';
                local so, kind = u32(e + 4), u32(e + 8);
                if (kind ~= 1) then name = text(e + so + 0x1C, e + so + 0x1C + 2048); end
                local nums = {};
                for i = 0, 5 do nums[i + 1] = u32(o + 8 + 4 * i); end
                out[w % 4096] = { name = name, nums = nums };
            end
        end
    end
    return out;
end

-- the categories file: { [cid] = { n, kids = { { child, gate } }, name } } (as roecat.tree)
function RD.parse_cat(d)
    local b, u16, u32 = reader(d);
    local out = {};
    for o = 0, #d - 8, 0x1400 do
        local w = u16(o);
        local hi = math.floor(w / 256);
        if (hi == 0xF2 or hi == 0xF3) then
            local n = u32(o + 4);
            local kids = {};
            local m = math.min(n, 200);
            for k = 0, m - 1 do
                local c = o + 8 + 0x14 * k;
                kids[#kids + 1] = { u32(c) % 65536, u32(c + 4) };
            end
            -- the name: the first run of 3+ characters (a printable one first) after the children (roecat's regex)
            local name, run = '', {};
            local lim = math.min(o + 0x1400, #d);
            local i = o + 8 + 0x14 * m;
            while (i < lim) do
                local c = b(i);
                if ((c >= 0x20 and c <= 0x7E) or c >= 0x80) and (#run > 0 or (c >= 0x20 and c <= 0x7E)) then
                    run[#run + 1] = (c >= 0x80) and '?' or char(c);
                else
                    if (#run >= 3) then break; end
                    run = {};
                end
                i = i + 1;
            end
            if (#run >= 3) then name = concat(run); end
            out[w % 4096] = { n = n, kids = kids, name = name };
        end
    end
    return out;
end

-- the two files -> the raw form the generated table holds: { cats = { [cid] = { name, parent, gk, gv } },
-- obj = { [id] = { name, cid, nums, gk, gv } }, top = { cid ... } } (gen_names.py's rules, step for step)
function RD.raw_from(dobj, dcat)
    local R, T = RD.parse_obj(dobj), RD.parse_cat(dcat);
    local cats, obj, seen = {}, {}, {};
    local cids = {};
    for cid in pairs(T) do cids[#cids + 1] = cid; end
    table.sort(cids);
    for _, cid in ipairs(cids) do
        for _, kg in ipairs(T[cid].kids) do
            local ch, g = kg[1], kg[2];
            if (not seen[ch]) then
                seen[ch] = true;
                local gk, gv = math.floor(g / 16777216), g % 16777216;
                if (math.floor(ch / 4096) == 0xF and T[ch % 4096]) then
                    cats[ch % 4096] = { T[ch % 4096].name, cid, gk, gv };
                elseif (math.floor(ch / 4096) == 0xE) then
                    local i = ch % 4096;
                    if (R[i] and R[i].name ~= '') then obj[i] = { R[i].name, cid, R[i].nums, gk, gv }; end
                end
            end
        end
    end
    for i, r in pairs(R) do if (r.name ~= '' and obj[i] == nil) then obj[i] = { r.name, 0, r.nums, 0, 0 }; end end
    local top = {};
    for _, kg in ipairs((T[RD.ROOT] or { kids = {} }).kids) do
        local ch = kg[1];
        if (math.floor(ch / 4096) == 0xF and T[ch % 4096]) then top[#top + 1] = ch % 4096; end
    end
    return { cats = cats, obj = obj, top = top };
end

function RD.raw_file()
    local d1, w1 = read_file(RD.FID_OBJ);
    if (d1 == nil) then return nil, w1; end
    local d2, w2 = read_file(RD.FID_CAT);
    if (d2 == nil) then return nil, w2; end
    local ok, raw = pcall(RD.raw_from, d1, d2);
    if (not ok) then return nil, 'read failed: ' .. tostring(raw):sub(1, 120); end
    local n = 0; for _ in pairs(raw.obj) do n = n + 1; end
    if (n < 100 or #raw.top < 3) then return nil, ('only %d objectives, %d top categories'):format(n, #raw.top); end
    return raw;
end

function RD.raw_table()
    local ok, N = pcall(require, 'xi_pg_roe_names');
    if (ok and type(N) == 'table' and type(N.obj) == 'table') then return N; end
    return nil, 'no generated table';
end

-- the raw form -> the page's DB
function RD.build(raw)
    local DB = { obj = {}, top = {}, cats = raw.cats, top_ids = raw.top };
    local function chain(cid)
        local names, pre, zone = {}, {}, nil;
        local guard = 0;
        while (cid and raw.cats[cid] and guard < 16) do
            local c = raw.cats[cid];
            if (c[1] ~= '') then table.insert(names, 1, c[1]); end
            if (c[3] == 1 and c[4] > 0) then pre[#pre + 1] = c[4]; end
            if (c[3] == 4 and zone == nil) then zone = c[4]; end
            cid, guard = c[2], guard + 1;
        end
        return names, pre, zone;
    end
    local memo = {};
    for id, o in pairs(raw.obj) do
        local cid = o[2];
        local m = memo[cid];
        if (m == nil) then local n, p, z = chain(cid); m = { n, p, z }; memo[cid] = m; end
        local pre = {};
        if (o[4] == 1 and o[5] > 0 and o[5] ~= id) then pre[#pre + 1] = o[5]; end
        for _, p in ipairs(m[2]) do if (p ~= id) then pre[#pre + 1] = p; end end
        DB.obj[id] = { name = o[1], cid = cid, cat = m[1], nums = o[3], gate = { o[4], o[5] }, pre = pre,
            zone = (o[4] == 4 and o[5] > 0) and o[5] or nil, unity = (o[4] == 6) or nil };
    end
    for _, cid in ipairs(raw.top) do local c = raw.cats[cid]; if (c and c[1] ~= '') then DB.top[#DB.top + 1] = c[1]; end end
    return DB;
end

-- the DB, from the files when they open, else the generated table; cached. -> DB, from (nil, why: neither)
function RD.load()
    if (RD.cache) then return RD.cache, RD.from; end
    if (RD.sim) then RD.cache, RD.from = RD.build(RD.sim), 'sim'; return RD.cache, RD.from; end
    local raw, why = RD.raw_file();
    local from = 'file';
    if (raw == nil) then
        RD.why_file = why;
        raw, why = RD.raw_table();
        from = 'table';
    end
    if (raw == nil) then RD.why = why; return nil, nil; end
    RD.cache, RD.from = RD.build(raw), from;
    return RD.cache, RD.from;
end

function RD.reset() RD.cache, RD.from, RD.why, RD.why_file = nil, nil, nil, nil; end

return RD;
