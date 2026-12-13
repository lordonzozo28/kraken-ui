--[[ xi_ui_compose.lua (r17g): what the compose bar is open for.

Onzozo's phone: a search typed in iOS's bar (the log's, the Menu's, the band's; a game window's name field) was said aloud,
"/s potion". The bar opened empty (the "/fullui logfind " prefix only ever reached the game's chat line, which iOS's bar
never opens), and the host sends every plain line as /s.

Now every opening says its purpose:
  chat   the chat line and commands: the host runs Send through the command queue, as before (prefix in the bar)
  field  a search or a game window's field: the host hands the text back here (xi.ui.compose_take) and NEVER to the
         command queue; C.poll gives it to the field it was opened for:
           find     the floating Menu's search       (F.search)
           logfind  the log's search                 (Log.find_command)
           band     (old) the band board's search: now the search over the keyboard, as act
           act      (fullui-tray) the search over the keyboard (xi_ui_find): the results live above the bar as typed
                    (xi.ui.compose_text), Send runs the top hit, nothing is ever said
           pagename (fullui-tray) a tray page's new name     slotcmd  a command slot's line(s) for the tray
           entry    a game window's text field (F.text_entry: AH search, delivery name, comment). (typing lane) The
                    host's line mode: while the game's input line is open the bar is its keyboard (each letter copied
                    in, Send its Enter) and nothing reaches Lua or the command queue; only a Send while the line is
                    not open comes back here: a banner "Type this in the game's window", nothing sent
A field's text with no field waiting (it closed) is dropped, logged. The host puts the purpose back to chat whenever the bar
goes away.

(r17i-tray) ONE compose path. Every opening of the bar, from any layer, goes through C.begin (ctx.compose in fullui.lua
and in xi_ui_float are both thin calls to it) or C.open_entry (F.text_entry); nothing else calls xi.ui.type. Three
purposes, one route each (host fu_type.h fu_compose_route):
  chat        chat lines and commands          -> the host's command queue (FU_PURPOSE_CHAT / FU_ROUTE_QUEUE)
  field       our own fields: log / Menu / band / tray search, page name, command slot
                                               -> back to Lua only (FU_PURPOSE_FIELD / FU_ROUTE_FIELD, C.poll), never
                                                  the queue; the "/fullui <kind>" line only ever in the game's own chat
                                                  line (the Mac), where /fullui is blocked by the addon, never iOS's bar
  entry       a game window's field (AH search, delivery name, comment)
                                               -> the game's input line via line mode (FU_PURPOSE_LINE / FU_ROUTE_LINE),
                                                  else back to Lua (a banner), never the queue
xi.ui.compose_text (a field's bar as typed, for live results) and compose_close (the bar away, as Cancel) only read and
close: they are no route. Fail closed: a host with no compose_purpose cannot be told a field's purpose, so a field never opens its bar there.
tools/fullui_preview/check_leak.lua drives every field's real call path and checks nothing reaches the queue. --]]
local C = {};

C.field = nil;   -- { kind, entry, at }: the field the bar is open for, nil: chat

-- a prefix the Menu, the log or the band open the bar with: its field and the text already in it
function C.purpose(prefix)
    local kind, rest = tostring(prefix or ''):match('^/fullui%s+(%a+)%s*(.*)$');
    if (C.LOOK[kind]) then return kind, rest or ''; end
    return nil, prefix or '';
end

-- (typing lane) the purpose, with the bar's chip label and placeholder for a field; 'entry' (a game window's field: the
-- host's line mode) falls back to 'field' on a host that does not know it (it answers nothing), so a name is never said
local function tell(ui, p, label, hint)
    if (not (ui and ui.compose_purpose)) then return; end
    local ok, known = pcall(ui.compose_purpose, p, label, hint);
    if (p == 'entry' and not (ok and known == true)) then pcall(ui.compose_purpose, 'field'); end
end
C.LOOK = { find = { 'Search', 'Search the menu' }, logfind = { 'Search', 'Search the log' }, band = { 'Search', 'Find an action' },
    act = { 'Search', 'Spells, abilities, items, commands' }, pagename = { 'Page', 'The page\'s name' }, setname = { 'Set', 'The set\'s name' }, slash = { 'Command', '/command' }, slotcmd = { 'Command', '/ja "Provoke" <t>; /wait 1; ...' } };
-- (fullui-tray) the field's text as it is typed, from a host that tells it (xi.ui.compose_text: nil while no field's bar
-- is up), else nil
function C.live(ui)
    if (not (ui and ui.compose_text)) then return nil, false; end
    local ok, t = pcall(ui.compose_text);
    if (not ok) then return nil, false; end
    return t, true;
end
-- (r17j) the top of iOS's bar over the keyboard, in the layer's points (compose_text's third answer), nil unknown: while
-- that bar is up the host does not cut the layer at the keyboard (the keys cover its foot, as in any app)
function C.bar_top(ui)
    if (not (ui and ui.compose_text)) then return nil; end
    local ok, _, _, top = pcall(ui.compose_text);
    if (ok and type(top) == 'number' and top > 0) then return top; end
    return nil;
end
-- true where iOS's own bar types (no game chat line under it): a field never needs the "/fullui ..." line there. The
-- host says (compose_text's second answer); an older one: where the native pieces answer (never on the Mac)
function C.ios_bar(ui)
    if (ui and ui.compose_text) then
        local ok, _, ios = pcall(ui.compose_text);
        return ok and ios == true;
    end
    local okN, Nat = pcall(require, 'xi_ui_native');
    return okN and type(Nat) == 'table' and Nat.available and Nat.available() or false;
end
-- put the bar away (a search that ran its hit): the host's Cancel, else nothing
function C.close(ui)
    C.field = nil;
    if (ui and ui.compose_close) then pcall(ui.compose_close); return true; end
    return false;
end

-- (jobicons lane, Onzozo 8 Dec: a "/" key that always opens an EMPTY command line starting with "/", never a channel's
-- prefill, nothing ever said) the command line: on iOS's bar a field of its own ('slash'): the host hands the line back
-- here, untouched by the bar's channel, and C.slash_line makes it a command or nothing; on the Mac the game's own chat
-- line with "/" in it. Every "/" opening (the "/" key, the chat button's hold, the Chat page's Command chip) is this one.
C.SLASH = '/fullui slash /';
function C.slash_prefix(ui) return (C.ios_bar(ui) and ui and ui.compose_purpose) and C.SLASH or '/'; end
-- the line Send gave the command line: a command to run ("/" first, added when missing), or nil (empty, just "/")
function C.slash_line(text)
    local t = tostring(text or ''):gsub('[\r\n]+', ' '):gsub('^%s+', ''):gsub('%s+$', '');
    if (t == '' or t:match('^/+$')) then return nil; end
    if (t:sub(1, 1) ~= '/') then t = '/' .. t; end
    return t;
end

-- opens the bar for a prefix: a field's (its text only, no "/fullui ...") or the chat's
function C.open(ui, prefix, now)
    if (prefix == '/' and C.ios_bar(ui) and ui and ui.compose_purpose) then prefix = C.SLASH; end
    local kind, rest = C.purpose(prefix);
    if (kind) then
        if (not (ui and ui.compose_purpose)) then C.field = nil; return 'none', kind; end   -- (fail closed: see the top)
        C.field = { kind = kind, at = now or 0 };
        local look = C.LOOK[kind] or {};
        tell(ui, 'field', look[1], look[2]);
        if (ui and ui.type) then pcall(ui.type, rest); end
        return 'field', kind;
    end
    C.field = nil;
    tell(ui, 'chat');
    if (ui and ui.type) then pcall(ui.type, rest); end
    return 'chat';
end

-- (r17i-tray) the one opening for ctx.compose: the bar for its purpose (C.open), and the line to put in the game's own
-- chat line once it opens (nil: none). A field's "/fullui <kind>" goes there only where the game's line is the keyboard
-- (the Mac), never into iOS's bar; a field the host could not be told about opens nothing
function C.begin(ui, prefix, now)
    local how, kind = C.open(ui, prefix or '', now);
    local line = prefix or '';
    if (how == 'none' or (how == 'field' and C.ios_bar(ui)) or line == '') then line = nil; end
    return how, kind, line;
end

-- (hot-chat2) the channel a line sent was said on, as the prefix the feather opens the next line with: "/p hi" -> "/p ",
-- "/tell Bob hi" -> "/t Bob "; nil for a command or a line with nothing said
C.CHAN = { s = '/s ', say = '/s ', p = '/p ', party = '/p ', l = '/l ', linkshell = '/l ', l2 = '/l2 ', linkshell2 = '/l2 ',
    sh = '/sh ', shout = '/sh ', y = '/yell ', yell = '/yell ', u = '/u ', unity = '/u ', em = '/em ', emote = '/em ' };
function C.channel_of(line)
    local cmd, rest = tostring(line or ''):match('^/(%a+%d?)%s+(.*)$');
    if (cmd == nil) then return nil; end
    cmd = cmd:lower();
    if (cmd == 't' or cmd == 'tell') then local who = rest:match('^(%S+)%s+%S'); return who and ('/t ' .. who .. ' ') or nil; end
    if (not rest:match('%S')) then return nil; end
    return C.CHAN[cmd];
end

-- opens the bar for a game window's text field (F.text_entry)
function C.open_entry(ui, entry, now)
    if (not (ui and ui.compose_purpose)) then C.field = nil; return 'none', 'entry'; end   -- (fail closed)
    C.field = { kind = 'entry', entry = entry, at = now or 0 };
    tell(ui, 'entry', entry and entry.label or 'Text', entry and entry.placeholder or nil);
    if (ui and ui.type) then pcall(ui.type, ''); end
    return 'field', 'entry';
end

-- each frame: a field's text after Send, to its field. h = { find = f(text), logfind = f(text), band = f(text),
-- entry = f(text, entry), flog = f(line) }. Returns the kind it went to, 'dropped', or nil (nothing came)
function C.poll(ui, h)
    if (not (ui and ui.compose_take)) then return nil; end
    local ok, text = pcall(ui.compose_take);
    if (not ok or type(text) ~= 'string') then return nil; end
    local f = C.field;
    local fn = f and h and h[f.kind];
    if (not fn) then
        if (h and h.flog) then h.flog(('compose: a field\'s text (%d characters) with no field open: dropped, not sent'):format(#text)); end
        return 'dropped';
    end
    if (f.kind ~= 'entry' and f.kind ~= 'slash') then   -- (a search stays open for the next query; the game's field, the command line: one line)
        pcall(fn, text, f.entry);
    else
        C.field = nil;
        pcall(fn, text, f.entry);
    end
    if (h.flog) then h.flog(('compose: %d characters to the %s field (never sent)'):format(#text, f.kind)); end
    return f.kind;
end

return C;
