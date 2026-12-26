--[[
  xi_ui_chat -- Full UI's chat log (addons/libs/xi_ui_chat.lua): lines from text_in sorted into
  channels, cleaned of the game's colour and control codes, the sender split from the words.
  Read only: it keeps what the game printed; it never blocks or changes a line.

    local Chat = require('xi_ui_chat')
    Chat.add(mode, message, me)        -> the entry (or nil for a line it drops)
    Chat.lines, Chat.unread[tab], Chat.seen(tab), Chat.clean(s), Chat.channel(mode)
--]]

local Chat = {};

Chat.MAX = 400;          -- lines kept
Chat.lines = {};         -- { { ch, mode, who, text, own, t, seq } }
Chat.seq = 0;
Chat.TABS = { 'All', 'Party', 'LS1', 'LS2', 'Tell', 'Say', 'Battle' };
Chat.unread = { 0, 0, 0, 0, 0, 0, 0 };
Chat.last_tell = nil;    -- the name of whoever last sent a tell
Chat.show_battle_in_all = false;

-- channel by chat mode (the client's chat log modes)
local Demo = require('xi_ui_demo');
local MODE = {
    [1] = 'say', [9] = 'say', [2] = 'shout', [10] = 'shout', [3] = 'yell', [11] = 'yell',
    [4] = 'tell', [12] = 'tell', [5] = 'party', [13] = 'party', [6] = 'ls1', [14] = 'ls1',
    [7] = 'emote', [15] = 'emote', [213] = 'ls2', [214] = 'ls2', [211] = 'unity', [212] = 'unity',
};
local OWN_MODE = { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true, [213] = true, [211] = true };

function Chat.channel(mode)
    mode = tonumber(mode) or 0;
    local c = MODE[mode];
    if (c) then return c; end
    if ((mode >= 20 and mode <= 119) or mode == 122 or (mode >= 160 and mode <= 175)) then return 'battle'; end
    return 'system';
end

-- the tab (index in TABS) a channel lands in besides All
local TAB_OF = { party = 2, ls1 = 3, ls2 = 4, tell = 5, say = 6, shout = 6, yell = 6, battle = 7 };
Chat.TAB_OF = TAB_OF;

-- a channel's name in All's captions (plain secondary text)
Chat.TAG = { party = 'Party', ls1 = 'LS1', ls2 = 'LS2', tell = 'Tell', say = 'Say', shout = 'Shout', yell = 'Yell', unity = 'Unity', emote = '' };

-- the slash command that speaks in a channel
Chat.PREFIX = { party = '/p ', ls1 = '/l ', ls2 = '/l2 ', say = '/s ', shout = '/sh ', yell = '/yell ', unity = '/u ' };

-- the game's text, cleaned for the page (r17m: xi_text.game does the conversion for every source)
function Chat.clean(s)
    if (type(s) ~= 'string') then return ''; end
    -- (r17m) one conversion for all game text (xi_text): colours / controls out, auto-translate as {phrase}, Shift-JIS
    -- (Japanese players' lines) to UTF-8, a byte it cannot read as U+FFFD; line breaks and tabs as spaces
    local r = require('xi_text').game(s);
    r = r:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '');
    return r;
end

-- the sender and the words of a chat line by its channel
local function split(ch, mode, s)
    -- a leading timestamp ("[12:34:56] " / "[12:34] ") from a timestamp addon
    s = s:gsub('^%[%d+:%d+:?%d*%]%s*', '');
    local who, text;
    if (ch == 'tell') then
        if (mode == 4) then who, text = s:match('^>>%s*([^%s:]+)%s*:%s*(.*)$');
        else who, text = s:match('^([^%s>]+)>>%s*(.*)$'); end
    elseif (ch == 'party') then
        who, text = s:match('^%(([^%)]+)%)%s*(.*)$');
    elseif (ch == 'ls1' or ch == 'ls2' or ch == 'unity') then
        who, text = s:match('^%[?%d?%]?<([^>]+)>%s*(.*)$');
    elseif (ch == 'say' or ch == 'shout' or ch == 'yell') then
        who, text = s:match('^([^%s:]+)%s*:%s*(.*)$');
    end
    if (who == nil) then return nil, s; end
    return who, text;
end
Chat.split = split;

-- (r17n2) the NPC lines as Full UI cleaned them (the talk modes the host keeps: 142, 144, 150-153), newest last. The
-- host's own copy (xi.ui.fullui_talk) went through res.c, which in the r17n app keeps the end code's "1" and lets a
-- colour code's parameter eat the next letter; Chat.talk_fix gives Full UI's copy of the same line instead.
Chat.talk = {};
local function talk_mode(m) return m == 142 or m == 144 or (m >= 150 and m <= 153); end
local function key(s) return (tostring(s or ''):gsub('[^%w]', '')); end
-- who, say as the host gave them -> who, say with say from Full UI's own copy when it is the same line (the host's
-- letters equal to ours, or ours and the stray "1"; a letter the host's converter ate: the newest line within 3 s whose
-- words end the same). Otherwise the host's, a trailing "1" after the line's last stop taken off only when ours has none.
function Chat.talk_fix(who, say)
    if (type(say) ~= 'string' or say == '') then return who, say; end
    local ks = key(say);
    for i = #Chat.talk, 1, -1 do
        local l = Chat.talk[i];
        local body = l.text;
        if (type(who) == 'string' and who ~= '') then
            local b2 = body:match('^' .. who:gsub('%p', '%%%0') .. '%s*:%s*(.*)$');
            if (b2) then body = b2; end
        end
        local kb = key(body);
        if (kb ~= '' and (ks == kb or ks == kb .. '1')) then return who, body; end
        local tail = kb:sub(-12);
        if (#kb > 12 and (ks:sub(-13) == tail .. '1' or ks:sub(-12) == tail) and (os.time() - (l.t or 0)) <= 3) then return who, body; end
    end
    local cut = say:match('^(.-[%.!%?%)\226\128\157])1$');
    return who, cut or say;
end

-- adds a line; me: the player's name (for own lines)
function Chat.add(mode, message, me, now)
    mode = tonumber(mode) or 0;
    local s = Chat.clean(message);
    if (s == '') then return nil; end
    if (talk_mode(mode)) then
        Chat.talk[#Chat.talk + 1] = { text = s, t = now or os.time() };
        if (#Chat.talk > 8) then table.remove(Chat.talk, 1); end
    end
    local ch = Chat.channel(mode);
    local who, text = split(ch, mode, s);
    local own = OWN_MODE[mode] == true;
    if (who ~= nil and me ~= nil and me ~= '' and who == me and ch ~= 'tell') then own = true; end
    Chat.seq = Chat.seq + 1;
    local e = { ch = ch, mode = mode, who = who, text = text, own = own, t = now or os.time(), seq = Chat.seq };
    if (ch == 'tell') then e.peer = who; end
    if (ch == 'tell' and not own and who) then Chat.last_tell = who; end
    local list = Chat.lines;
    list[#list + 1] = e;
    if (#list > Chat.MAX) then table.remove(list, 1); end
    -- unread: the channel's tab, and All unless it is battle (and not shown there)
    if (not own) then
        local tab = TAB_OF[ch];
        if (tab) then Chat.unread[tab] = Chat.unread[tab] + 1; end
        if (ch ~= 'battle' and ch ~= 'system') then Chat.unread[1] = Chat.unread[1] + 1; end
    end
    return e;
end

function Chat.seen(tab) Chat.unread[tab] = 0; end

-- does entry e show in tab i
function Chat.in_tab(e, i)
    if (Demo.on and not Demo.chat_ok(e)) then return false; end   -- (fullui-video) /fullui demo: system and battle only
    if (i == 1) then
        if (e.ch == 'battle') then return Chat.show_battle_in_all; end
        return true;
    end
    return TAB_OF[e.ch] == i;
end

function Chat.clear()
    Chat.talk = {};
    Chat.lines = {};
    Chat.unread = { 0, 0, 0, 0, 0, 0, 0 };
end

return Chat;
