--[[ xi_ui_log.lua (r17f, the log and chat lane): the combined log on the left, and its columns pulled out.

Onzozo (7 Dec, 15:02): "lets by default just put all log messages that should be for combat and non-interactive text
automatically show up in a combined stack on the left, but then if you pull it out you can seperate them"; and "I
expected to be able to just press that dialog bubble and type there".

  The combined stack (default; Layout > Chat > Combined log):
    chat      say, party, linkshell, tell, shout ...: the speaker's name in the channel's colour over a glass bubble
              (party teal, tell pink, linkshell green, shout orange); own lines tinted. A tap types a reply on its
              channel (a tell: to its sender), at once.
    combat    hits, damage taken, spells, skillchains, defeats, exp, drops: one compact line each, coloured by its
              kind; every hit its own line (12-11e: repeats merged, "x4, 1,284 total", only with Customize's
              "Combine repeated hits" on). A tap never types.
    system    gil, items obtained, status gained / worn off, addon notices: small grey rows. A tap never types.
  NPC talk and prompts (the interactive text) never come here. Every row fades with age by its kind (tells and lines
  naming you the longest, combat the shortest); the stack rises from the foot at the left (the right with Controls on
  the left) and never past a third of the screen's height, nor over another element of ours. Under it at the edge ONE control
  for the chat drawer, its tab (hot-burst: the round speech-bubble button gone; a tap or a pull opens the drawer), and
  the compose button (the feather) beside it: a tap types on the channel last used (hot-chat2); its hold, a shortcut,
  an empty "/" command line. Touches between the rows are the game's (only the
  rows are hit areas).

  Pulled out (a swipe right on the stack, or a tap or a swipe on the tab): columns Communication |
  Combat | System, each its own scrolling recent history with a small header (two on the cover screen: System folded
  into Combat). A swipe back, the chevron or a tap outside puts it away; its pin keeps it out (cfg.combat_pin).

Reached from xi_ui_float as F.Log (F.draw is at LuaJIT's upvalue limit): F.add_line sorts each line with L.kind,
draw_bubbles hands its frame to L.draw, F.claim_sync calls L.pre (the open columns' layer block), F.fan_catcher
calls L.catch (a tap outside). Colours are the theme's (K.C, F.Theme.tok) only. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local okCf0, Cf0 = pcall(require, 'xi_ui_combatfmt');   -- (hot-stacks B) the status lines' parse, before the later local

local L = {};

L.sys = {};            -- system rows: { e, t }
L.comm = {};           -- chat history for the Communication column: { e, t, own }
L.HIST = 80;           -- rows kept per column
L.drawn = {};          -- this frame's rows: { kind = 'chat'|'combat'|'system', rect = { x, y, w, h }, b / g / s }
L.stack_rect = nil;    -- this frame's stack (the rows' union)
L.split_rect = nil;    -- the pulled-out columns' panel (this frame's; the next frame's layer block)
L.split_cols = nil;    -- { { title, rect } } this frame
L.grip = nil;          -- the chat drawer's tab's rect this frame (the one control for the drawer)
L.controls = {};       -- (hot-burst) this frame's chat controls' rects: the tab, the feather's touch

-- the line kinds' lifetimes (s): chat keeps xi_ui_float's (8, tells and mentions 15, own 4)
L.LIFE = { combat = 4, system = 7, combat_stack = 6, system_stack = 8 };   -- (fixes 12-11: the combat stack apart keeps its lines a little longer)
L.CHAT_ROOM = 0.24;    -- (fixes 12-11) the chat stack's room with combat apart (of the height)
L.COMBAT_ROOM = 0.24;  -- the combat stack's
L.COMBAT_W = 290;      -- its width at most
L.COMBAT_N = 8;        -- its rows at most   -- (combat the shortest: own lines 4 too, chat 8, tells and mentions 15)

local NPC_MODE = { [142] = true, [144] = true, [150] = true, [151] = true, [152] = true, [190] = true };

function L.on(F)
    return F.cfg.log_combined ~= false and F.cfg.chat ~= 'page' and not F.broken.log;
end

local function low(s) return (s or ''):lower(); end

-- the line's kind: 'chat', 'combat', 'system', or nil (interactive: NPC talk, prompts - never here)
function L.kind(F, e, me)
    if (e == nil or (e.text or '') == '') then return nil; end
    if (NPC_MODE[e.mode]) then return nil; end
    if (F.is_player_chat(e, me)) then return 'chat'; end
    local t = low(e.text);
    -- status gained / worn off: a system row, even printed on a battle mode
    if (t:find('gains the effect of', 1, true) or t:find('effect wears off', 1, true) or t:find('receives the effect of', 1, true)
        or t:find('is no longer ', 1, true)) then return 'system'; end
    if (e.ch == 'battle') then return 'combat'; end
    -- the fight's spoils the game prints on a system mode: exp, capacity, limit points, a drop
    if (t:find('experience point', 1, true) or t:find('capacity point', 1, true) or t:find('limit point', 1, true)
        or t:find('^you find ') or t:find(' defeats ', 1, true) or t:find(' was defeated', 1, true)) then return 'combat'; end
    return 'system';
end

-- (hot-chat e, Onzozo's screenshot: the moogle's "The lease on your Mog Locker has expired, kupo..." in System beside
-- [LuAshitacast] / [Builder] / [ui] Mode) NPC speech: 'talk' for the talk window's modes (the NPC card shows it: the
-- drawer's Communication column keeps it, tagged NPC, nothing floats), 'npc' for an NPC's words the game prints on
-- another mode (no talk window: Communication, tagged NPC, and it floats as a line). Addon chatter ("[Name] ...")
-- never; System keeps it
function L.npc_of(e)
    if (e == nil or (e.text or '') == '') then return nil; end
    if (NPC_MODE[e.mode]) then return 'talk'; end
    if (e.ch ~= 'system') then return nil; end
    local t = tostring(e.text);
    if (t:find('^%[')) then return nil; end
    if (t:lower():find('kupo', 1, true) or t:find('^%u[%a%.,\' %-]- : %S')) then return 'npc'; end
    return nil;
end
-- the same words again (the game's own repeat) collapse onto the row before: its count, "x2" (never dropped)
L.REPEAT_S = 120;
local function again(list, e, now)
    local last = list[#list];
    if (last and last.e and not last.st and not last.note and last.e.text == e.text and last.e.mode == e.mode and last.e.who == e.who
        and now - last.t <= L.REPEAT_S) then
        last.rep = (last.rep or 1) + 1; last.t = now; last.lines = nil;
        return true;
    end
    return false;
end
L.again = again;
function L.add_npc(e, now, how)
    e.npc = true;
    if (not again(L.comm, e, now)) then
        L.comm[#L.comm + 1] = { e = e, t = now, own = false, npc = true, wall = e.t or os.time() };
        while (#L.comm > L.HIST) do table.remove(L.comm, 1); end
    end
    if (how == 'npc') then   -- (no talk window: it floats, as the system lines do, on the chat side)
        if (not again(L.sys, e, now)) then
            L.sys[#L.sys + 1] = { e = e, t = now, wall = e.t or os.time(), n = 1, npc = true };
            while (#L.sys > L.HIST) do table.remove(L.sys, 1); end
        end
    end
end
-- a row's words with its repeat count
function L.rep_text(text, rep) return (rep and rep > 1) and (tostring(text or '') .. '  x' .. rep) or tostring(text or ''); end

function L.as_battle(e)
    local c = {};
    for k, v in pairs(e) do c[k] = v; end
    c.ch = 'battle';
    return c;
end

-- (hot-stacks B, Onzozo: one action's seven "X Boost" lines flooded the column) the status results of ONE action packet
-- (0x028) are one row: F.combat_packet opens an action with its count of status results (L.act_open); the game's lines
-- for them that follow (within 1 s) join it. Never across packets: each packet its own action. With no packet (the
-- text path) a bare continuation line ("Rinna gains the effect of DEX Boost." right after a status line of the same
-- action, within 0.5 s, the game's own way of printing one action's further results) joins the line before. Hits are
-- never touched (combat rows; cfg.log_combine_hits alone merges those)
L.act, L.act_n = nil, 0;
function L.act_open(n, now)
    L.act_n = L.act_n + 1;
    L.act = { id = 'p' .. L.act_n, left = n, t = now };
end
local function status_of(e)
    if (not okCf0) then return nil; end
    local t = tostring(e.text or '');
    t = t:match('%.%s+([^%.]-[gr]%a+ the effect of .-)$') or t;   -- (an action's first line: its last sentence, the status)
    local ok, p = pcall(Cf0.parse, t);
    if (ok and p and p.ev == 'buff_on' and p.s) then return p; end
    return nil;
end
function L.add_sys(e, now)
    local p = status_of(e);
    local act;
    if (p) then
        local last = L.sys[#L.sys];
        if (L.act and L.act.left > 0 and now - L.act.t <= 1) then
            act = L.act.id; L.act.left = L.act.left - 1;
        elseif (last and last.st and now - last.t <= 0.5 and not (last.act or ''):find('^p')
            and not tostring(e.text or ''):find('%. ') and tostring(e.text or ''):find('^%S+ [gr]%a+ the effect of ')) then
            if (last.act == nil) then L.act_n = L.act_n + 1; last.act = 't' .. L.act_n; end
            act = last.act;
        end
        if (act and last and last.act == act and last.st) then
            last.names[#last.names + 1] = p.s;
            last.n = last.n + 1; last.t = now; last.cf = nil;
            return;
        end
    end
    if (not p and again(L.sys, e, now)) then return; end
    L.sys[#L.sys + 1] = { e = e, t = now, wall = e.t or os.time(), st = p ~= nil, act = act, n = 1, names = p and { p.s } or nil };
    while (#L.sys > L.HIST) do table.remove(L.sys, 1); end
end
-- (hot-stacks C) a float's notice (xi_ui_lootfloat LF.sink): a one-line system row in its tone, on the chat side
function L.add_note(text, tone, now)
    local row = { e = { text = text, note = tone or 'label' }, t = now, wall = os.time(), n = 1, note = tone or 'label' };
    L.sys[#L.sys + 1] = row;
    while (#L.sys > L.HIST) do table.remove(L.sys, 1); end
    return row;
end
-- one row's words for an action's statuses: the seven attributes "All stats up"; a shared last word "Boost" (x7 after
-- it); else the first and "+N"
L.STATS = { STR = true, DEX = true, VIT = true, AGI = true, INT = true, MND = true, CHR = true };
function L.status_label(names)
    if (#names <= 1) then return names[1], false; end
    local stats, word = 0, nil;
    local same = true;
    for _, nm in ipairs(names) do
        local a, w = nm:match('^(%u%u%u) (.+)$');
        if (a and L.STATS[a]) then stats = stats + 1; end
        local lw = nm:match('(%S+)$');
        if (word == nil) then word = lw; elseif (lw ~= word) then same = false; end
    end
    if (stats >= 7) then return 'All stats up', false; end
    if (same and word) then return word, true; end
    return names[1] .. ' +' .. (#names - 1), false;
end

-- (hot-chat, Onzozo: "the cutoff makes some sense. But just not in this implementation") the floating lines' height:
-- cfg.float_lines 2 / 3 / 'full' (the default, nil: Onzozo picked C, 12 Dec); a cut line is one tap from the whole message
-- (the drawer, at that line)
function L.float_n(F)
    local v = tonumber(F.cfg.float_lines);
    if (v == 2 or v == 3) then return v; end
    return nil;
end

function L.add_comm(e, now, own)
    if (again(L.comm, e, now)) then return; end
    L.comm[#L.comm + 1] = { e = e, t = now, own = own, wall = e.t or os.time() };
    while (#L.comm > L.HIST) do table.remove(L.comm, 1); end
end

function L.clear()
    L.sys, L.comm, L.drawn = {}, {}, {};
end

-------------------------------------------------------------------------------- combat rows (merged only when asked)

local function fmt(n)
    local s = tostring(math.floor(n));
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse();
    return (out:gsub('^,', ''));
end
L.fmt = fmt;

-- a combat line's parts (xi_ui_float's, plus exp and drops)
local function parts(F, c, party)
    if (c.parts) then return c.parts; end
    local t = c.e.text or '';
    local who, n, what = t:match('^(.-) gains? ([%d,]+) (%a+ points?)');
    if (who and n) then
        local tag = (what:lower():find('^capacity') and 'CP') or (what:lower():find('^limit') and 'LP') or 'EXP';
        c.parts = { who = (who:gsub('^[Tt]he ', '')), num = (n:gsub(',', '')), kind = 'exp', unit = tag };
        return c.parts;
    end
    if (t:find('^You find ') or t:lower():find(' obtains? ', 1, true) and t:lower():find(' from ', 1, true)) then
        c.parts = { tail = t:gsub('%.$', ''), kind = 'drop' };
        return c.parts;
    end
    c.parts = F.combat_parts(t, party);
    return c.parts;
end

local VERB = { hit = 'hits', hurt = 'hits', miss = 'misses', kill = 'defeats', heal = 'heals' };

-- F.combat as rows, one a line. (12-11e, Onzozo: "let's not consolidate the hits in the chat log") Only with Customize's
-- "Combine repeated hits" on (cfg.log_combine_hits; opts.combine) a line like one a moment before (same who, action,
-- target, kind; within 4 s, among the last ten rows) merges into it (a count, a total) and moves to the foot.
-- opts: hide_others, hide_miss, combine
function L.groups(F, party, opts)
    opts = opts or {};
    local combine = opts.combine;
    if (combine == nil) then combine = F.cfg ~= nil and F.cfg.log_combine_hits == true; end
    local out = {};
    for _, c in ipairs(F.combat or {}) do
        local p = parts(F, c, party);
        local keep = true;
        if (opts.hide_miss and p.kind == 'miss') then keep = false; end
        if (keep and opts.hide_others and next(party) ~= nil) then
            local mine = (p.who and party[p.who]) or (p.to and party[p.to]) or p.who == 'Skillchain' or p.who == 'You';
            if (not mine) then keep = false; end
        end
        if (keep) then
            local key = (p.who or '') .. '|' .. (p.what or '') .. '|' .. (p.to or '') .. '|' .. (p.kind or '') .. '|' .. (p.tail or '') .. '|' .. (p.unit or '');
            local g;
            for j = #out, combine and math.max(1, #out - 9) or 1, -1 do
                if (not combine) then break; end
                local o = out[j];
                if (o.key == key and c.t - o.t <= 4 and p.kind ~= 'kill' and p.kind ~= 'drop') then g = o; table.remove(out, j); break; end
            end
            local num = tonumber(p.num);
            if (g) then
                g.n = g.n + 1; g.sum = g.sum + (num or 0); g.t = c.t; g.lines[#g.lines + 1] = c;
            else
                g = { key = key, p = p, n = 1, sum = num or 0, t = c.t, t0 = c.t, lines = { c } };
            end
            out[#out + 1] = g;
        end
    end
    return out;
end

-- a row's segments: { text, colour, weight }
local function segs_of(g)
    local C = K.C;
    local p = g.p;
    local kc = ({ hit = C.orange, hurt = C.red, heal = C.green, miss = C.label2, kill = C.yellow, chain = C.purple,
        exp = C.teal, drop = C.yellow, other = C.label2 })[p.kind] or C.label2;
    local s = {};
    if (p.kind == 'drop' or (p.who == nil and p.tail)) then
        s[#s + 1] = { p.tail or '', (p.kind == 'drop') and kc or C.label2 };
        if (g.n > 1) then s[#s + 1] = { 'x' .. g.n, C.label2 }; end
        return s, kc;
    end
    if (p.who) then s[#s + 1] = { p.who, C.label, 'semibold' }; end
    if (p.kind == 'exp') then
        s[#s + 1] = { 'gains', C.label2 };
        if (g.n > 1) then s[#s + 1] = { fmt(g.sum), kc, 'semibold' }; s[#s + 1] = { p.unit .. ' (x' .. g.n .. ')', C.label2 };
        else s[#s + 1] = { fmt(g.sum), kc, 'semibold' }; s[#s + 1] = { p.unit, C.label2 }; end
        return s, kc;
    end
    if (p.what) then s[#s + 1] = { p.what, C.label2 };
    elseif (VERB[p.kind]) then s[#s + 1] = { VERB[p.kind], C.label2 }; end
    if (p.to) then s[#s + 1] = { p.to, C.label }; end
    if (g.n > 1) then
        if (g.sum > 0) then
            s[#s + 1] = { 'x' .. g.n .. ',', C.label2 };
            s[#s + 1] = { fmt(g.sum), kc, 'semibold' };
            s[#s + 1] = { 'total', C.label3 };
        else
            s[#s + 1] = { 'x' .. g.n, kc, 'semibold' };
        end
    elseif (tonumber(p.num)) then
        s[#s + 1] = { fmt(tonumber(p.num)), kc, 'semibold' };
    end
    if (p.tail and p.who) then s[#s + 1] = { p.tail, C.label2 }; end
    return s, kc;
end
L.segs_of = segs_of;

-- the segments fitted to room (the later, longer ones trimmed first), their widths set
local function fit_segs(segs, size, room)
    local tw = 0;
    for k, sg in ipairs(segs) do
        sg.w = K.tw(sg[1], size, sg[3]);
        tw = tw + sg.w + ((k < #segs) and 5 or 0);
    end
    if (tw > room) then
        local over = tw - room;
        for k = #segs, 1, -1 do   -- the names (the widest first) give way
            local sg = segs[k];
            if (over <= 0) then break; end
            if (sg.w > 40 and sg[3] ~= 'semibold' or (k == 1 and sg.w > 60)) then
                local want = math.max(28, sg.w - over);
                sg[1] = K.fit(sg[1], size, want, sg[3]);
                local nw = K.tw(sg[1], size, sg[3]);
                over = over - (sg.w - nw);
                sg.w = nw;
            end
        end
        tw = 0;
        for k, sg in ipairs(segs) do tw = tw + sg.w + ((k < #segs) and 5 or 0); end
    end
    return tw;
end

-------------------------------------------------------------------------------- drawing helpers (theme tokens only)

local function tok(F) return (F.Theme and F.Theme.tok) or {}; end

-- a faded glass panel: the theme's fill and hairline (r17f2: flat, no sheen)
local function glass(F, dl, x, y, w, h, r, a, strong, tint)
    local t = tok(F);
    local fill = tint or (strong and t.glass_strong) or t.glass or K.C.elevated;
    K.rect(dl, x, y, w, h, K.fade(fill, a), r);
    if (t.stroke) then dl:AddRect({ x, y }, { x + w, y + h }, K.fade(t.stroke, a), r, 0, t.stroke_w or 0.5); end
end

local function ch_col(ch)
    local C = K.C;
    if (ch == 'party') then return C.teal; end
    if (ch == 'tell') then return C.pink; end
    if (ch == 'ls1' or ch == 'ls2') then return C.green; end
    if (ch == 'shout' or ch == 'yell') then return C.orange; end
    if (ch == 'unity') then return C.yellow; end
    if (ch == 'emote') then return C.label2; end
    return C.label;
end
L.ch_col = ch_col;

local REPLY = { party = '/p ', ls1 = '/l ', ls2 = '/l2 ', say = '/s ', shout = '/sh ', yell = '/y ', unity = '/u ', emote = '/s ' };
-- the prefix a tap on a chat line types: a tell to its sender (or, own, to whom it went), else its channel
function L.reply_prefix(e)
    if (e.ch == 'tell') then
        local who = e.peer or e.who;
        if (who and who ~= '') then return '/t ' .. who .. ' '; end
        return '/t ';
    end
    return REPLY[e.ch] or '/s ';
end

local function party_set(ctx)
    local party = {};
    for _, m in ipairs((ctx and ctx.party) or {}) do if (m.name) then party[m.name] = true; end end
    return party;
end

-------------------------------------------------------------------------------- the combined stack

-- (hot-chat2) the feather's line: the channel last used (a chat channel's prefix: "/p ", "/l ", "/t Name "), else ''
-- (Say); never a command's or a field's ("/fullui ...")
function L.chat_prefix(ctx)
    local p = ctx and ctx.last_prefix;
    if (type(p) ~= 'string' or p:match('^/fullui') or not (p:match('^/%a+%d? $') or p:match('^/t %S+ $') or p:match('^/tell %S+ $'))) then return ''; end
    return p;
end

-- env: { dl, foot, paused, ctx, W, H, M, TOP, rects, hit, place, flog, maxw }
function L.draw(F, env)
    local C = K.C;
    local dl, foot, ctx, paused = env.dl, env.foot, env.ctx, env.paused;
    local W, H, M, rects = env.W, env.H, env.M, env.rects;
    local now = G.now();
    local left = not (F.cfg.left == true);   -- the stack's side: the left (the right with Controls on the left)
    L.drawn, L.stack_rect, L.split_rect, L.split_cols, L.grip = {}, nil, nil, nil, nil;
    F.combat_right = nil;
    local pinned = F.pins.chat ~= nil;
    -- age the chat lines out (paused while the Chat page is open)
    for i = #F.bubbles, 1, -1 do
        local b = F.bubbles[i];
        if (paused) then b.t = b.t + (now - (b.seen or now)); end
        b.seen = now;
        if (not pinned and now - b.t > b.life) then table.remove(F.bubbles, i); end
    end
    while (#F.bubbles > 12) do table.remove(F.bubbles, 1); end
    for _, b in ipairs(F.bubbles) do b.rect = nil; end
    -- (hot-burst, Onzozo 11 Dec: "the speach bubble and the pull out duplicative") ONE control for the chat drawer at the
    -- edge: the tab (a tap or a swipe pulls the columns out), and beside it the compose button, the feather.
    -- (hot-chat2: "hidden holds aren't second nature, and typing has to pop up instantly") the feather's TAP opens the
    -- keyboard on a plain chat line on the channel last used (ctx.last_prefix: "/p ", "/t Name "...; none: Say), the
    -- compose bar showing that channel and switching it (iOS's bar: its channel menu; the drawn bar: its channel chip).
    -- "/" typed first makes it a command, as ever. Its hold is only a shortcut to an empty command line ("/"), which a
    -- tap reaches too (the feather, then "/"). The bubble button is gone (F.chat_btn stays nil; L.controls the rects)
    local r = 18;
    -- (hot-stacks A, Onzozo's 14:12 picture: the combat column at mid-height, the tab and the feather under it, the cast bar
    -- under that) side by side: both columns on the bottom-left baseline (env.base: the layer's foot, the left pad half's
    -- top while the drawer is open), whatever sits at the bottom centre; the combat column flush on it at the edge, the
    -- tab and the feather on the same baseline just inside it, under the chat column's start
    local side = F.cfg.log_merge ~= true and F.cfg.log_stacks ~= 'stacked';
    L.side_live = false;
    local base = side and (env.base or foot) or foot;
    if (side) then foot = base; end
    local cy = foot - r - 4;
    if (F.pad_low_band and F.pad_low_band + 46 <= (F.pad_top or foot)) then cy = math.max(cy, F.pad_low_band + 24); end   -- (fix2, the phone gate) turned with the pad open: the tab in the low band
    local gx = left and M + 2 or (W - M - 24);   -- (the tab at the edge, inside the safe area: where it was)
    local low_tab = nil;
    if (side) then
        local g0 = L.side_geo(F, env, base, left);
        -- the tray (the action bar) reaching into the bottom-left corner (upright: the whole width): the corner above it
        local jr = rects.job;
        L.tray = jr;
        local cx1 = left and (g0.cx + g0.cw + L.SIDE_GAP + 60) or (g0.cx - L.SIDE_GAP - 60);
        -- (and the bottom bar / home capsule while there is one: the fix2 lane removes it; then only the tray counts)
        for _, br in ipairs({ jr or false, F.bar_rect or false, F.home_rect or false, F.rest_rect or false, (F.PetBar and F.PetBar.rect) or false }) do
            if (br and br[3] and br[2] < base and br[2] + br[4] > base - 60 and ((left and br[1] < cx1) or (not left and br[1] + br[3] > cx1))) then
                base = br[2] - 6; foot = base;
            end
        end
        -- (hot-stacks D) turned, the pad drawer open, the tray between its halves: the tab and the feather in the drawer's
        -- row at the gap's left, over the tray's left end, so the columns keep their baseline (the left half's top)
        local gs = F.pad_gap_slot and F.pad_gap_slot(10);
        -- (upright the tray spans the width and the corner is over it: the tab stays at the edge, the columns over it,
        -- clear of the burst's nodules on the tray's top edge)
        if (F.land) then gx = left and (g0.cx + g0.cw + L.SIDE_GAP) or (g0.cx - L.SIDE_GAP - 22); end
        -- (hot-edges, Onzozo's 17:51 screenshot: "move them to the left edge") turned, the columns put away: the tab and the
        -- feather at the edge (env.M: this edge's corner room); pulled out, beside the columns as before
        L.tab_edge = nil;
        if (F.land and not (F.combat_out == true or F.cfg.combat_pin == true)) then gx = left and (M + 2) or (W - M - 24); L.tab_edge = true; end   -- (both columns then above the tab's row)
        cy = foot - r - 4;
        if (left and gs and jr and jr[3] and jr[2] - 50 >= base + 4) then gx, low_tab = gs, jr[2] - 6 - r - 4; cy = low_tab; end
    end
    local function clear_of(x0, y0, w0, h0)
        for id, rr in pairs(rects) do
            if (id ~= 'chat' and type(rr) == 'table' and rr[3] and x0 + w0 > rr[1] and x0 < rr[1] + rr[3] and y0 + h0 > rr[2] and y0 < rr[2] + rr[4]) then return false; end
        end
        local p = F.plate_rect;
        if (p and x0 + w0 > p[1] and x0 < p[1] + p[3] and y0 + h0 > p[2] and y0 < p[2] + p[4]) then return false; end
        if (F.gm_covers and F.gm_covers(x0, y0, w0, h0)) then return false; end   -- (r17j) never on a game window left to the game
        if (F.Keep and F.Keep.hits({ x0, y0, w0, h0 }, F.game_keep) ~= nil) then return false; end   -- (hot-stacks: on the baseline, never on a kept game window)
        return true;
    end
    local free = F.pop == nil and not F.classic_now and not paused;
    local split = (F.combat_out == true or F.cfg.combat_pin == true) and (F.drawer ~= nil or F.sit == 'compose') and free;
    L.controls = {};
    if (free and F.drawer and not split and clear_of(gx, cy - 22, 22, 44)) then
        -- the tab: a small glass tab with a chevron
        L.grip = { gx, cy - 22, 22, 44 };
        L.controls[#L.controls + 1] = L.grip;
        glass(F, dl, gx + 2, cy - 21, 18, 42, 9, 1, true);
        K.rect(dl, gx + 2 + (left and 0 or 15), cy - 12, 3, 24, K.fade(C.tint, 0.9), 1.5);
        local Tg = F.Targeting;
        if (not (Tg and Tg.small and Tg.small(dl, left and 'Grip_r' or 'Grip', gx + 11, cy, 17))) then K.glyph(dl, left and 'chevron_r' or 'chevron_l', gx + 11, cy, 11, C.label, 2); end
        local z = K.zone('##fu_f_log_grip', gx, cy - 22, 22, 44);
        env.hit(gx, cy - 22, 22, 44);
        if (z.swipe == (left and 'right' or 'left') or K.hit(z, 'tap', gx, cy - 22, 22, 44)) then
            F.combat_out = true; F.combat_out_t = now; K.haptic('light'); env.flog('log: pulled out (the tab)'); split = true;
        end
    end
    -- the feather beside it, on the side away from the edge: a tap a chat line on the last channel; a hold (a shortcut)
    -- an EMPTY command line starting with "/" (xi_ui_compose's command line: never a channel's prefill, nothing said)
    L.slash = nil;
    if (free and F.drawer and ctx and ctx.compose and F.cfg.chat_button ~= false) then
        local kr = 15;
        local kx = left and (gx + 22 + 8 + kr) or (gx - 8 - kr);
        if (clear_of(kx - 20, cy - 22, 40, 44)) then
            L.slash = { kx, cy, kr };
            local zx, zy, zw, zh = kx - 20, cy - 22, 40, 44;
            L.controls[#L.controls + 1] = { zx, zy, zw, zh };
            local zk = K.zone('##fu_f_slashkey', zx, zy, zw, zh);
            env.hit(zx, zy, zw, zh);
            local pk = K.hit(zk, 'press', zx, zy, zw, zh);
            local t = tok(F);
            K.circle(dl, kx, cy, kr, pk and (t.glass_strong or C.elevated) or (t.glass or C.elevated));
            K.circle(dl, kx, cy, kr, t.stroke or C.sep, false, 1);
            local Tg = F.Targeting;
            if (not (Tg and Tg.small and Tg.small(dl, 'Command_medal', kx, cy, 2 * kr, pk))) then K.glyph(dl, 'pencil', kx, cy, 15, C.label2, 1.6); end
            if (K.long(zk, zx, zy, zw, zh) and L.find == nil) then
                env.flog('feather: a command line (/, a hold)');
                ctx.compose('/');
            elseif (K.hit(zk, 'tap', zx, zy, zw, zh) and L.find == nil) then
                local pre = L.chat_prefix(ctx);
                K.haptic('light'); env.flog('feather: typing (' .. (pre ~= '' and pre or 'say') .. ')');
                ctx.compose(pre);
            end
        end
    end
    local btn = L.slash ~= nil;
    -- (hot-chat float, Onzozo's screenshot: a floating line over the tab and the quill with the NPC card open) the tab's
    -- row is kept whenever the drawer's controls live at the edge, drawn this frame or not: the lines stand above it
    local reserve = btn or L.grip or (F.drawer ~= nil and F.land and L.tab_edge == true);
    L.ctl_row = reserve and { left and gx or (gx - 52), cy - 22, 74, 44 } or nil;
    local sfoot = reserve and (cy - r - 8) or foot;
    if (low_tab) then sfoot = foot; end
    if (paused) then return; end
    -- the stack's column: narrower than the picture's middle (the character in sight), under nothing of ours
    local bw = math.floor(W * ((K.compact and not F.land) and 0.55 or 0.45));
    if (env.maxw and env.maxw < bw) then bw = math.floor(env.maxw); end
    bw = math.min(bw, 340);
    local x0 = left and M or (W - M - bw);
    if (env.place) then x0 = env.place('chat', x0, sfoot - 10, bw, 10); end
    -- (r17j, Onzozo: turned, "the beginning of the message was cut off") the column's side margin is the inset of its
    -- whole height (the button's M and place's own shift took it twice, past the screen's edge)
    if (not pinned and F.land and F.inset) then
        local hh = math.floor(H / 3);
        local mi = math.max(F.EDGE or 12, F.inset(sfoot - hh, hh, left and 'left' or 'right'));
        x0 = left and mi or (W - mi - bw);
    end
    L.col_x = x0;
    if (F.pins.chat and F.pins.chat.y) then sfoot = F.pins.chat.y + 10; end
    local top = sfoot - math.floor(H / 3);   -- never past a third of the height
    -- something of ours beside the column's foot, well across it (a chip's Attack / Check capsule): the column narrows
    -- to stop short of it rather than lose its height
    for id, rr in pairs(rects) do
        if (id ~= 'chat' and type(rr) == 'table' and rr[3] and rr[2] < sfoot and rr[2] + rr[4] > top and rr[1] < x0 + bw and rr[1] + rr[3] > x0) then
            if (left and rr[1] - 8 - x0 >= 120) then bw = rr[1] - 8 - x0;
            elseif (not left and (x0 + bw) - (rr[1] + rr[3] + 8) >= 120) then local nb = (x0 + bw) - (rr[1] + rr[3] + 8); x0 = x0 + bw - nb; bw = nb; end
        end
    end
    local function under(rr)
        if (rr and rr[3] and rr[1] < x0 + bw and rr[1] + rr[3] > x0 and rr[2] < sfoot) then top = math.max(top, rr[2] + rr[4] + 6); end
    end
    for id, rr in pairs(rects) do if (id ~= 'chat' and type(rr) == 'table') then under(rr); end end
    under(F.plate_rect);
    F.chat_floor = top;
    L.room = sfoot - top;
    if (split) then return L.draw_split(F, env, sfoot, top); end
    -- the rows in time order (the newest at the foot), each to its stack (xi_ui_flow: cfg.flow; cfg.log_merge: one)
    local Flow = require('xi_ui_flow');
    local merge = F.cfg.log_merge == true;
    local party = party_set(ctx);
    local items, citems = {}, {};
    local function to(where, it) if (where == 'off') then return; end if (merge or where == 'chat') then items[#items + 1] = it; else citems[#citems + 1] = it; end end
    for _, b in ipairs(F.bubbles) do
        local it = { kind = 'chat', t = b.t, life = b.life, b = b, seq = (b.e and b.e.seq) or 0 };
        to(Flow.where(F.cfg, Flow.chat_key(b.e)), it);
    end
    local opts = { hide_others = false, hide_miss = F.cfg.log_hide_miss == true };
    local clife = merge and L.LIFE.combat or L.LIFE.combat_stack;
    for _, g in ipairs(L.groups(F, party, opts)) do
        if (pinned or now - g.t <= clife) then to(Flow.where(F.cfg, Flow.battle_key(g.p, party)), { kind = 'combat', t = g.t, life = clife, g = g }); end
    end
    local slife = merge and L.LIFE.system or L.LIFE.system_stack;
    for _, s in ipairs(L.sys) do
        if (pinned or now - s.t <= slife) then to((s.note or s.npc) and 'chat' or Flow.where(F.cfg, 'system'), { kind = 'system', t = s.t, life = slife, s = s }); end   -- (hot-stacks C: a float's notice on the chat side)
    end
    local function order(list)
        for i, it in ipairs(list) do it.i = i; end
        table.sort(list, function (a, b) if (a.t ~= b.t) then return a.t < b.t; end return a.i < b.i; end);
    end
    order(items); order(citems);
    local fade = F.cfg.fade or 1.5;
    local csz = K.hud(K.compact and 11 or 12);      -- combat / system rows: compact, lighter
    local size, cap = K.compact and 14 or 15, 12;
    -- (12-11e, Onzozo: "2 smokestacks horizontally on the same plane, scrolling up, with the combat being farthest left and
    -- then to the right being chat") side by side, the default (Customize: Stacks side by side; cfg.log_stacks)
    if (not merge and F.cfg.log_stacks ~= 'stacked') then
        return L.draw_side(F, env, { items = items, citems = citems, sfoot = sfoot, cfoot = ((F.land and not (L.tab_edge and (btn or L.grip))) or low_tab) and base or sfoot, left = left, pinned = pinned, now = now,
            csz = csz, size = size, cap = cap, fade = fade, Flow = Flow, party = party });
    end
    -- (fixes 12-11) the two stacks' rooms: chat at the foot, at most L.CHAT_ROOM of the height when combat is apart;
    -- the combat stack's foot where that room ends (whatever the chat holds: they never meet), up to under the left's
    -- chips, L.COMBAT_ROOM of the height at most
    local ctop, cfoot, cx0, cbw = nil, nil, nil, nil;
    if (not merge) then
        local room = math.max(60, math.floor(H * L.CHAT_ROOM));
        if (sfoot - top > room) then top = sfoot - room; end
        cfoot = top - 10;
        cbw = math.min(bw, L.COMBAT_W, math.floor(W * 0.42));
        cx0 = left and x0 or (x0 + bw - cbw);
        ctop = math.max((env.TOP or 54) + 4, cfoot - math.floor(H * L.COMBAT_ROOM));
        for id, rr in pairs(rects) do
            if (id ~= 'chat' and id ~= 'combat_stack' and type(rr) == 'table' and rr[3] and rr[1] < cx0 + cbw and rr[1] + rr[3] > cx0 and rr[2] < cfoot) then ctop = math.max(ctop, rr[2] + rr[4] + 6); end
        end
        if (F.plate_rect) then local rr = F.plate_rect; if (rr[1] < cx0 + cbw and rr[1] + rr[3] > cx0 and rr[2] < cfoot) then ctop = math.max(ctop, rr[2] + rr[4] + 6); end end
        F.chat_floor = top;
        L.room = sfoot - top;
    end
    -- one stack: its rows measured (the newest that fit; short of room the oldest combat and system rows give way
    -- first, chat last), drawn from its foot up. A short room: chat as one-line rows, its name in the channel's colour
    local function stack(list, sx0, sbw, sfoot2, stop, cap_n)
        local drawn = {};
        -- (fixes 12-11, Onzozo: "I expected the chat float to be left aligned with the left edge of the screen") turned, the
        -- stack sits on the screen's own edge (F.inset: the island's band and the rounded corners only).
        -- (fixes 12-11b, Onzozo: "What's up with this alignment") ONE left edge per stack, this frame: the inset of the
        -- stack's whole room (stop .. sfoot2), never a row's own height - per row, the rows level with the island were
        -- indented and the rest were not (two edges in one stack). Every row of the stack is drawn at L.anchor[stack]
        local anchor = sx0;
        if (F.land and F.inset and not pinned) then anchor = math.min(sx0, F.inset(stop, math.max(1, sfoot2 - stop), left and 'left' or 'right')); end
        L.anchor = L.anchor or {};
        L.anchor[(list == items) and 'chat' or 'combat'] = anchor;
        local function edge_x() return anchor; end
        local tight = (sfoot2 - stop) < 170 or list ~= items;
        local function measure(it)
            if (it.kind ~= 'chat' or tight) then return csz + 7 + 3; end
            local b, e = it.b, it.b.e;
            if (b.lines == nil or b.bw ~= sbw or b.lsize ~= size) then
                b.bw, b.lsize = sbw, size;
                local lines, cutb = K.wrap_n(e.text or '', size, sbw - 24, L.float_n(F));   -- (hot-chat) the shared rule
                b.lines, b.cut = lines, cutb;
                local tw = 0;
                for _, l in ipairs(lines) do tw = math.max(tw, K.tw(l, size)); end
                local head = b.own and '' or (e.who or '');
                if (e.ch == 'tell' and b.own and e.peer) then head = 'To ' .. e.peer; end
                b.head = head;
                tw = math.max(tw, K.tw(head, cap, 'semibold'));
                b.w = math.min(sbw, tw + 24);
                b.h = 8 + ((head ~= '') and (cap + 3) or 0) + #lines * (size + 3) + 5;
            end
            return b.h + 6;
        end
        local pick, total = {}, 0;
        for i = #list, math.max(1, #list - (cap_n - 1)), -1 do local it = list[i]; it.h = measure(it); pick[#pick + 1] = it; total = total + it.h; end
        for _, chat in ipairs({ false, true }) do
            for k = #pick, 1, -1 do
                if (total <= sfoot2 - stop) then break; end
                if ((pick[k].kind == 'chat') == chat) then total = total - pick[k].h; table.remove(pick, k); end
            end
        end
        local y = sfoot2;
        local ztop = sfoot2;
        for _, it in ipairs(pick) do
            local age = now - it.t;
            local a = pinned and 1 or math.max(0, math.min(1, (it.life - age) / fade));
            if (it.kind == 'chat' and tight) then
                local b, e = it.b, it.b.e;
                local rh = csz + 7;
                y = y - rh - 3;
                local who = b.own and ((e.ch == 'tell' and e.peer) and ('To ' .. e.peer) or 'You') or (e.who or '');
                local segs = { { who .. ':', ch_col(e.ch), 'semibold' }, { e.text or '', C.label } };
                local tw = fit_segs(segs, csz, sbw - 16);
                local rw = math.min(sbw, tw + 16);
                local rx = left and edge_x(y, rh) or (sx0 + sbw - rw);
                b.rect = { rx, y, rw, rh };
                glass(F, dl, rx, y, rw, rh, rh * 0.5, a, true, b.own and K.fade(C.tint, 0.8) or nil);
                local tx = rx + 9;
                for _, sg in ipairs(segs) do K.text(dl, tx, y + 3, csz, K.fade(sg[2], a), sg[1], sg[3]); tx = tx + sg.w + 5; end
                drawn[#drawn + 1] = { kind = 'chat', rect = b.rect, b = b, size = csz };
            elseif (it.kind == 'chat') then
                local b, e = it.b, it.b.e;
                y = y - b.h - 6;
                local bx = left and edge_x(y, b.h) or (sx0 + sbw - b.w);
                b.rect = { bx, y, b.w, b.h };
                glass(F, dl, bx, y, b.w, b.h, 14, a, true, b.own and K.fade(C.tint, 0.8) or nil);
                local ty = y + 7;
                if (b.head ~= '') then
                    K.text(dl, bx + 12, ty, cap, K.fade(ch_col(e.ch), a), b.head, 'semibold');
                    ty = ty + cap + 3;
                end
                for _, l in ipairs(b.lines) do
                    K.text(dl, bx + 12, ty, size, K.fade(C.label, a), l);
                    ty = ty + size + 3;
                end
                drawn[#drawn + 1] = { kind = 'chat', rect = b.rect, b = b, size = size, cut = b.cut, lines = b.lines };
            else
                local rh = csz + 7;
                y = y - rh - 3;
                local segs, kc;
                if (list ~= items) then   -- (12-11e) the combat stack: the compact form (xi_ui_combatfmt)
                    local pcs, kc2 = L.pieces(it, L.who(F, ctx));
                    local tw = L.fit_pieces(pcs, csz, sbw - 14);
                    local rw = math.min(sbw, tw + 14);
                    local rx = left and edge_x(y, rh) or (sx0 + sbw - rw);
                    local t = tok(F);
                    K.rect(dl, rx, y, rw, rh, K.fade(t.glass_strong or C.elevated, a * ((it.kind == 'system') and 0.8 or 1)), rh * 0.5);
                    L.draw_pieces(dl, pcs, rx + 7, y, rh, csz, a);
                    drawn[#drawn + 1] = { kind = it.kind, rect = { rx, y, rw, rh }, g = it.g, s = it.s, size = csz, kc = kc2 };
                else
                if (it.kind == 'combat') then segs, kc = segs_of(it.g);
                else segs, kc = { { it.s.e.text or '', C.label2 } }, C.label3; end
                local tw = fit_segs(segs, csz, sbw - 16);
                local rw = math.min(sbw, tw + 16);
                local rx = left and edge_x(y, rh) or (sx0 + sbw - rw);
                local t = tok(F);
                K.rect(dl, rx, y, rw, rh, K.fade(t.glass_strong or C.elevated, a * ((it.kind == 'system') and 0.8 or 1)), rh * 0.5);
                if (it.kind == 'combat') then K.rect(dl, rx + 3, y + 4, 2, rh - 8, K.fade(kc, 0.9 * a), 1); end
                local tx = rx + 9;
                for _, sg in ipairs(segs) do
                    K.text(dl, tx, y + 3, csz, K.fade(sg[2], a), sg[1], sg[3]);
                    tx = tx + sg.w + 5;
                end
                drawn[#drawn + 1] = { kind = it.kind, rect = { rx, y, rw, rh }, g = it.g, s = it.s, size = csz };
                end
            end
            ztop = y;
        end
        return drawn, ztop;
    end
    -- the chat stack, then the combat stack above it (its rows are pictures only: never a finger). Its foot is fixed
    -- where the chat's room ends; short of room for two rows there (the cover screen, turned or the drawer open) it
    -- comes down to just above the chat rows drawn
    local cdrawn, ztop = stack(items, x0, bw, sfoot, top, 14);
    for _, d in ipairs(cdrawn) do d.stack = 'chat'; L.drawn[#L.drawn + 1] = d; end
    L.combat_rect, rects.combat_stack = nil, nil;
    local two_rows = 2 * (csz + 10);
    if (not merge and cfoot and cfoot - ctop < two_rows) then cfoot = math.max(cfoot, ((#cdrawn > 0) and ztop or sfoot) - 10); end
    L.dbg = { top = top, sfoot = sfoot, cfoot = cfoot, ctop = ctop, nc = #citems, n = #items };
    if (not merge and #citems > 0 and cfoot - ctop >= two_rows) then
        local cd, cz = stack(citems, cx0, cbw, cfoot, ctop, L.COMBAT_N);
        if (#cd > 0) then
            L.combat_rect = { cx0, cz, cbw, cfoot - cz };
            for _, d in ipairs(cd) do d.stack = 'combat'; L.drawn[#L.drawn + 1] = d; end
        end
    end
    if (#cdrawn == 0) then rects.chat = nil; L.stack_rect = nil;   -- (r17f integrator) no rows: no column claimed (place()'s 10 pt marker gone)
    else
        L.stack_rect = { x0, ztop, bw, sfoot - ztop };
        rects.chat = { x0, ztop, bw, sfoot - ztop };
    end
    if (L.combat_rect) then rects.combat_stack = L.combat_rect; end
    -- the touches (fixes 12-11, Onzozo: "when running around I am accidentally hitting the floating chat"): by default
    -- none, every touch on the stacks is the game's (the move stick, the camera); xi_ui_flow's cfg.chat_tap. When they
    -- may: only the chat rows (between them the picture is the game's); a chat row types its reply at once, a combat or
    -- system row never types; a swipe across (right; left with Controls on the left) pulls the columns out
    L.touch_chat(F, env, cdrawn, ztop, sfoot, left, now);
end

-- the chat stack's touches (both arrangements): cfg.chat_tap (xi_ui_flow) lets them or not
-- (hot-chat) a cut floating line: one tap opens the drawer at that line, whole (whatever cfg.chat_tap says: only the
-- cut rows take that tap). The drawer's column and the item the line is there
function L.reader_of(F, d, W, H)
    local two = (W < 520 or H < 520);
    local e = (d.b and d.b.e) or (d.s and d.s.e);
    if (d.b or (d.s and d.s.npc)) then
        for _, c in ipairs(L.comm) do if (c.e == e) then return 1, c; end end
        return nil;
    end
    if (d.s) then return two and 2 or 3, d.s; end
    return nil;
end
function L.open_reader(F, d, now, W, H)
    local col, item = L.reader_of(F, d, W, H);
    F.combat_out = true; F.combat_out_t = now;
    if (col) then L.jump = { col = col, item = item, t = now }; end
    L.reader_opened = { col = col, item = item };
    return col ~= nil;
end
function L.touch_chat(F, env, cdrawn, ztop, sfoot, left, now)
    local ctx = env.ctx;
    for i, d in ipairs(cdrawn) do
        if (d.cut and F.drawer) then
            local rr = d.rect;
            local z = K.zone('##fu_f_cutrow' .. i, rr[1], rr[2], rr[3], rr[4]);
            env.hit(rr[1], rr[2], rr[3], rr[4]);
            if (K.hit(z, 'tap', rr[1], rr[2], rr[3], rr[4])) then
                K.haptic('light'); env.flog('log: a cut line opened whole (the drawer)');
                L.open_reader(F, d, now, env.W, env.H);
            end
        end
    end
    local Flow = require('xi_ui_flow');
    L.taps_on = Flow.taps(F.cfg, false);
    if (#cdrawn > 0 and F.drawer and ctx and L.taps_on) then
        -- (r17r3) the zone as wide as the widest row, not the whole column: past the rows it took presses meant for the
        -- fan's buttons drawn over there later (replay 0061: ImGui gives a press to the first item under it)
        local zx0, zx1 = math.huge, -math.huge;
        for _, d in ipairs(cdrawn) do zx0 = math.min(zx0, d.rect[1]); zx1 = math.max(zx1, d.rect[1] + d.rect[3]); end
        local z = K.zone('##fu_f_chatstack', zx0, ztop, zx1 - zx0, sfoot - ztop);
        for _, d in ipairs(cdrawn) do
            local rr = d.rect;
            env.hit(rr[1], rr[2], rr[3], rr[4]);
            if (d.kind == 'chat' and ctx.compose and L.find == nil and K.hit(z, 'tap', rr[1], rr[2], rr[3], rr[4])) then
                local pre = L.reply_prefix(d.b.e);
                env.flog('log: reply ' .. pre);
                ctx.compose(pre);
            end
        end
        if (z.swipe == (left and 'right' or 'left')) then F.combat_out = true; F.combat_out_t = now; K.haptic('light'); env.flog('log: pulled out'); end
    end
end

-------------------------------------------------------------------------------- the compact combat rows (12-11e)

local Cf = require('xi_ui_combatfmt');
L.Cf = Cf;

-- who is who for the compact form: you, the party, your pet, the current target; cfg.log_actor letters (2, 3, 0 full)
function L.who(F, ctx)
    local w = { party = {}, n = tonumber(F.cfg and F.cfg.log_actor) or 3 };
    for i, m in ipairs((ctx and ctx.party) or {}) do
        if (m.name) then w.party[m.name] = true; if (i == 1) then w.me = m.name; end end
    end
    -- the current target (ctx.target is not refreshed while engaged: the entity read by its index, once a frame)
    if (ctx and ctx.tidx and ctx.tidx ~= 0) then
        if (L.tgt_frame ~= K.frame_no or L.tgt_idx ~= ctx.tidx) then
            L.tgt_frame, L.tgt_idx = K.frame_no, ctx.tidx;
            local ok, e = pcall(G.entity, ctx.tidx);
            L.tgt_name = (ok and type(e) == 'table') and e.name or nil;
        end
        w.target = L.tgt_name;
    end
    if (w.target == nil and ctx and ctx.target) then w.target = ctx.target.name; end
    if (w.target) then w.target = (tostring(w.target):gsub('^[Tt]he ', '')); end
    local now = G.now();
    if (L.pet_t == nil or now - L.pet_t > 1 or now < L.pet_t) then   -- (the pet's name: read once a second)
        L.pet_t = now;
        local Pb = package.loaded['xi_ui_petbar'];
        local ok, p = pcall(function () return Pb and Pb.pet and Pb.pet() or nil; end);
        L.pet_name = (ok and type(p) == 'table') and p.name or nil;
    end
    w.pet = L.pet_name;
    if (L.icons_on(F)) then
        w.icons = L.icon_map(F, ctx and ctx.party or {});
        w.icon_by = {};
        local okc, Cf2 = pcall(require, 'xi_ui_combatfmt');
        for name, info in pairs(w.icons) do
            w.icon_by[name] = info;
            if (okc) then local cutn = Cf2.actor(name, w.n); if (w.icon_by[cutn] == nil or w.icon_by[cutn] == info) then w.icon_by[cutn] = info; else w.icon_by[cutn] = false; end end
        end
    end
    return w;
end

-- (hot-chat icons, Onzozo: "allow an icon mode instead of names in the log, like based on the job in the party. Or if it's
-- a trust just the icon of the trust") cfg.log_names_mode 'icons' (Customize: Names in log): a party member's name
-- is their main job's emblem (xi_ui_art's pictograms, read from the party data every frame: a job change shows at
-- once), a trust its portrait, you your own job. Two on one job: the emblem and a small first letter (two letters
-- when those clash too). No job and no portrait: the name, never a blank. Enemies and others: their names
function L.icons_on(F) return F.cfg.log_names_mode == 'icons'; end
function L.icon_map(F, members)
    local out, byjob = {}, {};
    for i, m in ipairs(members or {}) do
        local name = type(m) == 'table' and m.name or nil;
        if (type(name) == 'string' and name ~= '' and out[name] == nil) then
            local trust = m.trust == true or (G.is_trust and G.is_trust(m)) or false;
            local pic;
            if (trust) then
                local okT, Tr = pcall(require, 'xi_ui_trusts');
                if (okT and type(Tr) == 'table' and Tr.portrait) then local ok, r = pcall(Tr.portrait, name); if (ok) then pic = r; end end
            end
            local job = (F.member_job and F.member_job(m)) or m.job;
            job = (type(job) == 'string') and job:match('^(%u%u%u)') or nil;
            if (job == 'NON') then job = nil; end
            if (pic or job) then
                local info = { name = name, job = job, pic = pic, trust = trust, me = (i == 1) };
                out[name] = info;
                if (not pic) then byjob[job] = byjob[job] or {}; table.insert(byjob[job], info); end
            end
        end
    end
    for _, list in pairs(byjob) do
        if (#list > 1) then
            for len = 1, 3 do
                local seen = {};
                for _, inf in ipairs(list) do local l = inf.name:sub(1, len); l = l:sub(1, 1):upper() .. l:sub(2); inf.letter = l; seen[l] = (seen[l] or 0) + 1; end
                local clash = false;
                for _, c in pairs(seen) do if (c > 1) then clash = true; end end
                if (not clash) then break; end
            end
        end
    end
    return out;
end
-- the emblem (or portrait) in a square of s at x, y; its letter after it. The width drawn
function L.draw_icon(dl, info, x, y, s, a)
    local C = K.C;
    local Art = package.loaded['xi_ui_art'] or require('xi_ui_art');
    local drawn = false;
    if (info.pic) then
        K.circle(dl, x + s * 0.5, y + s * 0.5, s * 0.5, C.fill or C.elevated);
        drawn = Art.image(dl, info.pic, x, y, s, s, s * 0.5, (a and a < 1) and K.fade(C.on_color, a) or nil) == true;
    end
    if (not drawn) then Art.job(dl, info.job, x, y, s); end
    local w = s;
    if (info.letter) then
        local ls = math.max(8, s - 3);
        K.text(dl, x + s + 1, y + s - ls - 1, ls, K.fade(C.label, a or 1), info.letter, 'bold');
        w = w + 1 + K.tw(info.letter, ls, 'bold');
    end
    return w;
end

-- a stack item's compact pieces (Cf.compact) and its colour: a combat row (a group: its last line; combined, the sum
-- and "x3") or a system row
local pieces0;
function L.pieces(it, who)
    local pcs, kc = pieces0(it, who);
    local by = who and who.icon_by;
    if (by and pcs) then
        for k, pc in ipairs(pcs) do
            if (pc.t == 'text' and pc.s) then
                local nm = pc.s:gsub(':$', '');
                local info = by[nm];
                if (info) then pcs[k] = { t = 'icon', info = info, letter = info.letter, s = pc.s, col = pc.col }; end
            end
        end
    end
    return pcs, kc;
end
pieces0 = function (it, who)
    local C = K.C;
    if (it.kind == 'combat' and it.g) then
        local g = it.g;
        local c = g.lines[#g.lines];
        c.cf = c.cf or Cf.parse(c.e.text);
        local p = c.cf;
        if (g.n > 1) then
            local q = {};
            for k, v in pairs(p) do q[k] = v; end
            if (q.n) then q.n = g.sum; end
            p = q;
        end
        local pcs, kc = Cf.compact(p, who, C);
        if (g.n > 1) then pcs[#pcs + 1] = { t = 'text', s = 'x' .. g.n, col = C.label3 }; end
        return pcs, kc;
    end
    if (it.kind == 'system' and it.s and it.s.note) then   -- (hot-stacks C) a float's notice: its words in its tone
        return { { t = 'text', s = it.s.e.text or '', col = C[it.s.note] or C.label, weight = 'semibold' } }, C[it.s.note] or C.label;
    end
    if (it.kind == 'system' and it.s) then
        it.s.cf = it.s.cf or Cf.parse(it.s.e.text);
        if ((it.s.n or 1) > 1 and it.s.names) then   -- (hot-stacks B) one action's statuses: one row
            local q = {};
            for k, v in pairs(it.s.cf) do q[k] = v; end
            local lbl, count = L.status_label(it.s.names);
            q.s = lbl;
            local pcs, kc = Cf.compact(q, who, C);
            if (count) then pcs[#pcs + 1] = { t = 'text', s = 'x' .. it.s.n, col = C.label3 }; end
            return pcs, kc;
        end
        return Cf.compact(it.s.cf, who, C);
    end
    local e = it.b and it.b.e or {};   -- a chat line sent to the combat column: its sender's name cut, then the words
    return { { t = 'text', s = Cf.actor(e.who or '', who and who.n or 3) .. ':', col = ch_col(e.ch), weight = 'semibold' }, { t = 'text', s = e.text or '', col = C.label } }, ch_col(e.ch);
end

-- fitted to room, a number never cut (a cut "3,1..." is a wrong number, worse than none): first the target goes (its
-- mark and name), then the plain words shorten and go (a spell's name, "kick"), then the MB / SC tag, then the actor's
-- name. A line with no number in it (a drop, a buff, a chat line) only shortens its words, as before
function L.is_num(pc) return pc.t == 'text' and tostring(pc.s):match('^[%-x]?%d[%d,]*g?$') ~= nil; end
function L.fit_pieces(pcs, size, room)
    local tw = Cf.measure(pcs, size, K.tw, 4);
    if (tw <= room) then return tw; end
    for k = 1, #pcs do
        if (pcs[k].t == 'glyph' and pcs[k].g == 'fx_to') then for j = #pcs, k, -1 do table.remove(pcs, j); end break; end
    end
    tw = Cf.measure(pcs, size, K.tw, 4);
    local num = false;
    for _, pc in ipairs(pcs) do if (L.is_num(pc)) then num = true; end end
    local function pass(want_it)
        for k = #pcs, 1, -1 do
            if (tw <= room) then return; end
            local pc = pcs[k];
            if (pc.t == 'text' and not L.is_num(pc) and want_it(pc)) then
                local want = pc.w - (tw - room);
                local s = (want >= 14) and K.fit(pc.s, size, want, pc.weight) or nil;
                -- (one letter and dots says nothing: beside a number the word goes instead)
                if (num and (s == nil or #(s:gsub('%.+$', '')) < 2)) then
                    tw = tw - pc.w - 4; table.remove(pcs, k);
                elseif (pc.w > 16) then
                    pc.s = s or K.fit(pc.s, size, 14, pc.weight);
                    local nw = K.tw(pc.s, size, pc.weight);
                    tw = tw - (pc.w - nw); pc.w = nw;
                end
            end
        end
    end
    pass(function (pc) return pc.weight ~= 'semibold'; end);
    if (num) then pass(function (pc) return pc.s == 'MB' or pc.s == 'SC'; end); end
    pass(function (pc) return pc.weight == 'semibold'; end);
    return tw;
end

-- the float icons lane's registry (nil when it is not there or switched off: the drawn marks)
function L.Fi()
    if (L.fi_mod == nil) then local ok, m = pcall(require, 'xi_ui_floaticons'); L.fi_mod = (ok and type(m) == 'table') and m or false; end
    local Fi = L.fi_mod;
    if (not Fi) then return nil; end
    local ok, on = pcall(Fi.on);
    return (ok and on) and Fi or nil;
end

function L.draw_pieces(dl, pcs, x, y, rh, size, a)
    for _, pc in ipairs(pcs) do
        if (pc.t == 'glyph') then
            local gs = size + (pc.big and 5 or 2);
            -- the painted icon (xi_ui_floaticons; cfg.float_icons, Pictures on), centred in the mark's square; else drawn
            local Fi = pc.fi and L.Fi() or nil;
            local done = false;
            if (Fi) then
                local ps = pc.big and gs + 2 or gs;
                local ok, r = pcall(Fi.draw, dl, Fi.cat(pc.fi), math.floor(x + (pc.w - ps) * 0.5 + 0.5), math.floor(y + (rh - ps) * 0.5 + 0.5), ps, { a = a });
                done = ok and r == true;
            end
            if (not done) then K.glyph(dl, pc.g, x + pc.w * 0.5, y + rh * 0.5, gs, K.fade(pc.col, a), math.max(1.2, size / 9), pc.big); end
        elseif (pc.t == 'icon') then
            local s = size + 2;
            L.draw_icon(dl, pc.info, x, y + (rh - s) * 0.5, s, a);
        else
            K.text(dl, x, y + 3, size, K.fade(pc.col, a), pc.s, pc.weight);
        end
        x = x + pc.w + 4;
    end
end

-------------------------------------------------------------------------------- side by side (12-11e)
-- Onzozo: "2 smokestacks horizontally on the same plane, scrolling up, with the combat being farthest left and then to
-- the right being chat, both working simultaneously ... give more room to the chat because that stuff matters".
-- Both columns stand on ONE foot (the stack's foot, over the chat button), rising to the same cap (a third of the
-- height). Combat: a narrow column on the screen's edge (L.SIDE_COMBAT of the room, L.SIDE_CMIN .. L.SIDE_CMAX pt), its
-- rows the compact form. Chat: right beside it, the rest of the room (at most L.SIDE_CHAT_MAX). Neither crosses the
-- other. Each keeps off everything of ours (this frame's rects, the target plate), the game's kept windows
-- (F.game_keep) and iOS's keep-out: a thing across a column's inner edge (or the chat column's first L.SIDE_MINW) caps
-- that column's top above it; a thing further in only narrows the chat rows level with it. Controls on the left: the
-- same mirrored (combat on the right edge, chat inward of it).
L.SIDE_COMBAT, L.SIDE_CMIN, L.SIDE_CMAX = 0.24, 104, 150;
L.SIDE_GAP, L.SIDE_MINW, L.SIDE_CHAT_MAX = 6, 96, 400;
L.SIDE_N = 20;          -- combat rows at most (every hit its own: a busy fight fills the column)

function L.side_geo(F, env, sfoot, left, top)
    local W, H, M = env.W, env.H, env.M;
    local aw = F.land and math.floor(W * 0.55) or (W - 2 * M);
    -- the combat column's width by the screen alone (the tray opening never moves the chat column sideways)
    local cw = math.max(L.SIDE_CMIN, math.min(L.SIDE_CMAX, math.floor(aw * L.SIDE_COMBAT)));
    if (env.maxw and env.maxw < aw) then aw = math.floor(env.maxw); end   -- (the job's panel at the right: chat narrower)
    aw = math.max(aw, cw + L.SIDE_GAP + L.SIDE_MINW);
    local chw = math.min(aw - cw - L.SIDE_GAP, L.SIDE_CHAT_MAX);
    local tcap = sfoot - math.floor(H / 3);
    -- the outer edge: the margin; turned, the screen's own edge where the island is not (one edge for both columns)
    local edge = M;
    -- (over the rows' own height: from the columns' top, once known, to the foot)
    local rt = math.max(tcap, top or tcap);
    if (F.land and F.inset and F.pins.chat == nil) then edge = math.min(M, F.inset(rt, math.max(1, sfoot - rt), left and 'left' or 'right')); end
    if (F.land) then edge = math.max(edge, F.EDGE or 12); end   -- (hot-chat float) inside the safe area, with a margin: never the screen's very edge
    local g = { foot = sfoot, cap = tcap, cw = cw, chw = chw, edge = edge };
    if (left) then g.cx = edge; g.hx = edge + cw + L.SIDE_GAP;
    else g.cx = W - edge - cw; g.hx = g.cx - L.SIDE_GAP - chw; end
    return g;
end

-- what the columns keep off this frame: { x, y, w, h }
function L.side_obstacles(F, rects)
    local list = {};
    for id, rr in pairs(rects) do
        if (id ~= 'chat' and id ~= 'combat_stack' and id ~= 'logsplit' and type(rr) == 'table' and rr[3] and rr[4]) then list[#list + 1] = rr; end
    end
    if (F.plate_rect) then list[#list + 1] = F.plate_rect; end
    for _, k in ipairs(F.game_keep or {}) do list[#list + 1] = k; end
    for _, k in ipairs(F.keepout or {}) do list[#list + 1] = k; end
    return list;
end

-- s: { items, citems, sfoot, left, pinned, now, csz, size, cap, fade, Flow, party }
function L.draw_side(F, env, s)
    local C = K.C;
    local dl, ctx, rects = env.dl, env.ctx, env.rects;
    local left, pinned, now, sfoot = s.left, s.pinned, s.now, s.sfoot;
    local csz, size, cap, fade = s.csz, s.size, s.cap, s.fade;
    local cfoot = math.max(sfoot, s.cfoot or sfoot);   -- (hot-stacks A) the combat column on the baseline (the tab beside it)
    local g = L.side_geo(F, env, cfoot, left);
    local obs = L.side_obstacles(F, rects);
    -- (hot-stacks A) the tray's left end: the chat column ends before it (narrowed) when there is room for it, else stands
    -- above it; never a row over it
    local jr = rects.job;
    local function tray_fit1(jr)
        if (not (jr and jr[3] and jr[2] < sfoot and jr[2] + jr[4] > sfoot - 40)) then return; end
        if (left and jr[1] < g.hx + g.chw and jr[1] + jr[3] > g.hx) then
            if (jr[1] - 8 - g.hx >= L.SIDE_MINW + 40) then g.chw = math.floor(jr[1] - 8 - g.hx); else sfoot = math.min(sfoot, jr[2] - 6); end
        elseif (not left and jr[1] + jr[3] > g.hx and jr[1] < g.hx + g.chw) then
            local nx = jr[1] + jr[3] + 8;
            if (g.hx + g.chw - nx >= L.SIDE_MINW + 40) then g.chw = math.floor(g.hx + g.chw - nx); g.hx = nx; else sfoot = math.min(sfoot, jr[2] - 6); end
        end
    end
    -- the tray, then the pet bar's capsule (a row over the tray's end)
    local function tray_fit() tray_fit1(jr); tray_fit1(F.PetBar and F.PetBar.rect); end
    tray_fit();
    -- (hot-stacks D) turned with the pad drawer open: nothing of ours above 35% of the screen from its foot
    local low = (F.land and F.drawer and F.drawer.open and F.H_full) and math.floor(F.H_full * 0.65) or nil;
    -- each column's top: under anything across its inner part (its cap a third of the height over its own foot)
    local function top_of(x0, x1, ft)
        local top = ft - math.floor(env.H / 3);
        if (low) then top = math.max(top, low); end
        for _, o in ipairs(obs) do
            if (o[1] < x1 and o[1] + o[3] > x0 and o[2] < ft and o[2] + o[4] > top) then top = math.max(top, o[2] + o[4] + 6); end
        end
        return top;
    end
    local function tops()
        return top_of(g.cx, g.cx + g.cw, cfoot), left and top_of(g.hx, g.hx + L.SIDE_MINW, sfoot) or top_of(g.hx + g.chw - L.SIDE_MINW, g.hx + g.chw, sfoot);
    end
    local ctop, htop = tops();
    -- turned: the edge again over the rows' real height (a top corner the rows never reach does not push them in)
    local g2 = L.side_geo(F, env, cfoot, left, math.min(ctop, htop));
    if (g2.edge ~= g.edge) then
        g = g2;
        tray_fit();
        ctop, htop = tops();
    end
    -- a chat row's room level with y0 .. y1: x0 .. x1 (narrowed by a thing further in)
    local function room(y0, y1)
        local x0, x1 = g.hx, g.hx + g.chw;
        for _, o in ipairs(obs) do
            if (o[2] < y1 and o[2] + o[4] > y0 and o[1] < x1 and o[1] + o[3] > x0) then
                if (left) then x1 = math.min(x1, o[1] - 8); else x0 = math.max(x0, o[1] + o[3] + 8); end
            end
        end
        return x0, x1;
    end
    L.side = { foot = sfoot, cfoot = cfoot, combat = { g.cx, ctop, g.cw, cfoot - ctop }, chat = { g.hx, htop, g.chw, sfoot - htop }, edge = g.edge };
    L.side_live = true;
    F.chat_floor = math.min(ctop, htop);
    L.room = sfoot - htop;
    L.col_x = g.hx;
    L.anchor = { chat = g.hx, combat = g.cx };
    local t = tok(F);
    local who = L.who(F, ctx);
    local function alpha(it) return pinned and 1 or math.max(0, math.min(1, (it.life - (now - it.t)) / fade)); end
    -- the chat column: bubbles with room (170 pt and more), else one-line rows
    local cdrawn, hz = {}, sfoot;
    do
        local tight = (sfoot - htop) < 170;
        local y = sfoot;
        local n = 0;
        for i = #s.items, 1, -1 do
            if (n >= 14) then break; end
            local it = s.items[i];
            local a = alpha(it);
            if (it.kind == 'chat' and not tight) then
                local b, e = it.b, it.b.e;
                local function measure(w)
                    if (b.lines == nil or b.bw ~= w or b.lsize ~= size) then
                        b.bw, b.lsize = w, size;
                        local lines, cut = K.wrap_n(e.text or '', size, w - 24, L.float_n(F));
                        b.lines, b.cut = lines, cut;
                        local tw = 0;
                        for _, l in ipairs(lines) do tw = math.max(tw, K.tw(l, size)); end
                        local head = b.own and '' or (e.who or '');
                        if (e.ch == 'tell' and b.own and e.peer) then head = 'To ' .. e.peer; end
                        b.head = head;
                        tw = math.max(tw, K.tw(head, cap, 'semibold'));
                        b.w = math.min(w, tw + 24);
                        b.h = 8 + ((head ~= '') and (cap + 3) or 0) + #lines * (size + 3) + 5;
                    end
                end
                if (b.fn ~= L.float_n(F)) then b.fn = L.float_n(F); b.lines = nil; end
                local x0, x1 = room(y - (b.h or 60) - 6, y);
                measure(math.floor(x1 - x0));
                local x0b, x1b = room(y - b.h - 6, y);
                if (x1b - x0b < x1 - x0) then x0, x1 = x0b, x1b; measure(math.floor(x1 - x0)); end
                if (x1 - x0 < L.SIDE_MINW - 8 or y - b.h < htop) then break; end
                y = y - b.h;
                local bx = left and x0 or (x1 - b.w);
                b.rect = { bx, y, b.w, b.h };
                glass(F, dl, bx, y, b.w, b.h, 14, a, true, b.own and K.fade(C.tint, 0.8) or nil);
                local ty = y + 7;
                local ic = (b.head ~= '' and who.icons) and who.icons[e.who or ''] or nil;
                if (ic) then L.draw_icon(dl, ic, bx + 12, ty, cap + 2, a); ty = ty + cap + 3;   -- (hot-chat icons) the speaker's emblem
                elseif (b.head ~= '') then K.text(dl, bx + 12, ty, cap, K.fade(ch_col(e.ch), a), b.head, 'semibold'); ty = ty + cap + 3; end
                for _, l in ipairs(b.lines) do K.text(dl, bx + 12, ty, size, K.fade(C.label, a), l); ty = ty + size + 3; end
                cdrawn[#cdrawn + 1] = { kind = 'chat', rect = b.rect, b = b, size = size, stack = 'chat', cut = b.cut, lines = b.lines };
                hz = y;
                y = y - 6;
            elseif ((it.kind == 'system' and not it.s.note) or it.kind == 'chat') then   -- (a float's own notice: one line; the drawer has it whole)
                -- (hot-chat float) a system / NPC line, a chat line in a short room: wrapped at the column's width, at
                -- most L.float_n lines (cut at a word, one tap from the whole), never a 20-letter pill
                local x0, x1 = room(y - (csz + 7), y);
                if (x1 - x0 < L.SIDE_MINW - 8) then break; end
                local head, text, hc = '', nil, nil;
                if (it.kind == 'chat') then
                    local b, e = it.b, it.b.e;
                    head = (b.own and ((e.ch == 'tell' and e.peer) and ('To ' .. e.peer) or 'You') or (e.who or '')) .. ':';
                    text, hc = head .. ' ' .. (e.text or ''), ch_col(e.ch);
                else
                    text = L.rep_text(it.s.e.text, it.s.rep);
                    if (it.s.npc) then head = 'NPC'; text = 'NPC ' .. text; hc = C.label; end
                end
                local lines, cut = K.wrap_n(text, csz, x1 - x0 - 18, L.float_n(F));
                local rh = #lines * (csz + 3) + 4;
                if (y - rh < htop) then break; end
                local x0b, x1b = room(y - rh, y);
                if (x1b - x0b < x1 - x0) then x0, x1 = x0b, x1b; lines, cut = K.wrap_n(text, csz, x1 - x0 - 18, L.float_n(F)); rh = #lines * (csz + 3) + 4; end
                if (x1 - x0 < L.SIDE_MINW - 8 or y - rh < htop) then break; end
                y = y - rh;
                local tw = 0;
                for _, l in ipairs(lines) do tw = math.max(tw, K.tw(l, csz)); end
                local rw = math.min(x1 - x0, tw + 18);
                local rx = left and x0 or (x1 - rw);
                local rect = { rx, y, rw, rh };
                if (it.kind == 'chat') then
                    it.b.rect = rect;
                    glass(F, dl, rx, y, rw, rh, math.min(rh * 0.5, 11), a, true, it.b.own and K.fade(C.tint, 0.8) or nil);
                else
                    K.rect(dl, rx, y, rw, rh, K.fade(t.glass_strong or C.elevated, a * 0.8), math.min(rh * 0.5, 11));
                end
                local col = (it.kind == 'system' and not it.s.npc) and ((it.s.note and C[it.s.note]) or C.label2) or C.label;
                for li, l in ipairs(lines) do
                    local ly = y + 2 + (li - 1) * (csz + 3);
                    if (li == 1 and head ~= '' and l:sub(1, #head) == head) then
                        local hw = K.tw(head, csz, 'semibold');
                        K.text(dl, rx + 9, ly, csz, K.fade(hc or col, a), head, 'semibold');
                        K.text(dl, rx + 9 + hw + 4, ly, csz, K.fade(col, a), (l:sub(#head + 1):gsub('^%s+', '')));
                    else
                        K.text(dl, rx + 9, ly, csz, K.fade(col, a), l);
                    end
                end
                cdrawn[#cdrawn + 1] = { kind = it.kind, rect = rect, b = it.b, s = it.s, size = csz, stack = 'chat', cut = cut, lines = lines };
                hz = y;
                y = y - 3;
            else
                local rh = csz + 7;
                if (y - rh < htop) then break; end
                local x0, x1 = room(y - rh, y);
                if (x1 - x0 < L.SIDE_MINW - 8) then break; end
                y = y - rh;
                local segs, kc;
                if (it.kind == 'chat') then
                    local b, e = it.b, it.b.e;
                    local whos = b.own and ((e.ch == 'tell' and e.peer) and ('To ' .. e.peer) or 'You') or (e.who or '');
                    segs = { { whos .. ':', ch_col(e.ch), 'semibold' }, { e.text or '', C.label } };
                elseif (it.kind == 'combat') then segs, kc = segs_of(it.g);
                else segs = { { it.s.e.text or '', (it.s.note and C[it.s.note]) or C.label2, it.s.note and 'semibold' or nil } }; end
                local tw = fit_segs(segs, csz, x1 - x0 - 16);
                local rw = math.min(x1 - x0, tw + 16);
                local rx = left and x0 or (x1 - rw);
                local rect = { rx, y, rw, rh };
                if (it.kind == 'chat') then
                    it.b.rect = rect;
                    glass(F, dl, rx, y, rw, rh, rh * 0.5, a, true, it.b.own and K.fade(C.tint, 0.8) or nil);
                else
                    K.rect(dl, rx, y, rw, rh, K.fade(t.glass_strong or C.elevated, a * ((it.kind == 'system') and 0.8 or 1)), rh * 0.5);
                    if (kc) then K.rect(dl, rx + 3, y + 4, 2, rh - 8, K.fade(kc, 0.9 * a), 1); end
                end
                local tx = rx + 9;
                for _, sg in ipairs(segs) do K.text(dl, tx, y + 3, csz, K.fade(sg[2], a), sg[1], sg[3]); tx = tx + sg.w + 5; end
                cdrawn[#cdrawn + 1] = { kind = it.kind, rect = rect, b = it.b, g = it.g, s = it.s, size = csz, stack = 'chat' };
                hz = y;
                y = y - 3;
            end
            n = n + 1;
        end
    end
    -- the combat column: one compact row a line, the newest at the foot (never a finger)
    local kdrawn, kz = {}, cfoot;
    do
        local y = cfoot;
        local rh = csz + 7;
        local n = 0;
        for i = #s.citems, 1, -1 do
            if (n >= L.SIDE_N or y - rh < ctop) then break; end
            local it = s.citems[i];
            local a = alpha(it);
            y = y - rh;
            local pcs = L.pieces(it, who);
            local tw = L.fit_pieces(pcs, csz, g.cw - 14);
            local rw = math.min(g.cw, tw + 14);
            local rx = left and g.cx or (g.cx + g.cw - rw);
            K.rect(dl, rx, y, rw, rh, K.fade(t.glass_strong or C.elevated, a * ((it.kind == 'system') and 0.8 or 1)), rh * 0.5);
            L.draw_pieces(dl, pcs, rx + 7, y, rh, csz, a);
            if (it.kind == 'chat') then it.b.rect = { rx, y, rw, rh }; end
            kdrawn[#kdrawn + 1] = { kind = it.kind, rect = { rx, y, rw, rh }, b = it.b, g = it.g, s = it.s, size = csz, stack = 'combat' };
            kz = y;
            y = y - 3;
            n = n + 1;
        end
    end
    for _, d in ipairs(cdrawn) do L.drawn[#L.drawn + 1] = d; end
    for _, d in ipairs(kdrawn) do L.drawn[#L.drawn + 1] = d; end
    L.dbg = { top = htop, sfoot = sfoot, cfoot = cfoot, ctop = ctop, nc = #s.citems, n = #s.items };
    rects.chat, rects.combat_stack, L.stack_rect, L.combat_rect = nil, nil, nil, nil;
    if (#cdrawn > 0) then
        local x0, x1 = math.huge, -math.huge;
        for _, d in ipairs(cdrawn) do x0 = math.min(x0, d.rect[1]); x1 = math.max(x1, d.rect[1] + d.rect[3]); end
        L.stack_rect = { x0, hz, x1 - x0, sfoot - hz };
        rects.chat = L.stack_rect;
    end
    if (#kdrawn > 0) then
        L.combat_rect = { g.cx, kz, g.cw, cfoot - kz };
        rects.combat_stack = L.combat_rect;
    end
    -- the touches: as the stacked arrangement's (L.touch_chat): only the chat rows, only when cfg.chat_tap lets them
    L.touch_chat(F, env, cdrawn, hz, sfoot, left, now);
end

-------------------------------------------------------------------------------- the columns

local function col_rows(F, kind, party, w)
    local C = K.C;
    local rows = {};
    local size = K.compact and 11 or 12;
    if (kind == 'comm') then
        for _, c in ipairs(require('xi_ui_demo').rows(L.comm)) do   -- (fullui-video) /fullui demo hides chat
            local e = c.e;
            local who = c.own and ((e.ch == 'tell' and e.peer) and ('To ' .. e.peer) or 'You') or (e.who or '');
            local body = e.text;
            if (c.npc) then   -- (hot-chat e) an NPC's line: its speaker ("Nomad Moogle : ..."), else "NPC"
                local sp, rest = tostring(e.text or ''):match('^(.-) : (.*)$');
                if (sp and #sp <= 32) then who, body = sp, rest; else who = 'NPC'; end
            end
            local head = (who ~= '') and (who .. ':') or '';
            -- (hot-chat a) the drawer shows every line whole: wrapped in full, never an ellipsis
            local lines = K.wrap_n(head .. ' ' .. L.rep_text(body, c.rep), size, w - 12, nil);
            rows[#rows + 1] = { kind = 'chat', e = e, c = c, own = c.own, t = c.t, lines = lines, head = head, h = #lines * (size + 3) + 6, size = size };
        end
        return rows;
    end
    if (kind == 'combat' or kind == 'both') then
        for _, g in ipairs(L.groups(F, party, { hide_others = F.cfg.log_hide_others == true, hide_miss = F.cfg.log_hide_miss == true })) do
            -- (hot-chat a) a row wider than the column wraps in full (its words plain, its kind's bar kept)
            local segs = segs_of(g);
            local parts, tw = {}, 0;
            for k, sg in ipairs(segs) do parts[k] = sg[1]; tw = tw + K.tw(sg[1], size, sg[3]) + 5; end
            local lines = (tw - 5 > w - 12) and K.wrap_n(table.concat(parts, ' '), size, w - 12, nil) or nil;
            rows[#rows + 1] = { kind = 'combat', g = g, t = g.t, lines = lines, h = lines and (#lines * (size + 3) + 6) or (size + 7), size = size };
        end
    end
    if (kind == 'system' or kind == 'both') then
        for _, s in ipairs(L.sys) do
            if (s.npc) then goto nextsys; end   -- (hot-chat e) an NPC's words are Communication's
            local lines = K.wrap_n(L.rep_text(s.e.text, s.rep), size, w - 12, nil);   -- (hot-chat a) whole, never an ellipsis
            rows[#rows + 1] = { kind = 'system', s = s, t = s.t, lines = lines, h = #lines * (size + 3) + 6, size = size };
            ::nextsys::
        end
    end
    if (kind == 'both') then
        for i, rw in ipairs(rows) do rw.i = i; end
        table.sort(rows, function (a, b) if (a.t ~= b.t) then return a.t < b.t; end return a.i < b.i; end);
    end
    return rows;
end

L.TOOL_H, L.HEAD_H = 36, 58;   -- (hot-chat c) the drawer's toolbar row, and it with the column headers' row under it
function L.draw_split(F, env, foot, floor_top)
    local C = K.C;
    local dl, ctx, W, H, M, rects = env.dl, env.ctx, env.W, env.H, env.M, env.rects;
    local now = G.now();
    local left = not (F.cfg.left == true);
    local pinned = F.cfg.combat_pin == true;
    local two = (W < 520 or H < 520);   -- the cover screen: Communication | Combat (System folded in)
    if (F.land and F.inset) then M = math.max(M, F.EDGE or 12, F.inset(foot - math.floor(H * 0.55), math.floor(H * 0.55))); end   -- (r17j) never past the screen's edge
    local w = F.land and math.min(W - 2 * M, math.floor(W * 0.66)) or (W - 2 * M);
    local x0 = left and M or (W - M - w);
    -- (hot-chat d, Onzozo's screenshot: the drawer over the action tray, its top row hidden, "Retrace" peeking out) the
    -- drawer never overlaps the tray: it stops above it (the tray stays usable and in sight; hiding it would take the
    -- player's actions away while reading). The tray, the pet bar's capsule: across the drawer's width, its foot above
    L.tray_cut = nil;
    for _, tr in ipairs({ rects.job or false, (F.PetBar and F.PetBar.rect) or false }) do
        local ax0, ax1 = left and 0 or x0, left and (x0 + w) or W;
        if (tr and tr[3] and tr[1] < ax1 and tr[1] + tr[3] > ax0 and tr[2] < foot and tr[2] + tr[4] > foot - H * 0.6) then
            foot = math.min(foot, tr[2] - 8); L.tray_cut = tr;
        end
    end
    -- its top: under the left's chips (vitals, buffs, the plate), at most about half the height
    local top = math.max((env.TOP or 54) + 4, foot - math.floor(H * 0.55));
    for _, id in ipairs({ 'vitals', 'buffs', 'cast' }) do
        local r = rects[id];
        if (r and r[1] < x0 + w and r[1] + r[3] > x0 and r[2] < foot) then top = math.max(top, r[2] + r[4] + 8); end
    end
    if (foot - top < 150) then top = foot - 150; end
    -- the columns' rows first: the panel hugs the longest (up to its room), its foot on the stack's
    local cols = two and { { 'comm', 'Communication', 'chat' }, { 'both', 'Combat', 'swords' } }
        or { { 'comm', 'Communication', 'chat' }, { 'combat', 'Combat', 'swords' }, { 'system', 'System', 'info' } };
    local n = #cols;
    local gap = 6;
    local cw = math.floor((w - 16 - gap * (n - 1)) / n);
    local party = party_set(ctx);
    local colrows, most = {}, 0;
    for i, cd in ipairs(cols) do
        local rows = col_rows(F, cd[1], party, cw);
        local total = 0;
        for _, rw in ipairs(rows) do total = total + rw.h + 3; end
        colrows[i] = { rows = rows, total = total };
        most = math.max(most, total);
    end
    top = math.max(top, foot - math.max((L.find and L.find.where == 'split') and 230 or 150, L.HEAD_H + most + 10));
    if (foot - top < 150) then top = foot - 150; end
    local h = foot - top;
    -- (r17f2, Onzozo: "the pop out for the chat ... should be all the way on the left wall") the panel docks on the
    -- screen's wall (the right wall with Controls on the left): its glass runs from the edge, its corners there off
    -- the screen; the columns stay inside the safe area (x0 .. x0 + w)
    local px0 = left and 0 or x0;
    local pw = left and (x0 + w) or (W - x0);
    L.split_rect = { px0, top, pw, h };
    rects.logsplit = { px0, top, pw, h };
    env.hit(px0, top, pw, h);
    local was = K.layer;
    K.layer = 'logsplit';
    -- near opaque: what is under it (the chips, the capsule) never shows through the words
    local gx0 = left and (px0 - 20) or px0;
    K.rect(dl, gx0, top, pw + 20, h, K.fade(C.surface or C.elevated, 0.94), 18);
    glass(F, dl, gx0, top, pw + 20, h, 18, 1, true, tok(F).glass_strong);   -- (no sheen band across a tall panel)
    -- the head: the magnifier and the chevron that puts it away (44 pt targets). (r17f2) no pin glyph in a header:
    -- pinning is in the hold menus and Layout only
    local px, cxb = x0 + w - 80, x0 + w - 40;
    -- (r17f logchat, search) the magnifier: a search over every stored line (all three columns)
    local mx = px;
    local finding = L.find ~= nil and L.find.where == 'split';
    -- (searching: the head only the pin and the chevron, the field and its Cancel left of them are the search's)
    local hz = finding and K.zone('##fu_log_head', px, top, 80, 36) or K.zone('##fu_log_head', x0, top, w, 36);
    if (not finding) then
        K.glyph(dl, 'search', mx + 20, top + 18, 13, C.label2, 1.6);
        L.find_btn = { mx, top, 40, 36 };
        if (K.hit(hz, 'tap', mx, top, 40, 36)) then L.find_open('split', ctx); finding = true; L.flow_open = nil; end
        -- (fixes 12-11, Onzozo: "I thought I could choose what shows up in the flow through the chat drawer menu") the
        -- sliders: what floats over the picture, kind by kind (xi_ui_flow), in place of the columns until tapped again
        local fx = mx - 40;
        L.flow_btn = { fx, top, 40, 36 };
        if (L.flow_open) then K.rect(dl, fx + 4, top + 4, 32, 28, K.fade(C.tint, 0.25), 8); end
        K.glyph(dl, 'sliders', fx + 20, top + 18, 14, L.flow_open and C.tint or C.label2, 1.6);
        if (K.hit(hz, 'tap', fx, top, 40, 36)) then L.flow_open = not L.flow_open or nil; K.haptic('light'); env.flog('log: the flow menu ' .. (L.flow_open and 'open' or 'shut')); end
    end
    K.glyph(dl, left and 'chevron_l' or 'chevron_r', cxb + 20, top + 18, 13, C.label2, 1.8);
    local close = false;
    if (K.hit(hz, 'tap', cxb, top, 40, 36) or hz.swipe == (left and 'left' or 'right')) then close = true; end
    L.split_cols = {};
    L.split_cols_head = {};
    -- (hot-chat icons) the members' emblems, this frame
    local IM = L.icons_on(F) and L.icon_map(F, ctx and ctx.party or {}) or nil;
    local me_name = ctx and ctx.party and ctx.party[1] and ctx.party[1].name or nil;
    local function icon_of(e, own) if (not IM or not e) then return nil; end return IM[own and (me_name or '') or (e.who or '')]; end
    L.icons_drawn = {};
    L.toolbar = finding and { px, top, 80, L.TOOL_H } or { mx - 40, top, 120, L.TOOL_H };
    if (L.flow_open and not finding) then
        L.draw_flow(F, env, x0 + 8, top + 36, w - 16, h - 36 - 8);
        K.layer = was;
        if (close) then F.combat_out = false; F.cfg.combat_pin = false; L.flow_open = nil; env.flog('log: put away'); end
        return;
    end
    if (finding) then
        L.draw_find(F, dl, ctx, x0 + 8, top + 2, w - 16 - 80, h - 10, 'split', n);
        K.layer = was;
        if (close) then F.combat_out = false; F.cfg.combat_pin = false; L.find_close(ctx); env.flog('log: put away'); end
        return;
    end
    for i, cd in ipairs(cols) do
        local cx = x0 + 8 + (i - 1) * (cw + gap);
        local rows = colrows[i].rows;
        -- the column's header: its glyph, title and count
        -- (hot-chat c, Onzozo: "System" under the filter / search / back icons) the headers on their own row under the
        -- toolbar's: never the same space as its icons
        local hy = top + L.TOOL_H;
        K.glyph(dl, cd[3], cx + 7, hy + 9, 12, C.label2, 1.4);
        local title = cd[2] .. '  ' .. #rows;
        K.text(dl, cx + 17, hy + 2, 11, C.label2, K.fit(title, 11, cw - 18, 'semibold'), 'semibold');
        L.split_cols_head = L.split_cols_head or {};
        L.split_cols_head[i] = { cx, hy, cw, L.HEAD_H - L.TOOL_H };
        local by, bh = top + L.HEAD_H, h - L.HEAD_H - 8;
        if (i > 1) then K.rect(dl, cx - gap * 0.5 - 0.5, by, 1, bh, tok(F).sep or C.sep, 0); end
        L.split_cols[#L.split_cols + 1] = { title = cd[2], rect = { cx, by, cw, bh }, rows = #rows };
        local z = K.zone('##fu_log_col' .. i, cx, by, cw, bh);
        local s = K.scroll('fu_log_col' .. i);
        local total = colrows[i].total;
        local max = math.max(0, total - bh);
        if (s.stick == nil) then s.stick = true; end
        if (s.stick) then s.y = max; end
        local J = L.jump;
        local function is_target(rw)
            if (J == nil or J.col ~= i) then return false; end
            if (rw.c and rw.c == J.item) or (rw.s and rw.s == J.item) then return true; end
            if (rw.g and rw.g.lines) then for _, c in ipairs(rw.g.lines) do if (c == J.item) then return true; end end end
            return false;
        end
        if (J and J.col == i and not J.done) then   -- scrolled so the line is in the middle of the view
            local yy = 0;
            for _, rw in ipairs(rows) do
                if (is_target(rw)) then s.y = math.max(0, math.min(max, yy - (bh - rw.h) * 0.5)); s.stick = false; s.v = 0; J.done = true; break; end
                yy = yy + rw.h + 3;
            end
        end
        local off = K.scroll_apply(s, z, 'y', max);
        s.stick = off >= max - 2;
        K.clip(dl, cx, by, cw, bh);
        local y = by - off;
        for _, rw in ipairs(rows) do
            if (y + rw.h > by and y < by + bh) then
                if (J and is_target(rw) and now - J.t < 1.6) then   -- the jumped-to line, lit for a moment
                    K.rect(dl, cx, y, cw, rw.h, K.fade(C.tint, 0.32 * (1 - (now - J.t) / 1.6) + 0.1), 6);
                    L.flash_rect = { cx, math.max(by, y), cw, math.min(by + bh, y + rw.h) - math.max(by, y) };
                end
                if (rw.kind == 'chat') then
                    local e = rw.e;
                    for li, l in ipairs(rw.lines) do
                        local ly = y + 3 + (li - 1) * (rw.size + 3);
                        local ic = (li == 1 and rw.head ~= '' and not rw.c.npc) and icon_of(e, rw.own and e.ch ~= 'tell') or nil;
                        if (ic) then   -- (hot-chat icons) the speaker's emblem in place of the name
                            local hw = K.tw(rw.head, rw.size, 'semibold');
                            local iw = L.draw_icon(dl, ic, cx + 4, ly, rw.size + 2);
                            L.icons_drawn[#L.icons_drawn + 1] = { info = ic, x = cx + 4, y = ly };
                            K.text(dl, cx + 4 + math.max(iw, 0) + 5, ly, rw.size, C.label, (l:sub(#rw.head + 1):gsub('^%s+', '')));
                            local _ = hw;
                        elseif (li == 1 and rw.head ~= '') then
                            local hw = K.tw(rw.head, rw.size, 'semibold');
                            K.text(dl, cx + 4, ly, rw.size, ch_col(e.ch), rw.head, 'semibold');
                            K.text(dl, cx + 4 + hw + 4, ly, rw.size, C.label, (l:sub(#rw.head + 1):gsub('^%s+', '')));
                        else
                            K.text(dl, cx + 4, ly, rw.size, C.label, l);
                        end
                    end
                    if (ctx and ctx.compose and L.find == nil and require('xi_ui_flow').taps(F.cfg, true) and K.hit(z, 'tap', cx, math.max(by, y), cw, rw.h) and K.inside(z.tap, cx, by, cw, bh)) then
                        local pre = L.reply_prefix(e);
                        env.flog('log: reply ' .. pre .. ' (columns)');
                        ctx.compose(pre);
                        if (not pinned) then close = true; end
                    end
                elseif (rw.kind == 'combat' and rw.lines) then
                    local _, kc = segs_of(rw.g);
                    K.rect(dl, cx + 1, y + 4, 2, rw.h - 8, kc, 1);
                    for li, l in ipairs(rw.lines) do K.text(dl, cx + 7, y + 3 + (li - 1) * (rw.size + 3), rw.size, C.label, l); end
                elseif (rw.kind == 'combat') then
                    local segs, kc = segs_of(rw.g);
                    local ic = IM and rw.g.p and rw.g.p.who and IM[rw.g.p.who] or nil;
                    if (ic and segs[1] and segs[1][1] == rw.g.p.who) then segs[1] = { '', C.label, nil, icon = ic }; end
                    fit_segs(segs, rw.size, cw - 12);
                    K.rect(dl, cx + 1, y + 4, 2, rw.h - 8, kc, 1);
                    local sx = cx + 7;
                    for _, sg in ipairs(segs) do
                        if (sg.icon) then
                            sg.w = L.draw_icon(dl, sg.icon, sx, y + 2, rw.size + 2);
                            L.icons_drawn[#L.icons_drawn + 1] = { info = sg.icon, x = sx, y = y + 2 };
                        else K.text(dl, sx, y + 3, rw.size, sg[2], sg[1], sg[3]); end
                        sx = sx + sg.w + 5;
                    end
                else
                    for li, l in ipairs(rw.lines) do K.text(dl, cx + 4, y + 3 + (li - 1) * (rw.size + 3), rw.size, C.label2, l); end
                end
            end
            y = y + rw.h + 3;
        end
        K.unclip(dl);
        if (#rows == 0) then K.text_c(dl, cx, by + 8, cw, 11, C.label3, K.fit((cd[1] == 'comm') and 'No chat yet: say, party, linkshell, tells' or 'Nothing yet', 11, cw - 8)); end
        if (total > bh) then K.scrollbar(dl, cx + cw - 2, by, bh, off, total); end
        if (z.swipe == (left and 'left' or 'right')) then close = true; end
    end
    K.layer = was;
    if (close) then
        F.combat_out = false; F.cfg.combat_pin = false; K.haptic('light'); env.flog('log: put away');
        if (F.save_ctx) then F.save(F.save_ctx); end
    end
end

-- the chat drawer's flow menu: a row per kind of line, its stack on the right (Chat / Combat / Hidden), a tap moves it
-- on; then when the floating chat takes a finger. Saved at once (cfg.flow, cfg.chat_tap: the Customize rows' own)
function L.draw_flow(F, env, x, y, w, h)
    local C = K.C;
    local dl = env.dl;
    local Flow = require('xi_ui_flow');
    local rows = {};
    for _, r in ipairs(Flow.ROWS) do rows[#rows + 1] = { key = r[1], label = r[2], kind = 'flow' }; end
    rows[#rows + 1] = { key = 'tap', label = 'Tap floating chat', kind = 'tap' };
    rows[#rows + 1] = { key = 'merge', label = 'Stacks', kind = 'merge' };
    rows[#rows + 1] = { key = 'combine', label = 'Combine repeated hits', kind = 'combine' };   -- (12-11e)
    rows[#rows + 1] = { key = 'names', label = 'Combat names', kind = 'names' };
    rows[#rows + 1] = { key = 'lines', label = 'Floating lines', kind = 'lines' };   -- (hot-chat) 2 / 3 / Full
    local rh = 34;
    local total = #rows * rh;
    local z = K.zone('##fu_log_flow', x, y, w, h);
    local s = K.scroll('fu_log_flow');
    local max = math.max(0, total - h);
    local off = K.scroll_apply(s, z, 'y', max);
    K.clip(dl, x, y, w, h);
    L.flow_rows = {};
    local ry = y - off;
    for i, r in ipairs(rows) do
        if (ry + rh > y and ry < y + h) then
            local val, col;
            if (r.kind == 'flow') then
                local wv = Flow.where(F.cfg, r.key);
                val, col = Flow.WHERE_LABEL[wv], (wv == 'off') and C.label3 or (wv == 'combat') and C.orange or C.tint;
            elseif (r.kind == 'tap') then val, col = Flow.TAP_LABEL[Flow.tap_mode(F.cfg)], C.tint;
            elseif (r.kind == 'combine') then val, col = (F.cfg.log_combine_hits == true) and 'On' or 'Off', (F.cfg.log_combine_hits == true) and C.tint or C.label3;
            elseif (r.kind == 'names') then val, col = Flow.NAMES_LABEL[Flow.names(F.cfg)], C.tint;
            elseif (r.kind == 'lines') then val, col = (L.float_n(F) == nil) and 'Full' or tostring(L.float_n(F)), C.tint;
            else val, col = Flow.STACKS_LABEL[Flow.stacks(F.cfg)], C.tint; end
            if (i > 1) then K.rect(dl, x, ry, w, 1, tok(F).sep or C.sep, 0); end
            local vw = math.min(w * 0.55, K.tw(val, 12, 'semibold') + 20);
            K.text(dl, x + 4, K.vc(ry, rh, 13), 13, C.label, K.fit(r.label, 13, w - vw - 16));
            K.rect(dl, x + w - vw, ry + 6, vw, rh - 12, K.fade(col, 0.18), (rh - 12) * 0.5);
            K.text_c(dl, x + w - vw, K.vc(ry, rh, 12), vw, 12, col, K.fit(val, 12, vw - 10, 'semibold'), 'semibold');
            L.flow_rows[#L.flow_rows + 1] = { key = r.key, rect = { x, math.max(y, ry), w, rh } };
            if (K.hit(z, 'tap', x, math.max(y, ry), w, math.min(ry + rh, y + h) - math.max(y, ry)) and K.inside(z.tap, x, y, w, h)) then
                K.haptic('light');
                if (r.kind == 'flow') then env.flog('flow: ' .. r.key .. ' -> ' .. Flow.cycle(F.cfg, r.key));
                elseif (r.kind == 'tap') then
                    local m = Flow.tap_mode(F.cfg);
                    local nx = ({ drawer = 'any', any = 'always', always = 'never', never = 'drawer' })[m];
                    F.cfg.chat_tap = (nx ~= 'drawer') and nx or nil;
                    env.flog('flow: chat taps ' .. nx);
                elseif (r.kind == 'combine') then F.cfg.log_combine_hits = F.cfg.log_combine_hits ~= true; env.flog('flow: combine hits ' .. tostring(F.cfg.log_combine_hits));
                elseif (r.kind == 'names') then env.flog('flow: combat names ' .. Flow.cycle_names(F.cfg));
                elseif (r.kind == 'lines') then
                    local n = L.float_n(F);
                    F.cfg.float_lines = (n == nil) and 2 or (n == 2) and 3 or nil;   -- Full (the default: nil) -> 2 -> 3 -> Full
                    env.flog('flow: floating lines ' .. tostring(F.cfg.float_lines or 'full'));
                else env.flog('flow: stacks ' .. Flow.cycle_stacks(F.cfg)); end
                if (F.save_ctx and F.save) then F.save(F.save_ctx); end
            end
        end
        ry = ry + rh;
    end
    K.unclip(dl);
    if (total > h) then K.scrollbar(dl, x + w - 2, y, h, off, total); end
end

-- (F.claim_sync, before anything is drawn) the open columns: a layer, so what is under them takes no finger
function L.pre(F)
    local r = L.split_rect;
    if (r and (F.combat_out or F.cfg.combat_pin)) then K.block('logsplit', r[1], r[2], r[3], r[4]); end
end

-- (F.fan_catcher, after every element) a tap outside the open columns puts them away (not when pinned)
function L.catch(F, W, H, hit_screen)
    local r = L.split_rect;
    if (r == nil or not F.combat_out or F.cfg.combat_pin or L.find ~= nil) then return; end
    local zo = K.zone('##fu_log_outside', 0, 0, W, H);
    if (hit_screen) then hit_screen(); end
    if (K.hit(zo, 'tap', 0, 0, W, H) and not K.inside(zo.tap, r[1], r[2], r[3], r[4])) then
        F.combat_out = false;
        if (F.flog) then F.flog('log: put away (a tap outside)'); end
    end
end

-------------------------------------------------------------------------------- search (r17f logchat, the follow-up)
-- The magnifier on the pulled-out columns and on the Chat page's header opens a search over every stored line, all
-- tabs at once (Communication, Combat, System; on the page every channel), case-insensitive, live as it is typed.
-- The field is iOS's own (Nat.search 'logfind') with the iOS controls on, else the drawn one: the game's chat line
-- holding '/fullui logfind <text>' (fullui.lua blocks it: never sent, as the Menu's /fullui find). A hit is a row with
-- its channel's colour, the sender and the time; a tap jumps to the line in its column / tab, scrolled into view and
-- lit for a moment. Cancel (or Escape on the chat line, or iOS's field's cancel) closes it. Nothing is typed into a
-- chat channel while it is open: the stack's, the button's and the rows' taps that type are off. (The approach of
-- xi_ui_world's Find tab on the worldwin branch: a lowered plain find over the stored list, iOS's field or ours.)
L.find = nil;          -- { q, where = 'split'|'page', via = 'nat'|'line', seen, t0 }
L.jump = nil;          -- the split's: { col, item, t, done }

function L.find_open(where, ctx)
    local F = package.loaded['xi_ui_float'];
    L.find = { q = '', where = where, t0 = G.now(), first = true };
    K.scroll_reset('fu_log_find');
    L.find_via(F, ctx);
end
-- iOS's field (the iOS controls on) or ours: the game's chat line opened on '/fullui logfind '
function L.find_via(F, ctx)
    local f = L.find;
    if (f == nil or f.via) then return; end
    if (F and F.nat and F.nat('search')) then f.via = 'nat';
    else
        f.via = 'line';
        if (ctx and ctx.compose) then ctx.compose('/fullui logfind '); end
    end
    if (F and F.flog) then F.flog('log: search open (' .. f.where .. ', ' .. f.via .. ')'); end
end

local function line_text()
    if (not (xi and xi.chat and xi.chat.input)) then return nil; end
    local ok, t = pcall(xi.chat.input);
    return ok and type(t) == 'string' and require('xi_text').game(t) or nil;   -- (r17m) UTF-8
end

function L.find_close(ctx)
    local f = L.find;
    L.find = nil;
    if (f and f.via == 'line') then
        local t = line_text();
        if (t and t:find('^/fullui logfind') and xi and xi.ui and xi.ui.press) then pcall(xi.ui.press, 'escape'); end
    end
    local F = package.loaded['xi_ui_float'];
    if (f and F and F.flog) then F.flog('log: search closed'); end
end

-- (fullui.lua's /fullui logfind <text>: Enter on the chat line) the query kept, the line closed on purpose
function L.find_command(rest)
    if (L.find) then L.find.q = rest or ''; L.find.seen = false; end
end

-- this frame's query: iOS's field's events, or the chat line; Escape (the line closed by itself) closes the search
function L.find_sync(F)
    local f = L.find;
    if (f == nil) then return; end
    if (f.via == 'nat') then
        local Nat = F and F.Nat;
        for _, ev in ipairs((Nat and Nat.take('logfind')) or {}) do
            if (ev.kind == 'text' or ev.kind == 'change') then f.q = ev[1] or '';
            elseif (ev.kind == 'cancel' or ev.kind == 'dismiss' or ev.kind == 'escape') then L.find_close(F and F.ctx); return; end
        end
    else
        local t = line_text();
        local q = t and t:match('^/fullui logfind%s?(.*)$');
        if (q ~= nil and F and F.sit == 'compose') then f.q, f.seen = q, true;
        elseif (f.seen and F and F.sit ~= 'compose') then L.find_close(F.ctx); end
    end
end

local function hhmm(t) local ok, v = pcall(os.date, '%H:%M', math.floor(tonumber(t) or os.time())); return ok and v or ''; end

-- the hits, newest first: { item, col / tab, ch, who, text, wall, kind }
function L.find_hits(F, where, q, ncols)
    local out = {};
    q = tostring(q or ''):lower();
    if (q == '') then return out; end
    local function match(who, text) return ((who or '') .. ' ' .. (text or '')):lower():find(q, 1, true) ~= nil; end
    if (where == 'page') then
        local Chat = package.loaded['xi_ui_chat'] or require('xi_ui_chat');
        for i = #Chat.lines, 1, -1 do
            local e = Chat.lines[i];
            if (match(e.who, e.text)) then out[#out + 1] = { item = e, tab = Chat.TAB_OF[e.ch] or 1, ch = e.ch, who = e.who, text = e.text, wall = e.t, kind = (e.ch == 'battle') and 'combat' or (e.ch == 'system' and 'system' or 'chat') }; end
            if (#out >= 80) then break; end
        end
        return out;
    end
    local all = {};
    for _, c in ipairs(L.comm) do if (match(c.e.who, c.e.text)) then all[#all + 1] = { item = c, col = 1, ch = c.e.ch, who = c.e.who, text = c.e.text, wall = c.wall, t = c.t, kind = 'chat' }; end end
    for _, c in ipairs(F.combat or {}) do if (match(nil, c.e.text)) then all[#all + 1] = { item = c, col = 2, ch = 'battle', text = c.e.text, wall = c.e.t, t = c.t, kind = 'combat' }; end end
    for _, sy in ipairs(L.sys) do if (match(nil, sy.e.text)) then all[#all + 1] = { item = sy, col = (ncols == 2) and 2 or 3, ch = 'system', text = sy.e.text, wall = sy.wall, t = sy.t, kind = 'system' }; end end
    for i, h in ipairs(all) do h.i = i; end
    table.sort(all, function (a, b) if ((a.t or 0) ~= (b.t or 0)) then return (a.t or 0) > (b.t or 0); end return a.i > b.i; end);
    for i = 1, math.min(80, #all) do out[i] = all[i]; end
    return out;
end

local TAG = { party = 'Party', ls1 = 'LS1', ls2 = 'LS2', tell = 'Tell', say = 'Say', shout = 'Shout', yell = 'Yell', unity = 'Unity', emote = 'Emote', battle = 'Combat', system = 'System' };

-- the search: its field and Cancel on top, the hits under it (x, y, w, h: its room); where 'split' | 'page'
function L.draw_find(F, dl, ctx, x, y, w, h, where, ncols)
    local C = K.C;
    if (L.find and L.find.via == nil) then L.find_via(F, ctx); end
    L.find_sync(F);
    local f = L.find;
    if (f == nil) then return; end
    local now = G.now();
    L.find_rect = { x, y, w, h };
    -- Cancel
    local cw = K.tw('Cancel', 14, 'semibold') + 16;
    local cxx = x + w - cw;
    K.text(dl, cxx + 8, K.vc(y + 2, 36, 14), 14, C.tint, 'Cancel', 'semibold');
    L.find_x = { cxx, y, cw, 40 };
    -- (tight: typing on the turned cover leaves the panel one row; the query shows in the compose bar, so no field,
    -- Cancel beside the list)
    local tight = f.via ~= 'nat' and F ~= nil and F.sit == 'compose' and h < 46 + 42;
    local z = tight and K.zone('##fu_log_find_' .. where, cxx, y, cw, 40) or K.zone('##fu_log_find_' .. where, x, y, w, 40);
    -- the field
    local fx, fw = x, w - cw - 6;
    local nat = f.via == 'nat' and F and F.Nat;
    if (tight) then L.find_field = nil;
    elseif (nat) then
        nat.search('logfind', fx, y + 2, fw, 36, 'Search the log', f.q or '', f.first == true);
        f.first = false;
    else
        K.rect(dl, fx, y + 4, fw, 32, C.fill, 16);
        K.glyph(dl, 'search', fx + 16, y + 20, 13, C.label2, 1.6);
        local shown = (f.q ~= '') and f.q or 'Search the log';
        K.text(dl, fx + 30, K.vc(y + 4, 32, 14), 14, (f.q ~= '') and C.label or C.label3, K.fit(shown, 14, fw - 40));
        if (K.hit(z, 'tap', fx, y, fw, 40) and ctx and ctx.compose and F and F.sit ~= 'compose') then ctx.compose('/fullui logfind ' .. (f.q or '')); end
    end
    if (not tight) then L.find_field = { fx, y, fw, 40 }; end
    if (K.hit(z, 'tap', cxx, y, cw, 40)) then L.find_close(ctx); return; end
    -- the hits
    local hits = L.find_hits(F, where, f.q, ncols);
    L.find_hits_n = #hits;
    L.find_drawn = {};
    local ly, lh = y + 46, h - 46;
    if (tight) then ly, lh, w = y, h, w - cw - 6; end
    local rh = 42;
    local zl = K.zone('##fu_log_find_list_' .. where, x, ly, w, lh);
    local sc = K.scroll('fu_log_find');
    local max = math.max(0, #hits * rh - lh);
    local off = K.scroll_apply(sc, zl, 'y', max);
    K.clip(dl, x, ly, w, lh);
    local picked;
    for i, hh in ipairs(hits) do
        local ry = ly + (i - 1) * rh - off;
        if (ry + rh > ly and ry < ly + lh) then
            local col = (hh.kind == 'combat') and C.orange or ((hh.kind == 'system') and C.label2 or ch_col(hh.ch));
            if (i > 1) then K.rect(dl, x + 4, ry, w - 8, 1, (tok(F).sep or C.sep), 0); end
            local tag = TAG[hh.ch] or '';
            local tx = x + 6;
            K.rect(dl, tx, ry + 6, 3, rh - 12, col, 1.5);
            tx = tx + 10;
            K.text(dl, tx, ry + 5, 11, col, tag, 'semibold');
            tx = tx + K.tw(tag, 11, 'semibold') + 6;
            if (hh.who and hh.who ~= '') then K.text(dl, tx, ry + 5, 11, col, K.fit(hh.who, 11, math.max(30, w * 0.4), 'semibold'), 'semibold'); end
            K.text_r(dl, x + w - 6, ry + 5, 11, C.label3, hhmm(hh.wall));
            K.text(dl, x + 16, ry + 21, 13, C.label, K.fit(hh.text or '', 13, w - 24));
            if (ry >= ly and ry + rh <= ly + lh) then L.find_drawn[#L.find_drawn + 1] = { rect = { x, ry, w, rh }, hit = hh }; end
            local ty0, ty1 = math.max(ly, ry), math.min(ly + lh, ry + rh);   -- (its finger area: the part in view)
            if (ty1 - ty0 >= 8 and K.hit(zl, 'tap', x, ty0, w, ty1 - ty0)) then picked = hh; end
        end
    end
    K.unclip(dl);
    if (#hits == 0) then
        K.text_c(dl, x, ly + 14, w, 13, C.label2, (f.q == '') and 'Type to search every tab' or 'No lines match');
    end
    if (picked) then
        if (where == 'page') then
            local Page = package.loaded['xi_ui_chatpage'];
            if (Page) then Page.tab = picked.tab; Page.jump = { e = picked.item, t = now }; end
        else
            L.jump = { col = picked.col, item = picked.item, t = now };
        end
        if (F and F.flog) then F.flog('log: search jump (' .. where .. ')'); end
        L.find_close(ctx);
    end
end

return L;
