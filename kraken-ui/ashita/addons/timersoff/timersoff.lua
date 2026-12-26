--[[
Turns off the app's own recast bars (its built-in "timers" mod: orange bars for abilities, blue for spells, upper right).

The app starts that mod with the game unless its settings file, mods.cfg in its data folder, says [mods] timers=off. That is
the line the switch on Config > Addons writes. This writes the same line, once. The mod reads it when the game starts, so bars
that are already up stay until the game is closed and opened again.

To have the bars back: Config > Addons > timers > On, then close and open the game. A timers line that is already in the file,
on or off, is the player's choice and is never changed here.

The app keeps its settings in memory and writes the whole file when one changes, which would drop the line in the session it
was added. So it is looked for again every few seconds until the game closes. After that the app keeps it itself, and this
does not need to start with the game: it is not on the phone's own start list.
]]
addon.name    = 'timersoff';
addon.author  = 'Lord Onzozo';
addon.version = '1.0';
addon.desc    = "Turns off the app's built-in recast bars.";

require 'common';

local EVERY = 5;
local next_look = 0;

-- the file with the line added, or nil when it has one already
local function with_line(text)
    local section, at = '', nil;
    local pos = 1;
    while (pos <= #text) do
        local stop = text:find('\n', pos, true) or #text;
        local line = text:sub(pos, stop):gsub('[\r\n]+$', '');
        local name = line:match('^%[([^%]]*)%]');
        if (name) then
            section = name;
            if (name == 'mods' and not at) then at = stop; end
        elseif (section == 'mods' and line:match('^timers=')) then
            return nil;
        end
        pos = stop + 1;
    end
    if (at) then
        local head = text:sub(1, at);
        return head .. (head:sub(-1) == '\n' and '' or '\n') .. 'timers=off\n' .. text:sub(at + 1);
    end
    return text .. ((text == '' or text:sub(-1) == '\n') and '' or '\n') .. (text == '' and '' or '\n') .. '[mods]\ntimers=off\n';
end

-- true when it wrote the line
local function turn_off()
    local dir = xi and xi.paths and xi.paths.data;
    if (type(dir) ~= 'string' or dir == '') then return false; end
    local path = dir .. (dir:match('[/\\]$') and '' or '/') .. 'mods.cfg';
    local text = '';
    local f, _, code = io.open(path, 'rb');
    if (f) then
        text = f:read('*a');
        f:close();
        if (text == nil) then return false; end
    elseif (code ~= 2) then
        return false;   -- there, but not readable: leave it alone
    end
    local new = with_line(text);
    if (not new) then return false; end
    -- beside it first, then in its place, so the settings are never half written
    local tmp = path .. '.timersoff';
    local w = io.open(tmp, 'wb');
    if (not w) then return false; end
    local ok = w:write(new);
    ok = w:close() and ok;
    if (not ok) then os.remove(tmp); return false; end
    if (not os.rename(tmp, path)) then os.remove(tmp); return false; end
    return true;
end

ashita.events.register('load', 'timersoff_load', function ()
    local ok, wrote = pcall(turn_off);
    if (ok and wrote) then
        print('[timersoff] The recast bars are off from the next time the game starts. Config > Addons > timers turns them back on.');
    end
end);

ashita.events.register('d3d_present', 'timersoff_look', function ()
    local now = os.time();
    if (now < next_look) then return; end
    next_look = now + EVERY;
    pcall(turn_off);
end);
