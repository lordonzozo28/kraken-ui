--[[
* Addons - Copyright (c) 2025 Ashita Development Team
* Contact: https://www.ashitaxi.com/
* Contact: https://discord.gg/Ashita
*
* This file is part of Ashita.
*
* Ashita is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* Ashita is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with Ashita.  If not, see <https://www.gnu.org/licenses/>.
--]]

--[[
* TParty 1.2 by atom0s, changed on 2026-12-26 for the iPhone build (XI on Anything). What is different from the original:
*   - The numbers follow the game's own party, alliance and target windows, read each frame from the game's list of open
*     windows, in place of fixed distances from the screen's corner. The size of the picture is read each frame too, so
*     turning or folding the phone needs no reload.
*   - Nothing is drawn while the window it belongs to is closed, hidden, or under another of the game's windows.
*   - The numbers have a thin dark edge, as the game's own have.
*   - /tparty on | off, /tparty tp on | off, /tparty target on | off, kept with the settings.
*   - On the phone it adds itself, once, to the list of add-ons that start with the game (scripts/default.txt).
* Which numbers, their colours, sizes and places beside the names are the original's.
--]]

addon.name      = 'tparty';
addon.author    = 'atom0s';
addon.version   = '1.2-phone.1';
addon.desc      = 'Displays party member TP amounts and target health percent.';
addon.link      = 'https://ashitaxi.com/';

require 'common';

local chat      = require 'chat';
local fonts     = require 'fonts';
local settings  = require 'settings';

-- Default Settings
local default_settings = T{
    enabled = true,
    party = T{
        show = true,
        font = T{
            visible = false,
            can_focus = false,
            locked = true,
            font_family = 'Arial',
            font_height = 10,
            bold = true,
            italic = true,
            right_justified = true,
            color = 0xFFFFFFFF,
            color_outline = 0xFF000000,
        },
    },
    target = T{
        show = true,
        font = T{
            visible = false,
            can_focus = false,
            locked = true,
            font_family = 'Arial',
            font_height = 8,
            bold = true,
            italic = true,
            right_justified = true,
            color = 0xFFFFFFFF,
            color_outline = 0xFF000000,
        },
    },
};

-- TParty Variables
local tparty = T{
    font_target = nil,
    font_party = T{ },
    settings = settings.load(default_settings),
};

--[[
* Where a number sits in its window, in the menus' pixels: its right edge from the window's right edge, the first one's top
* from the window's top, the next one's from there, and the font's height. These are the original's distances from the
* screen's corner, less where the game's own layouts put the windows (112 wide, 16 from the right; the party 14 + 20 a
* member high, 16 from the foot; the alliance's two 100 high at 48 and 150 of 448; the target's 44 high over the party).
--]]
local PLACES = {
    party   = { right = 79, top = 16, step = 20, size = 10 },
    raid1   = { right = 84, top = 12, step = 16, size = 8 },
    raid2   = { right = 84, top = 11, step = 16, size = 8 },
    target  = { right = 86, top = 26, step = 0,  size = 8 },
};

-- The windows' names in the game's layouts. The party's changes with the number of members.
local WINDOWS = { partywin = 'party', raid1 = 'raid1', raid2 = 'raid2', targetwi = 'target' };
for x = 0, 6 do
    WINDOWS['ptw' .. x] = 'party';
end

-- The game's windows that never lie over the party list.
local HUD = T{ 'logwindo', 'logwin2', 'buff', 'helpwind', 'titlewin', 'netstat', 'gaugewin', 'casttime', 'inline', 'compass', 'resynus' };

local read8, read16, read32 = ashita.memory.read_uint8, ashita.memory.read_int16, ashita.memory.read_uint32;

--[[
* The two places in the game this needs: its list of open windows, and its record of the screen's and the menus' size (the
* one libs/scaling.lua reads). 0 when a game update moved them: then nothing is drawn, and the chat says so once.
--]]
local function find_global(pattern, offset)
    local ptr = ashita.memory.find(0, 0, pattern, offset, 0x00);
    return (ptr ~= nil and ptr ~= 0) and read32(ptr) or 0;
