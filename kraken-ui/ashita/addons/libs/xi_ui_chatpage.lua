--[[
  xi_ui_chatpage -- Full UI's Chat page (addons/libs/xi_ui_chatpage.lua), like Messages: a segmented
  control of channels (All / Party / LS1 / LS2 / Tell / Say / Battle) with unread badges, bubbles at
  most 75% of the width (own tinted on the right, others gray on the left), a caption above a run of
  bubbles - the sender (semibold, in the channel's colour) and, in All, the channel as plain secondary
  text after it; over own bubbles in All only the channel, right-aligned - system and battle lines as
  centred footnotes, a scrollback dragged with the finger, a "new lines" pill when scrolled up, a tap
  on a sender's name to start a /tell reply, and a compose button that opens the keyboard with the
  channel's prefix (in All and Battle: a sheet of channel chips first, the band pulled up for it).
  The peek (ctx.peek: the band at its own height): the newest lines of the chosen channel and the
  compose button, no channel control (pull the band up for it).

    local Page = require('xi_ui_chatpage')
    Page.draw(ctx, w, h)      ctx.compose(prefix) opens the keyboard prefilled
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local Chat = require('xi_ui_chat');

local Page = {};
Page.tab = 1;
Page.sheet = false;     -- the channel chips sheet (compose in All / Battle)

local TAB_PREFIX = { nil, '/p ', '/l ', '/l2 ', nil, '/s ', nil };

local function tag_col(ch)
    local C = K.C;
    if (ch == 'party') then return C.teal; end
    if (ch == 'ls1') then return C.green; end
    if (ch == 'ls2') then return C.yellow; end
    if (ch == 'tell') then return C.purple; end
    if (ch == 'shout' or ch == 'yell') then return C.orange; end
    return C.label2;
end
Page.tag_col = tag_col;

-- the prefix the compose button types in a tab
local function tell_prefix()
    if (Chat.last_tell) then return '/t ' .. Chat.last_tell .. ' '; end
    return '/t ';
end

-- an entry's laid-out size for width w (cached on the entry)
local function layout(e, w, show_head)
    local T = K.T;
    local key = w .. ':' .. T.sub .. ':' .. (show_head and 1 or 0);
    if (e._key == key) then return e._lay; end
    local lay = {};
    if (e.who == nil) then
        -- a system / battle / emote line: centred footnote
        lay.lines = K.wrap(e.text, T.footnote, w - 40);
        lay.h = #lay.lines * (T.footnote + 3) + 8;
        lay.kind = 'note';
    else
        local maxw = math.floor(w * 0.75);
        lay.lines = K.wrap(e.text, T.sub, maxw - 24);
        local bw = 0;
        for _, l in ipairs(lay.lines) do bw = math.max(bw, K.tw(l, T.sub)); end
        lay.bw = math.max(bw + 24, 36);
        lay.bh = #lay.lines * (T.sub + 4) + 14;
        lay.head = show_head and (T.caption + 5) or 0;
        lay.h = lay.head + lay.bh + 4;
        lay.kind = 'bubble';
    end
    e._key, e._lay = key, lay;
    return lay;
end

local function draw_list(ctx, dl, z, x, y, w, h)
    local C, T = K.C, K.T;
    local s = K.scroll('chat' .. Page.tab);
    local tab = Page.tab;
    -- the lines in this tab, and their heights
    local shown = {};
    local total = 8;
    local prev;
    for _, e in ipairs(Chat.lines) do
        if (Chat.in_tab(e, tab)) then
            local head = e.who ~= nil and not e.own and (prev == nil or prev.who ~= e.who or prev.ch ~= e.ch or prev.own);
            if (e.who ~= nil and e.own and tab == 1 and (prev == nil or prev.ch ~= e.ch or not prev.own)) then head = true; end
            local lay = layout(e, w, head);
            shown[#shown + 1] = { e = e, lay = lay, head = head };
            total = total + lay.h;
            prev = e;
        end
    end
    local max = math.max(0, total - h);
    if (s.stick == nil) then s.stick = true; end
    local newest = shown[#shown] and shown[#shown].e.seq or 0;
    if (s.stick) then s.y = max; s.seen = newest; end
    -- (r17f logchat) a search hit's line: scrolled into the middle of the view, lit for a moment
    local J = Page.jump;
    if (J and not J.done) then
        local yy = 8;
        for _, it in ipairs(shown) do
            if (it.e == J.e) then s.y = math.max(0, math.min(max, yy - (h - it.lay.h) * 0.5)); s.stick = false; s.v = 0; J.done = true; break; end
            yy = yy + it.lay.h;
        end
        J.done = true;
    end
    local off = K.scroll_apply(s, z, 'y', max);
    s.stick = off >= max - 2;
    if (s.stick) then s.seen = newest; end
    K.clip(dl, x, y, w, h);
    local cy = y - off + 4;
    local reply;
    Page.name_rects = {};   -- (r17f logchat) the senders' names drawn this frame: { who, x, y, w, h } (the previews' tell test)
    for _, it in ipairs(shown) do
        local e, lay = it.e, it.lay;
        if (cy + lay.h > y and cy < y + h) then
            local now_ = (xi and xi.clock) and xi.clock() or os.clock();
            if (J and it.e == J.e and now_ - (J.t or 0) < 1.6) then
                K.rect(dl, x + 2, cy, w - 4, lay.h, K.fade(C.tint, 0.32 * (1 - (now_ - J.t) / 1.6) + 0.1), 10);
                Page.flash_rect = { x + 2, math.max(y, cy), w - 4, math.min(y + h, cy + lay.h) - math.max(y, cy) };
            end
            if (lay.kind == 'note') then
                local col = (e.ch == 'battle') and C.label2 or C.label3;
                if (e.ch == 'emote') then col = C.label2; end
                for i, l in ipairs(lay.lines) do
                    K.text_c(dl, x, cy + 4 + (i - 1) * (T.footnote + 3), w, T.footnote, col, l);
                end
            else
                local bx = e.own and (x + w - lay.bw - 6) or (x + 6);
                local by = cy + lay.head;
                if (it.head) then
                    local tag = (tab == 1) and Chat.TAG[e.ch] or nil;
                    if (tag == '') then tag = nil; end
                    if (e.own) then
                        -- own: only the channel (in All), right-aligned, as a caption
                        if (tag) then K.text_r(dl, x + w - 12, cy + 1, T.caption, C.label3, tag); end
                    else
                        local nx = bx + 10;
                        local nw = K.tw(e.who, T.caption, 'semibold');
                        -- the name: a reply target at least 44 pt square
                        local px, pw = nx - 8, math.max(44, nw + 16);
                        local pressed = K.hit(z, 'press', px, cy - 12, pw, 44) and K.inside(z.press, x, y, w, h);
                        K.text(dl, nx, cy + 1, T.caption, pressed and C.label or tag_col(e.ch == 'say' and 'x' or e.ch), e.who, 'semibold');
                        if (tag) then K.text(dl, nx + nw + 4, cy + 1, T.caption, C.label3, '\194\183 ' .. tag); end
                        if (cy - 12 >= y and cy + 32 <= y + h) then Page.name_rects[#Page.name_rects + 1] = { e.who, px, cy - 12, pw, 44 }; end
                        if (K.hit(z, 'tap', px, cy - 12, pw, 44) and K.inside(z.tap, x, y, w, h)) then reply = e.who; end
                    end
                end
                local bg = e.own and C.tint or C.bubble;
                K.rect(dl, bx, by, lay.bw, lay.bh, bg, 17);
                for i, l in ipairs(lay.lines) do
                    K.text(dl, bx + 12, by + 7 + (i - 1) * (T.sub + 4), T.sub, C.label, l);
                end
            end
        end
        cy = cy + lay.h;
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 3, y, h, off, total);
    if (#shown == 0) then
        K.empty(dl, x, y, w, h, 'chat', 'No messages', (tab == 7) and 'Battle lines land here.' or 'New lines land here.');
    end
    -- unread below: a pill
    local below = 0;
    for i = #shown, 1, -1 do
        if (shown[i].e.seq > (s.seen or 0)) then below = below + 1; else break; end
    end
    return reply, below, s;
end

-- (round 5) the height its content needs at width w: the channels and the lines in this tab (the floating
-- popover fits to it; past its cap the list scrolls as before)
function Page.want_h(ctx, w)
    local total, prev, n = 8, nil, 0;
    for _, e in ipairs(Chat.lines) do
        if (Chat.in_tab(e, Page.tab)) then
            local head = e.who ~= nil and not e.own and (prev == nil or prev.who ~= e.who or prev.ch ~= e.ch or prev.own);
            if (e.who ~= nil and e.own and Page.tab == 1 and (prev == nil or prev.ch ~= e.ch or not prev.own)) then head = true; end
            total = total + layout(e, w, head).h;
            prev = e;
            n = n + 1;
        end
    end
    if (n == 0) then total = 150; end
    return 44 + total + 12;
end

function Page.draw(ctx, w, h)
    local C, T = K.C, K.T;
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local m = K.compact and 8 or 12;
    local segh = 32;
    local peek = ctx.peek;
    local top = peek and 0 or 44;     -- the segmented control's zone (a 44 pt target); none in the peek
    local listy, listh = y0 + top, h - top;
    -- compose: a round button at the right of the channels (44 pt); in the peek floating over the list's foot
    local cr = peek and 18 or 20;
    local cbx, cby = x0 + w - m - 44, y0;
    if (peek) then cby = y0 + h - 44; end
    if (Page.sheet and peek and ctx.expand) then ctx.expand(true, true); end
    local zs;
    local sheet_h = 104;
    if (Page.sheet) then zs = K.zone('##fu_chat_sheet', x0, y0 + h - sheet_h, w, sheet_h); end
    -- (r17f logchat) the search over every tab: the magnifier left of the pencil; open, it takes the page's place
    local Lg = package.loaded['xi_ui_log'];
    local Fl = package.loaded['xi_ui_float'];
    if (Lg and Lg.find and Lg.find.where == 'page') then
        Page.search_rect = nil;
        Lg.draw_find(Fl, dl, ctx, x0 + m, y0 + 2, w - 2 * m, h - 4, 'page');
        -- (its side margins the panel's, as the list's are: no tap through to what is under the sheet)
        K.zone('##fu_chat_find_ml', x0, y0, m, h); K.zone('##fu_chat_find_mr', x0 + w - m, y0, m, h);
        return;
    end
    local sbx = (not peek and Lg) and (cbx - 44) or nil;
    local zf = sbx and K.zone('##fu_chat_find', sbx, y0, 44, 44) or nil;
    local zc = K.zone('##fu_chat_compose', cbx, cby, 44 + m, 44);
    local zt = (not peek) and K.zone('##fu_chat_tabs', x0, y0, (sbx or cbx) - x0, top) or nil;
    -- (group pack) the Party tab: the quick phrases as a row of chips over the list (a tap says it in /p at once)
    local zp, phr = nil, nil;
    local okGp, Gp = pcall(require, 'xi_ui_group');
    if (Page.tab == 2 and not peek and okGp and type(Gp) == 'table') then
        local Fl = package.loaded['xi_ui_float'];
        phr = Gp.phrases(Fl and Fl.cfg or nil);
        zp = K.zone('##fu_chat_phrases', x0, listy, w, 44);
        listy, listh = listy + 44, listh - 44;
    end
    local zl = K.zone('##fu_chat_list', x0, listy, w, listh);
    -- the channels
    if (zt) then
        local badges = {};
        for i = 1, #Chat.TABS do badges[i] = (i ~= Page.tab) and Chat.unread[i] or 0; end
        local pick = K.segmented(dl, zt, x0 + m, y0 + (top - segh) * 0.5, (sbx or cbx) - x0 - m - 8, segh, Chat.TABS, Page.tab, badges);
        if (pick) then Page.tab = pick; Page.sheet = false; end
    end
    if (zf) then
        Page.search_rect = { sbx, y0, 44, 44 };
        K.glyph(dl, 'search', sbx + 22, y0 + 22, 16, K.C.label2, 1.7);
        if (K.hit(zf, 'tap', sbx, y0, 44, 44)) then Lg.find_open('page', ctx); end
    end
    if (zp and phr) then
        local items = {};
        for i, p in ipairs(phr) do items[i] = { label = p }; end
        local pick = K.chips(dl, zp, K.scroll('fu_chat_phrases'), x0 + m, listy - 44 + 6, w - 2 * m, 32, items, 0);
        if (pick and phr[pick]) then Gp.say(phr[pick]); K.haptic('medium'); end
    end
    Chat.seen(Page.tab);
    -- the list (in the peek: right of it the compose button's column is left free at the foot)
    local reply, below, s = draw_list(ctx, dl, zl, x0, listy, peek and (w - 52) or w, listh);
    if (reply and ctx.compose) then ctx.compose('/t ' .. reply .. ' '); end
    if (zl.swipe == 'left' or zl.swipe == 'right') then ctx.swiped = zl.swipe; end
    -- new lines below: a pill above the compose button
    if (below > 0 and not s.stick and not peek) then
        local label = (below == 1) and '1 new message' or (below .. ' new messages');
        local pw = K.tw(label, T.footnote, 'semibold') + 28;
        local px, py = x0 + (w - pw) * 0.5, y0 + h - 36;
        K.rect(dl, px, py, pw, 30, C.elevated, 15);
        K.glyph(dl, 'chevron_d', px + 12, py + 15, 22, C.tint, 2);
        K.text(dl, px + 22, K.vc(py, 30, T.footnote), T.footnote, C.tint, label, 'semibold');
        if (K.hit(zl, 'tap', px, py - 7, pw, 44)) then s.stick = true; end
    end
    -- compose
    Page.pencil_rect = { cbx, cby, 44, 44 };   -- (r17d3: the previews' pencil test)
    if (K.round_button(dl, zc, cbx + 22, cby + 22, cr, 'pencil', C.tint, C.label)) then
        -- (r17d3, Onzozo: "How am I supposed to type": the All tab's pencil showed a sheet of channels with no field) the
        -- keyboard at once: the tab's channel (Tell: a reply to the last tell); All and Battle the last one used, else
        -- Say. The compose bar's channel chip changes it.
        local p = TAB_PREFIX[Page.tab];
        if (Page.tab == 5) then p = tell_prefix(); end
        if (p == nil) then p = ctx.last_prefix or '/s '; end
        Page.sheet = false;
        if (ctx.compose) then ctx.compose(p); end
        if (not Page.sheet and ctx.collapse_auto) then ctx.collapse_auto(); end
    end
    -- the sheet of channel chips
    if (Page.sheet and zs) then
        local sx, sy, sw, sh = x0, y0 + h - sheet_h, w, sheet_h;
        K.rect_f(dl, sx, sy, sw, sh, C.elevated, 14, 48);
        K.grabber(dl, sx + sw * 0.5, sy + 5);
        K.text(dl, sx + m + 4, sy + 14, T.footnote, C.label2, 'SEND TO');
        local close = K.button(dl, zs, sx + sw - m - 76, sy + 2, 76, 44, 'Cancel', 'plain', T.body);
        local items = { { label = 'Party', key = '/p ' }, { label = 'LS1', key = '/l ' }, { label = 'LS2', key = '/l2 ' },
            { label = 'Say', key = '/s ' }, { label = 'Shout', key = '/sh ' },
            { label = Chat.last_tell and ('Tell ' .. Chat.last_tell) or 'Tell...', key = tell_prefix() }, { label = 'Command', key = '/' } };
        local t = K.chips(dl, zs, K.scroll('chat_chips'), sx + m, sy + 52, sw - m * 2, 40, items, nil, C.elevated);
        if (t and ctx.compose) then ctx.compose(items[t].key); Page.sheet = false; end
        if (close) then Page.sheet = false; end
        if (not Page.sheet and ctx.collapse_auto) then ctx.collapse_auto(); end
    end
end

return Page;
