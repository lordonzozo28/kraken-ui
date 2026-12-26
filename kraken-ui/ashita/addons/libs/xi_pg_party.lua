-- xi_pg_party.lua (group pack): the Party page in the one frame (xi_ui_page), the party and the alliance as a player
-- uses them in a group fight. Data: xi_ui_group (memory and packets; nothing opens a game window).
--   The list: the party (you first): job, name, HP / MP / TP, status icons (debuffs first, underlined red); the
--   alliance's other parties as slimmer rows. A member's capsule is the one tap that fits (xi_ui_group.suggest: a Raise
--   for KO, the debuff's -na / Cursna / Erase, the Cure tier that covers the lost HP, Curaga with two or more low): it
--   casts on that member at once (/ma "Cure IV" <p2>), never the game's sub-target cursor. A tap on a row targets the
--   member; a long press (or the chevron) opens the member.
--   Then: the treasure pool (when it has items), quick phrases to the party (a tap says it in /p), the party's actions
--   (join / invite / leader / sync / remove / leave, as the float layer had them), Trusts.
--   A member: their status with the time left where it is known ("~" for the party's own casts: base durations), the
--   one tap, every spell that can go on them now (healing first; MP short greyed), Target and Tell.
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local Grp = require('xi_ui_group');
local Fr = require('xi_ui_frames');
local C = K.C;
local okArt, Art = pcall(require, 'xi_ui_art');
if (not okArt) then Art = nil; end

local P = { view = nil, armed = nil };

local function frames(ctx)
    local ok, g = pcall(Grp.frames, ctx);
    if (ok and type(g) == 'table') then return g; end
    return { { label = 'Party', members = {} } };
end

local function find(ctx, name)
    for _, g in ipairs(frames(ctx)) do for _, m in ipairs(g.members) do if (m.name == name) then return m; end end end
    return nil;
end

local function float() return package.loaded['xi_ui_float']; end

-------------------------------------------------------------------------------- the list

local ROW_P, ROW_A = 64, 44;

local function draw_member(dl, x, y, w, h, row)
    local m = row.member;
    local T = K.T;
    local right = x + w;
    local vis = row.clip == nil or (y >= row.clip[1] - 1 and y + h <= row.clip[2] + 1);
    -- (hot-chat2: no function by a hold alone) the chevron at the row's end: a tap opens the member, as the hold
    row.chev = vis and { right - 36, y, 36 + 8, h } or nil;
    K.glyph(dl, 'chevron_r', right - 8, y + h * 0.5, 12, C.label3, 2);
    right = right - 26;
    if (m.sug) then
        local cw, _, rect = Fr.cap(dl, vis and row.z or {}, right, y + (h - 28) * 0.5, 28, m.sug, { size = 13 });
        row.cap = vis and rect or nil;
        right = right - cw - 10;
    else row.cap = nil; end
    local a = m.away and 0.45 or 1;
    local pct = m.dead and 'KO' or (math.floor((m.hpp or 0) * 100 + 0.5) .. '%');
    local low = m.dead or (m.hpp or 1) < 0.5;
    local pw = K.tw(pct, T.footnote, 'semibold');
    local big = h >= ROW_P;
    local ny = big and (y + 7) or (y + 5);
    K.text(dl, x, ny, T.body, K.fade(C.label, a), K.fit(m.name or '?', T.body, right - x - pw - 10, 'semibold'), 'semibold');
    K.text_r(dl, right, ny + 2, T.footnote, low and C.red or K.fade(C.label2, a), pct, 'semibold');
    local by = ny + T.body + 5;
    K.bar(dl, x, by, right - x, 4, m.hpp or 0, K.fade(K.hp_col(m.hpp or 0), a));
    if (big) then
        local half = (right - x - 6) * 0.5;
        K.bar(dl, x, by + 7, half, 2.5, m.mpp or 0, K.fade(C.tint, a));
        K.bar(dl, x + half + 6, by + 7, half, 2.5, math.min(1, (m.tp or 0) / 1000), K.fade(K.tp_col(m.tp), a));
        Fr.icons(dl, m.buffs, x, by + 14, right - x, 14, { gap = 3 });
    elseif (m.buffs and #m.buffs > 0) then
        Fr.icons(dl, m.buffs, x, by + 7, right - x, 11, { gap = 2, max = 8 });
    end
end

-- the quick phrases as wrapped chips: their rects for the taps
local function phrase_layout(ctx, w)
    local cfg = (float() and float().cfg) or {};
    local fs = K.T.footnote;
    local cx, cy, h = 0, 0, 32;
    local out = {};
    for i, p in ipairs(Grp.phrases(cfg)) do
        local cw = math.min(w, K.tw(p, fs, 'semibold') + 24);
        if (cx > 0 and cx + cw > w) then cx, cy = 0, cy + h + 8; end
        out[i] = { text = p, x = cx, y = cy, w = cw, h = h };
        cx = cx + cw + 8;
    end
    return out, cy + h;
end

local function list_sections(ctx, w)
    local groups = frames(ctx);
    local secs = {};
    local party = groups[1].members;
    local prow = {};
    for _, m in ipairs(party) do
        prow[#prow + 1] = { key = 'm:' .. m.name, member = m, job = m.job, isz = 26, h = ROW_P, draw = draw_member };
    end
    if (#prow == 0) then prow[1] = { title = 'Not in a party', title_col = C.label2 }; end
    secs[1] = { header = ('Party %d/6'):format(#party), rows = prow };   -- (1211d polish: real content only, no hint lines)
    for gi = 2, #groups do
        local g = groups[gi];
        local ar = {};
        for _, m in ipairs(g.members) do ar[#ar + 1] = { key = 'm:' .. m.name, member = m, job = m.job, isz = 22, h = ROW_A, draw = draw_member }; end
        secs[#secs + 1] = { header = g.label, rows = ar };
    end
    -- (r17r, Onzozo: "I can't just release an individual trust") each trust of yours: Release (a tap arms it, a second
    -- within 3 s sends the game's /returnfaith <name>), then Release all (/returnfaith all)
    local trows = {};
    for _, m in ipairs(party) do
        if (G.is_trust(m)) then
            local key = 'refa:' .. tostring(m.name);
            local armed = P.armed and P.armed.key == key and G.now() < P.armed.t;
            trows[#trows + 1] = { key = key, title = armed and ('Tap again to release ' .. m.name) or ('Release ' .. m.name), title_col = armed and C.red or nil,
                icon = 'xmark', icon_bg = armed and C.red or C.gray, cmd = G.trust_release_cmd(m), confirm = key, trust = m.name };
        end
    end
    if (#trows > 1) then
        local armed = P.armed and P.armed.key == 'refa:all' and G.now() < P.armed.t;
        trows[#trows + 1] = { key = 'refa:all', title = armed and 'Tap again to release all' or 'Release all trusts', title_col = armed and C.red or nil,
            icon = 'xmark', icon_bg = armed and C.red or C.gray, cmd = '/returnfaith all', confirm = 'refa:all' };
    end
    if (#trows > 0) then secs[#secs + 1] = { header = 'Release trusts', rows = trows }; end
    local okp, pool = pcall(G.treasure);
    if (okp and #pool > 0) then
        secs[#secs + 1] = { header = 'Treasure', rows = { { key = 'treasure', title = 'Treasure pool', value = #pool .. ((#pool == 1) and ' item' or ' items'),
            icon = 'chest', icon_bg = C.green, chevron = true, treasure = true } } };
    end
    if (#party > 1) then
        local inner = w - 2 * K.T.margin - 24;
        local _, ph = phrase_layout(ctx, inner);
        secs[#secs + 1] = { header = 'Say to the party', rows = { { key = 'phrases', h = ph + 16, phrases = true,
            draw = function (dl, x, y, rw, rh, row)
                local lay = phrase_layout(ctx, rw);
                row.chips = {};
                for i, c in ipairs(lay) do
                    local cx, cy = x + c.x, y + 8 + c.y;
                    local vis = row.clip == nil or (cy >= row.clip[1] and cy + c.h <= row.clip[2]);
                    local pressed = vis and row.z and K.hit(row.z, 'press', cx, cy, c.w, c.h);
                    K.rect(dl, cx, cy, c.w, c.h, pressed and C.fill2 or C.fill, c.h * 0.5);
                    K.text_c(dl, cx, K.vc(cy, c.h, K.T.footnote), c.w, K.T.footnote, C.label, c.text, 'semibold');   -- (polish r1: the label, not teal: 4.5:1 in Light glass)
                    if (vis) then row.chips[#row.chips + 1] = { cx, cy - 4, c.w, c.h + 8, c.text }; end
                end
            end } } };
    end
    local Fl = float();
    local acts = {};
    if (Fl and Fl.party_rows) then
        local ok, s = pcall(Fl.party_rows, ctx);
        if (ok) then for _, sec in ipairs(s) do if (sec.header == 'Actions') then acts = sec.rows; end end end
    end
    for _, r in ipairs(acts) do
        if (r.confirm and P.armed and P.armed.key == r.confirm and G.now() < P.armed.t) then
            r.title = (r.confirm == 'leave') and 'Tap again to leave' or ('Tap again to remove ' .. tostring(r.confirm:match('^kick:(.*)$')));
        end
    end
    if (#acts > 0) then secs[#secs + 1] = { header = 'Actions', rows = acts }; end
    secs[#secs + 1] = { header = 'Trusts', rows = { { title = 'Trusts', value = 'parties, summon', icon = 'star', icon_bg = C.purple, chevron = true, trusts = true, key = 'trusts' } } };
    return secs;
end

-------------------------------------------------------------------------------- a member

local function member_sections(ctx, m)
    local secs = {};
    local T = K.T;
    secs[1] = { rows = { { h = 76, member = m, key = nil, draw = function (dl, x, y, w, h)
        local a = m.away and 0.5 or 1;
        if (Art) then Art.job(dl, m.job, x, y + 10, 26); end
        local tx = x + 34;
        local jl = (m.job or '') .. ((m.lvl or 0) > 0 and (' ' .. m.lvl) or '') .. ((m.sub and m.sub ~= '') and (' / ' .. m.sub .. ' ' .. (m.slvl or '')) or '');
        K.text(dl, tx, y + 8, T.body, K.fade(C.label, a), K.fit(m.name or '?', T.body, w - 34, 'semibold'), 'semibold');
        K.text(dl, tx, y + 8 + T.body + 2, T.footnote, C.label2, jl .. (m.away and '  · elsewhere' or ''));
        local cols = { { 'HP', m.hp or 0, m.hpp or 0, K.hp_col(m.hpp or 0) }, { 'MP', m.mp or 0, m.mpp or 0, C.tint },
            { 'TP', m.tp or 0, math.min(1, (m.tp or 0) / 1000), K.tp_col(m.tp) } };
        local cw = (w - 16) / 3;
        for i, c in ipairs(cols) do
            local cx = x + (i - 1) * (cw + 8);
            K.text(dl, cx, y + 50, 11, C.label2, c[1] .. ' ' .. c[2]);
            K.bar(dl, cx, y + 65, cw, 4, c[3], c[4]);
        end
    end } } };
    if (m.sug) then
        secs[#secs + 1] = { header = 'One tap', rows = { { key = 'sug', sug = m.sug, title = m.sug.spell, value = m.sug.why, icon = 'plus',
            icon_bg = Fr.sug_col(m.sug), title_col = C.label } } };
    end
    local brows = {};
    for _, b in ipairs(m.buffs or {}) do
        local nm = G.buff_name(b.id);
        brows[#brows + 1] = { h = 40, title = nm, value = b.secs and ((b.approx and '~' or '') .. G.fmt_secs(b.secs)) or nil,
            title_col = b.debuff and C.red or nil, buff = b,
            draw = function (dl, x, y, w, h, row)
                local s = 22;
                Fr.icons(dl, { row.buff }, x, y + (h - s) * 0.5 - 1, s, s);
                local vw = row.value and (K.tw(row.value, T.body) + 10) or 0;
                if (row.value) then K.text_r(dl, x + w, K.vc(y, h, T.body), T.body, C.label2, row.value); end
                if (row.title) then K.text(dl, x + s + 10, K.vc(y, h, T.body), T.body, row.title_col or C.label, K.fit(row.title, T.body, w - s - 10 - vw)); end   -- (1211d polish: no name known, no label)
            end };
    end
    if (#brows == 0) then brows[1] = { title = (m.slot or 0) >= 6 and 'Not known (another party)' or 'No effects', title_col = C.label2 }; end
    secs[#secs + 1] = { header = 'Status', rows = brows };
    local okc, heal, rest = pcall(Grp.casts, m, ctx);
    if (okc) then
        local function rows_of(list)
            local out = {};
            for _, e in ipairs(list) do
                out[#out + 1] = { key = 'cast:' .. e.spell, cast = e.spell, title = e.spell, value = e.mp .. ' MP', title_col = e.short and C.label3 or nil,
                    art = { 'ma', e.spell }, icon = 'sparkle', icon_col = C.tint, isz = 26 };
            end
            return out;
        end
        if (heal and #heal > 0) then secs[#secs + 1] = { header = 'Healing', rows = rows_of(heal) }; end
        if (rest and #rest > 0) then secs[#secs + 1] = { header = 'Other spells', rows = rows_of(rest) }; end
    end
    local mr = {};
    if ((m.tidx or 0) > 0 and not m.away) then mr[#mr + 1] = { key = 'target', title = 'Target', icon = 'target', icon_bg = C.tint }; end
    if ((m.slot or 0) ~= 0 and not G.is_trust(m)) then mr[#mr + 1] = { key = 'tell', title = 'Send a tell', icon = 'chat', icon_bg = C.purple }; end
    if (G.is_trust(m)) then   -- (r17r) a trust of yours: Release, asked twice
        local key = 'refa:' .. tostring(m.name);
        local armed = P.armed and P.armed.key == key and G.now() < P.armed.t;
        mr[#mr + 1] = { key = key, title = armed and 'Tap again to release' or 'Release this trust', title_col = armed and C.red or nil,
            icon = 'xmark', icon_bg = armed and C.red or C.gray, cmd = G.trust_release_cmd(m), confirm = key };
    end
    if (#mr > 0) then secs[#secs + 1] = { header = 'Member', rows = mr }; end
    return secs;
end

-------------------------------------------------------------------------------- the page

local function measure(secs)
    local total = 12;
    for _, s in ipairs(secs) do
        total = total + (s.header and 24 or 6) + (s.footer and 22 or 0);
        for _, r in ipairs(s.rows) do total = total + (r.h or K.T.row); end
    end
    return total;
end

function P.spec(ctx)
    local w = ctx.page_w or 320;
    if (P.view) then
        local m = find(ctx, P.view);
        if (m == nil) then P.view = nil;
        else return { title = m.name, back = 'Party', want_h = measure(member_sections(ctx, m)) }; end
    end
    return { title = 'Party', back = 'Menu', want_h = measure(list_sections(ctx, w)) };
end
function P.want_h(ctx, w) return measure(list_sections(ctx, w or 320)); end

function P.open_member(name) P.view = name; K.scroll_reset('pg_party_m'); end

-- a destructive row (leave, remove, release): the first tap arms it for 3 s, the second sends its one command
function P.confirm_row(r)
    if (P.armed and P.armed.key == r.confirm and G.now() < P.armed.t) then
        P.armed = nil; G.cmd(r.cmd); P.close = true;
        local Fl = float(); if (Fl and Fl.flog) then pcall(Fl.flog, 'party: ' .. tostring(r.cmd)); end
    else P.armed = { key = r.confirm, t = G.now() + 3 }; K.haptic('light'); end
end

P.secs = nil;
function P.draw(ctx, dl, pg)
    local z = K.zone('##pg_party_list', pg.x, pg.y, pg.w, pg.h);
    local m = P.view and find(ctx, P.view) or nil;
    if (P.view and m == nil) then P.view = nil; end
    local secs = m and member_sections(ctx, m) or list_sections(ctx, pg.w);
    for _, s in ipairs(secs) do for _, r in ipairs(s.rows) do r.z, r.clip = z, { pg.y, pg.y + pg.h }; end end
    P.secs = secs;
    local r = K.list(dl, z, K.scroll(m and 'pg_party_m' or 'pg_party'), pg.x, pg.y, pg.w, pg.h, secs, { top = -6 });
    -- a long press on a member: the member
    if (not m) then
        for _, s in ipairs(secs) do for _, row in ipairs(s.rows) do
            if (row.member and row._y and row._y >= pg.y and row._y + (row.h or ROW_P) <= pg.y + pg.h and K.long(z, pg.x, row._y, pg.w, row.h or ROW_P)) then P.open_member(row.member.name); return; end
        end end
    end
    if (r == nil) then return; end
    if (m) then
        if (r.sug) then Grp.cast(m, r.sug.spell); P.view = nil;
        elseif (r.cast) then Grp.cast(m, r.cast); P.view = nil;
        elseif (r.key == 'target' and (m.tidx or 0) > 0) then G.set_target(m.tidx); P.close = true;
        elseif (r.key == 'tell' and ctx.compose) then ctx.compose('/t ' .. m.name .. ' '); P.close = true;
        elseif (r.cmd and r.confirm) then P.confirm_row(r); if (P.close) then P.view = nil; end end
        return;
    end
    if (r.member) then
        if (r.chev and K.inside(z.tap, r.chev[1], r.chev[2], r.chev[3], r.chev[4])) then P.open_member(r.member.name);
        elseif (r.cap and K.inside(z.tap, r.cap[1], r.cap[2], r.cap[3], r.cap[4]) and r.member.sug) then
            Grp.cast(r.member, r.member.sug.spell);
            K.haptic('medium');
        elseif (r.member.slot == 0) then P.open_member(r.member.name);
        elseif ((r.member.tidx or 0) > 0 and not r.member.away) then G.set_target(r.member.tidx); P.close = true;
        else P.open_member(r.member.name); end
    elseif (r.phrases) then
        for _, c in ipairs(r.chips or {}) do
            if (K.inside(z.tap, c[1], c[2], c[3], c[4])) then Grp.say(c[5]); K.haptic('medium'); end
        end
    elseif (r.treasure) then P.open_treasure = true;
    elseif (r.trusts) then P.open_trusts = true;
    elseif (r.cmd and r.confirm) then P.confirm_row(r);
    elseif (r.cmd) then G.cmd(r.cmd); P.close = true; end
end

function P.handle(ctx, pg)
    if (P.open_treasure) then
        P.open_treasure = nil;
        local Fl = float();
        if (ctx.pages and ctx.pages.Treasure and Fl and Fl.open) then Fl.open('Treasure', ctx); elseif (ctx.open_treasure) then ctx.open_treasure(); end
        return nil;
    end
    if (P.open_trusts) then
        P.open_trusts = nil;
        local Fl = float();   -- (hotfix) the Magic page at its Trust group, either preset (xi_ui_float F.open_trust_group)
        if (Fl and Fl.open_trust_group) then Fl.open_trust_group(ctx); return nil; end
        local Mn = ctx.pages and ctx.pages.Menu;
        if (Mn and Mn.open_stub) then Mn.open_stub(ctx, 'Trusts'); return nil; end
        return 'close';
    end
    if (P.close or pg.close) then P.close = nil; P.view = nil; return 'close'; end
    if (pg.back) then
        if (P.view) then P.view = nil; return nil; end
        return 'menu';
    end
    return nil;
end

return P;