end
local manager   = find_global('5355568BE957B9????????E8', 0x07);
local display   = find_global('A1????????85C05E74????80', 0x01);

--[[
* Returns the size of the menus' layer in its own pixels.
--]]
local function menu_size()
    local ptr = display ~= 0 and read32(display) or 0;
    if (ptr == 0) then
        return 0, 0;
    end
    return ashita.memory.read_uint16(ptr + 0x14), ashita.memory.read_uint16(ptr + 0x16);
end

--[[
* Returns the game's windows the numbers belong to, by kind, and the windows that may lie over them.
--]]
local function game_windows()
    local mine, others = { }, { };
    local node, n = manager ~= 0 and read32(manager) or 0, 0;
    while (node ~= 0 and n < 128) do
        local window = read32(node + 0x10);
        local layout = window ~= 0 and read32(window + 0x04) or 0;
        if (layout ~= 0 and read8(node + 0x14) == 0) then
            local name = (ashita.memory.read_string(layout + 0x4E, 8) or ''):match('^[%w_]+') or '';
            local rect = { name = name, x0 = read16(window + 0x3A), y0 = read16(window + 0x3C), x1 = read16(window + 0x3E), y1 = read16(window + 0x40) };
            if (rect.x1 > rect.x0 and rect.y1 > rect.y0) then
                if (WINDOWS[name] ~= nil) then
                    mine[WINDOWS[name]] = rect;
                elseif (name ~= '' and not HUD:contains(name)) then
                    others[#others + 1] = rect;
                end
            end
        end
        node = read32(node);
        n = n + 1;
    end
    return mine, others;
end

--[[
* Returns how the menus' pixels become the add-ons' pixels on the picture; nil while the game's windows are not on it.
--]]
local function picture()
    local mw, mh = menu_size();
    if (mw < 100 or mh < 100) then
        return nil;
    end
    if (xi == nil or xi.ui == nil or xi.ui.screen == nil) then
        local ptr = read32(display);
        return { x = 0, y = 0, w = ashita.memory.read_uint16(ptr + 0x10) / mw, h = ashita.memory.read_uint16(ptr + 0x12) / mh, mw = mw, mh = mh };
    end
    local sw, sh = xi.ui.screen();
    local map = { x = 0, y = 0, w = sw / mw, h = sh / mh, mw = mw, mh = mh };
    -- With Full UI on the game's own windows show only beside it (2) or while the player is in the game's menus..
    local mode, session = 0, 0;
    if (xi.ui.fullui ~= nil) then
        mode, session = xi.ui.fullui();
    end
    if ((mode or 0) > 0) then
        if (mode ~= 2 and (session or 0) == 0) then
            return nil;
        end
        local m = xi.ui.menu_map ~= nil and xi.ui.menu_map() or nil;
        if (m ~= nil and m.seen and m.u1 > m.u0 and m.v1 > m.v0) then
            map.w = sw * (m.x1 - m.x0) / (m.u1 - m.u0) / mw;
            map.h = sh * (m.y1 - m.y0) / (m.v1 - m.v0) / mh;
            map.x = sw * m.x0 - m.u0 * mw * map.w;
            map.y = sh * m.y0 - m.v0 * mh * map.h;
        end
    end
    return map;
end

--[[
* Returns if another of the game's windows lies over the given place.
--]]
local function covered(others, map, x0, y0, x1, y1)
    for _, r in ipairs(others) do
        -- (one the size of the whole screen is no window the player sees, but the maps are)
        local whole = r.x1 - r.x0 >= map.mw * 0.95 and r.y1 - r.y0 >= map.mh * 0.95 and not r.name:startswith('map');
        if (not whole and r.x0 < x1 and r.x1 > x0 and r.y0 < y1 and r.y1 > y0) then
            return true;
        end
    end
    return false;
end

--[[
* Sets one property of a font object, only when it changes.
--]]
local function put(font, key, value)
    if (font.last[key] ~= value) then
        font.last[key] = value;
        font.object[key] = value;
    end
end

--[[
* Draws a number in its window, or takes it away.
*
* @param {table} font - The font object.
* @param {table} place - Its entry of PLACES.
* @param {table} window - The game's window; nil if it is not open.
* @param {number} row - The row in the window, from 0.
* @param {table} map - The picture.
* @param {table} others - The windows that may lie over it.
* @param {string} text - The number; nil for none.
* @param {number} color - Its color.
--]]
local function show(font, place, window, row, map, others, text, color)
    if (map == nil or window == nil or text == nil) then
        put(font, 'visible', false);
        return;
    end
    local x, y = window.x1 - place.right, window.y0 + place.top + place.step * row;
    if (y + place.size > window.y1 or covered(others, map, x - #text * place.size * 0.75, y, x, y + place.size * 1.4)) then
        put(font, 'visible', false);
        return;
    end
    put(font, 'font_height', place.size * map.h);
    put(font, 'position_x', map.x + x * map.w);
    put(font, 'position_y', map.y + y * map.h);
    put(font, 'color', color);
    put(font, 'text', text);
    put(font, 'visible', true);
end

local function new_font(s)
    return { object = fonts.new(s), last = { } };
end

--[[
* Updates the font object settings and saves the current settings.
*
* @param {table} s - The new settings table to use for the addon settings. (Optional.)
--]]
local function update_settings(s)
    -- Update the settings table..
    if (s ~= nil) then
        tparty.settings = s;
    end

    -- Apply the font settings; the next frame places them again..
    if (tparty.font_target ~= nil) then
        tparty.font_target.object:apply(tparty.settings.target.font);
        tparty.font_target.last = { };
    end
    tparty.font_party:each(function (v, _)
        v.object:apply(tparty.settings.party.font);
        v.last = { };
    end);

    -- Save the current settings..
    settings.save();
end

--[[
* Registers a callback for the settings to monitor for character switches.
--]]
settings.register('settings', 'settings_update', update_settings);

--[[
* Prints the addon help information.
*
* @param {boolean} isError - Flag if this function was invoked due to an error.
--]]
local function print_help(isError)
    -- Print the help header..
    if (isError) then
        print(chat.header(addon.name):append(chat.error('Invalid command syntax for command: ')):append(chat.success('/' .. addon.name)));
    else
        print(chat.header(addon.name):append(chat.message('Available commands:')));
    end

    local cmds = T{
        { '/tparty help', 'Displays the addons help information.' },
        { '/tparty (on | off)', 'Turns all of it on, or off for the game\'s own party list.' },
        { '/tparty tp (on | off)', 'The TP of the party and the alliance.' },
        { '/tparty target (on | off)', 'The target\'s health percent.' },
        { '/tparty (reload | rl)', 'Reloads the addons settings from disk.' },
        { '/tparty reset', 'Resets the addons settings to default.' },
    };

    -- Print the command list..
    cmds:ieach(function (v)
        print(chat.header(addon.name):append(chat.error('Usage: ')):append(chat.message(v[1]):append(' - ')):append(chat.color1(6, v[2])));
    end);
end

--[[
* The phone starts the add-ons its scripts/default.txt names. An update over the air brings the add-on but not that list, so
* the add-on puts itself on it: one line at the end, once. A line that is there already, also one switched off with a #,
* is left alone.
--]]
local function start_with_the_game()
    if (xi == nil or xi.panel == nil) then
        return;
    end
    local path = addon.path .. '../../scripts/default.txt';
    local f = io.open(path, 'rb');
    if (f == nil) then
        return;
    end
    local list = f:read('*a');
    f:close();
    if (list == nil or list == '' or ('\n' .. list:lower()):find('\n[^\n]*/addon%s+load%s+tparty%f[^%w]')) then
        return;
    end
    f = io.open(path, 'ab');
    if (f ~= nil) then
        f:write((list:sub(-1) == '\n' and '' or '\r\n') .. '/addon load tparty\r\n');
        f:close();
    end
end

--[[
* event: load
* desc : Event called when the addon is being loaded.
--]]
ashita.events.register('load', 'load_cb', function ()
    tparty.font_target = new_font(tparty.settings.target.font);
    for x = 1, 18 do
        tparty.font_party[x] = new_font(tparty.settings.party.font);
    end
    if (manager == 0 or display == 0) then
        print(chat.header(addon.name):append(chat.error('The game was updated and its party window was not found. Nothing is drawn.')));
    end
    pcall(start_with_the_game);
end);

--[[
* event: unload
* desc : Event called when the addon is being unloaded.
--]]
ashita.events.register('unload', 'unload_cb', function ()
    if (tparty.font_target ~= nil) then
        tparty.font_target.object:destroy();
        tparty.font_target = nil;
    end

    if (tparty.font_party ~= nil) then
        tparty.font_party:each(function (v, _)
            v.object:destroy();
        end);
        tparty.font_party = T{ };
    end

    settings.save();
end);

--[[
* event: command
* desc : Event called when the addon is processing a command.
--]]
ashita.events.register('command', 'command_cb', function (e)
    -- Parse the command arguments..
    local args = e.command:args();
    if (#args == 0 or args[1]:lower() ~= '/tparty') then
        return;
    end

    -- Block all tparty related commands..
    e.blocked = true;

    -- Handle: /tparty help - Shows the addon help.
    if (#args == 2 and args[2]:any('help')) then
        print_help(false);
        return;
    end

    -- Handle: /tparty (on|off) - Turns the addon's numbers on or off.
    -- Handle: /tparty (tp|target) (on|off) - The same for one of the two.
    local word = args[#args]:lower();
    if (word:any('on', 'off') and (#args == 2 or (#args == 3 and args[2]:lower():any('tp', 'target')))) then
        local on = word == 'on';
        local what = 'TParty';
        if (#args == 2) then
            tparty.settings.enabled = on;
        elseif (args[2]:lower() == 'tp') then
            tparty.settings.party.show = on;
            what = 'Party TP';
        else
            tparty.settings.target.show = on;
            what = 'Target HP percent';
        end
        settings.save();
        print(chat.header(addon.name):append(chat.message(('%s is %s.'):format(what, on and 'on' or 'off'))));
        return;
    end

    -- Handle: /tparty (reload|rl) - Reloads the addon settings from disk.
    if (#args == 2 and args[2]:any('reload', 'rl')) then
        settings.reload();
        print(chat.header(addon.name):append(chat.message('Settings reloaded from disk.')));
        return;
    end

    -- Handle: /tparty reset - Resets the addon settings to default.
    if (#args == 2 and args[2]:any('reset')) then
        settings.reset();
        print(chat.header(addon.name):append(chat.message('Settings reset to defaults.')));
        return;
    end

    -- Unhandled: Print help information..
    print_help(true);
end);

--[[
* event: d3d_present
* desc : Event called when the Direct3D device is presenting a scene.
--]]
ashita.events.register('d3d_present', 'present_cb', function ()
    if (tparty.font_target == nil) then
        return;
    end

    local s = tparty.settings;
    local map = s.enabled and picture() or nil;
    local windows, others = { }, { };
    if (map ~= nil) then
        windows, others = game_windows();
    end

    -- Update the target font..
    local text = nil;
    if (windows.target ~= nil and s.target.show) then
        local target = GetEntity(AshitaCore:GetMemoryManager():GetTarget():GetTargetIndex(0));
        text = target ~= nil and tostring(target.HPPercent) or nil;
    end
    show(tparty.font_target, PLACES.target, windows.target, 0, map, others, text, s.target.font.color);

    -- Obtain the party and main players zone id..
    local party = AshitaCore:GetMemoryManager():GetParty();
    local zone = party:GetMemberZone(0);

    -- Update the party TP fonts..
    for x = 1, 18 do
        local kind = x <= 6 and 'party' or x <= 12 and 'raid1' or 'raid2';
        local tp = nil;
        if (windows[kind] ~= nil and s.party.show and party:GetMemberIsActive(x - 1) ~= 0 and party:GetMemberZone(x - 1) == zone) then
            tp = party:GetMemberTP(x - 1);
        end
        show(tparty.font_party[x], PLACES[kind], windows[kind], (x - 1) % 6, map, others, tp ~= nil and tostring(tp) or nil,
            (tp or 0) >= 1000 and 0xFF00FF00 or s.party.font.color);
    end
end);
