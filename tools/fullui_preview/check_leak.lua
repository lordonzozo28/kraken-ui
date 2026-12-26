-- check_leak.lua (r17i-tray): no field's text can reach the command queue or the chat. Unlike check_compose (the module
-- alone) this drives the REAL call paths on the preview's fake game: run.lua's own setup (fullui.lua loaded, the floating
-- layer drawn by frame_float, so ctx.compose is the one xi_ui_float installs) and a host stand-in with host/fu_type.h's
-- fu_compose_route (purpose field -> handed to Lua; entry -> the game's line when open, else handed; chat -> the queue).
-- Fields: the Menu's search (a real tap on ##fu_f_search), the log's search (Log.find_open), the band / tray search
-- (Find.start, as xi_ui_dock calls it), the tray's page name and command slot (xi_pg_tray's ask), a game window's
-- field (F.text_entry, as xi_ui_world calls it for the AH search and the delivery name), each on iOS's bar and on the
-- Mac's chat line. Then a control: the chat button's bar does reach the queue, and the r17h floating ctx.compose
-- (xi.ui.type(prefix) with no purpose) is caught leaking.
--   build/luajit tools/fullui_preview/check_leak.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_leak: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Cmp = require('xi_ui_compose');
local scr = SCREENS.inner;
local O = { name = 'leak', drawer_model = true };
-- the host: the bar, its purpose, Send (fu_type.h fu_compose_route); QUEUE is xi_chat_queue
local QUEUE = {};
REG.purpose = 'chat';
xi.ui.type = function (t) REG.typed = REG.typed + 1; REG.bar = t or ''; REG.bar_up = true; if (not REG.ios) then REG.chat_open = true; end end;
local function send(text)
    local p = REG.purpose or 'chat';
    if (p == 'field') then REG.handed = text; return 'field'; end
    if (p == 'entry') then if (REG.chat_open) then REG.cmds[#REG.cmds + 1] = 'line:' .. text; return 'line'; end REG.handed = text; return 'field'; end
    QUEUE[#QUEUE + 1] = text:sub(1, 1) == '/' and text or ('/s ' .. text); return 'queue';
end
local function away() REG.bar_up, REG.bar, REG.purpose, REG.chat_open = false, '', 'chat', nil; REG.find_text = nil; Cmp.field = nil; end
local function frames(n) local c; for _ = 1, n or 1 do c = frame_float(scr, O); end return c; end
local SECRET = 'warp7';
-- types SECRET and a slash line in the bar, Send each, and checks nothing reached the queue or the chat
local function leak_check(what, opened_by)
    local q0, c0 = #QUEUE, #REG.cmds;
    ok(REG.purpose ~= 'chat', what .. ': the host told a field purpose (' .. tostring(REG.purpose) .. ')');
    if (REG.ios) then ok(not tostring(REG.bar or ''):find('/fullui', 1, true), what .. ': no "/fullui" in iOS\'s bar'); end
    for _, t in ipairs({ SECRET, '/s ' .. SECRET, SECRET .. ' <t>' }) do
        REG.find_text = t;
        send(t);
        frames(2);
    end
    ok(#QUEUE == q0, what .. ': nothing to the command queue' .. (#QUEUE > q0 and (' (got ' .. QUEUE[#QUEUE] .. ')') or ''));
    local said;
    for k = c0 + 1, #REG.cmds do
        local c = tostring(REG.cmds[k]);
        if (c:find(SECRET, 1, true) and not c:find('^set_input:') and not c:find('^line:')) then said = c; end
    end
    ok(said == nil, what .. ': the text never went out as a command (' .. tostring(said) .. ')');
    away();
end

for _, ios in ipairs({ true, false }) do
    local mode = ios and 'iOS bar' or 'Mac line';
    REG.ios, REG.native_compose = ios, ios;
    frames(2);
    ok(F.ctx.compose == Fl.compose, mode .. ': the floating ctx.compose is the one path (F.compose)');
    -- the Menu's search: a real tap on its field
    K.frame(scr.W - 12);
    Fl.pop, Fl.search = nil, nil; Fl.open('Menu', F.ctx);
    if (F.ctx.pages and F.ctx.pages.Menu) then F.ctx.pages.Menu.view = nil; end
    local cmds = frames(2);
    local sz; for _, c in ipairs(cmds) do if (c[1] == 'zone' and c[2] == '##fu_f_search') then sz = c; end end
    ok(sz ~= nil, mode .. ': the Menu\'s search field drawn');
    if (sz) then
        local t0 = REG.typed;
        frame_float(scr, { name = 'leak', drawer_model = true, press = { sz[3][1] + sz[4][1] * 0.5, sz[3][2] + sz[4][2] * 0.5 } });
        frame_float(scr, { name = 'leak', drawer_model = true, keep_touch = true });
        ok(REG.typed > t0, mode .. ': Menu search: the tap opened the bar');
        leak_check(mode .. ': Menu search');
    end
    Fl.pop, Fl.search = nil, nil;
    -- the log's search
    local Lg = require('xi_ui_log');
    Lg.find = nil; Lg.find_open('page', F.ctx);
    leak_check(mode .. ': log search');
    Lg.find = nil;
    -- the band's / tray's search (xi_ui_dock: Find.start)
    local Find = require('xi_ui_find');
    Find.start(F.ctx);
    leak_check(mode .. ': band search (Find)');
    pcall(Find.stop, 'test');
    -- the tray editor's typed fields (xi_pg_tray ask: ctx.compose('/fullui ' .. kind .. ' '))
    for _, kind in ipairs({ 'pagename', 'slotcmd', 'setname' }) do
        F.ctx.compose('/fullui ' .. kind .. ' ');
        leak_check(mode .. ': tray ' .. kind);
    end
    -- a game window's field: the AH search, the delivery name (xi_ui_world -> env.text_entry = F.text_entry)
    for _, w in ipairs({ { 'auc', 'Search' }, { 'post', 'Name' } }) do
        Fl.text_entry(3, { label = w[2], window = w[1] });
        ok(Cmp.field and Cmp.field.kind == 'entry', mode .. ': ' .. w[1] .. ' ' .. w[2] .. ': the entry field open');
        REG.chat_open = false;   -- (the game's line not open: the text handed back, a banner)
        leak_check(mode .. ': ' .. w[1] .. ' ' .. w[2] .. ' (game line closed)');
        Fl.text_entry(3, { label = w[2], window = w[1] });
        REG.chat_open = true;    -- (line mode: into the game's own line, its Enter)
        leak_check(mode .. ': ' .. w[1] .. ' ' .. w[2] .. ' (game line open)');
    end
end
-- the static half: nothing but xi_ui_compose opens the bar (xi.ui.type), and every "/fullui <kind>" prefix a field opens
-- with is a field kind (C.LOOK)
do
    local p = io.popen('grep -rnE "ui\\.type[ ,)(]|ui%.type|pcall\\(xi\\.ui\\.type" ' .. STAGE .. '/addons --include=*.lua');
    for line in p:lines() do
        local file, code = line:match('^([^:]+):%d+:(.*)$');
        if (file and not file:find('xi_ui_compose.lua', 1, true) and not code:match('^%s*%-%-')) then
            local c = code:gsub('%-%-.*$', '');
            ok(not c:find('ui.type', 1, true) or c:find('xi.ui.type)) then return', 1, true), 'only xi_ui_compose types: ' .. line);
        end
    end
    p:close();
    p = io.popen('grep -rhoE "compose\\(\'/fullui [a-z]+" ' .. STAGE .. '/addons --include=*.lua');
    for line in p:lines() do local kind = line:match('/fullui (%a+)'); ok(Cmp.LOOK[kind] ~= nil, 'a field prefix is a field kind: ' .. line); end
    p:close();
end
-- controls: the test sees a leak when there is one
REG.ios, REG.native_compose = true, true;
frames(1);
local q0 = #QUEUE;
F.ctx.compose('/p ');
send('/p hello');
ok(#QUEUE == q0 + 1 and REG.purpose == 'chat', 'control: the chat bar still reaches the queue');
away();
do   -- the r17h floating ctx.compose (feadde96 xi_ui_float.lua:3349): xi.ui.type(pre) with no purpose
    local q1 = #QUEUE;
    pcall(xi.ui.type, '/fullui band ');
    send(SECRET);
    ok(#QUEUE == q1 + 1 and QUEUE[#QUEUE] == '/s ' .. SECRET, 'control: the r17h path is caught saying /s ' .. SECRET);
    away();
end
io.stdout:write(('check_leak: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_leak' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_leak'));
chunk();
