-- check_chatland.lua (r17j, Onzozo 8 Dec: turned, "the text from the chat bled over off screen ... to the left", and "when I
-- open up the tray of abilities, the chat moves up into the right"): in the two turned shapes the chat column and every
-- bubble sit inside the screen at the left (never x < the edge), and opening the tray (the band's sections) leaves the
-- column where it was when the band is not across it. Drives the REAL floating layer on the preview's fake game.
--   build/luajit tools/fullui_preview/check_chatland.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_chatland: run.lua has no scenarios marker to cut at');
local body = [==[
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local Chat = F.Chat or require('xi_ui_chat');
local Lg = require('xi_ui_log');
local O = { name = 'chatland', drawer_model = true };
local function frames(scr, n) for _ = 1, n or 1 do frame_float(scr, O); end end
local function line(text)
    local e = Chat.add(5, text, 'Rinna');
    Fl.add_line(e, 'Rinna');
    local b = Fl.bubbles[#Fl.bubbles];
    if (b) then b.t = MOCK.clock; b.life = 60; end
end
for _, sn in ipairs({ 'cover_land', 'inner_land', 'cover', 'inner' }) do
    local scr = SCREENS[sn];
    Fl.bubbles = {}; Fl.pins = {}; Fl.pop = nil; Fl.band_full = false;
    frames(scr, 2);
    line('(Taru) a long line of chat that would run off the left edge if the margin were taken twice in a turned shape');
    line('(Lyra) short one');
    frames(scr, 2);
    local x_closed = Lg.col_x; if os.getenv("DBG") then local t = {sn, #Fl.bubbles, Lg.col_x, Fl.drawer ~= nil, Fl.cfg.chat, Lg.on and Lg.on(Fl), Fl.bubbles[1] and Fl.bubbles[1].t, Fl.bubbles[1] and Fl.bubbles[1].life, Fl.sit, Fl.pop}; for k = 1, 10 do t[k] = tostring(t[k]); end io.stdout:write(table.concat(t, " "), "\n"); end
    local minx = 1e9;
    for _, b in ipairs(Fl.bubbles) do if (b.rect and b.rect[3] > 0) then minx = math.min(minx, b.rect[1]); end end
    ok(minx < 1e9, sn .. ': the bubbles drawn');
    ok(minx >= (sn:find('land') and (Fl.EDGE or 12) or 0) - 0.5, sn .. ': no bubble past the left edge (x ' .. tostring(minx) .. ')');
    if (sn:find('land')) then
        ok(x_closed and x_closed >= (Fl.EDGE or 12), sn .. ': the column at least the edge in (' .. tostring(x_closed) .. ')');
        -- engaged, the band up (run.lua's board test), closed then opened
        MOCK.target_index, MOCK.my_status = 210, 1;
        local B = { name = 'board' };
        Fl.band_full = false; frame_float(scr, B); frame_float(scr, B);
        x_closed = Lg.col_x;
        Fl.band_full = true;
        frame_float(scr, B); frame_float(scr, B);
        local jr = Fl.frame_rects and Fl.frame_rects.job;
        if (os.getenv('DBG')) then io.stdout:write(sn, ' band ', tostring(jr and table.concat(jr, ',', 1, 4)), ' beside ', tostring(jr and Fl.beside_chat(jr)), ' col ', tostring(Lg.col_x), '\n'); end
        ok(jr ~= nil, sn .. ': the band drawn');
        -- the band across the column: the column goes up over it, never sideways; beside it: it stays put
        ok(Lg.col_x == x_closed, sn .. ': the tray opened: the column not moved sideways (' .. tostring(x_closed) .. ' -> ' .. tostring(Lg.col_x) .. ')');
        local minx2 = 1e9;
        for _, b in ipairs(Fl.bubbles) do if (b.rect and b.rect[3] > 0) then minx2 = math.min(minx2, b.rect[1]); end end
        ok(minx2 >= (Fl.EDGE or 12) - 0.5, sn .. ': the tray open: no bubble past the left edge');
        Fl.band_full = false;
    end
end
io.stdout:write(('check_chatland: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('TMPDIR') or '/tmp') .. '/fullui_chatland' };
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=run.lua+check_chatland'));
chunk();
