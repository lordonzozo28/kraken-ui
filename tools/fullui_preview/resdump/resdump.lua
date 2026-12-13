addon.name = 'resdump'; addon.author = 'x'; addon.version = '1';
local OUT = os.getenv('RESDUMP_OUT');
local function q(s) return ('%q'):format(tostring(s or '')); end
ashita.events.register('command', 'rd', function (e)
    if (e.command ~= '/resdump') then return end
    e.blocked = true;
    local rm = AshitaCore:GetResourceManager();
    local f = io.open(OUT .. '/realres.lua', 'w');
    f:write('return {\nbuffs = {\n');
    for _, id in ipairs({ 33, 40, 41, 43, 251, 4, 13, 116, 42, 39, 36, 37, 94, 3, 6, 2, 5, 19, 7, 31, 32, 34, 35, 38, 68, 170, 432, 541 }) do
        f:write(('[%d] = %s,\n'):format(id, q(rm:GetString('buffs.names', id))));
        local ic = rm:GetStatusIconByIndex(id);
        if (ic and ic.ImageSize and ic.ImageSize > 0) then
            local g = io.open(OUT .. '/status_' .. id .. '.bmp', 'wb'); g:write(ic.Bitmap); g:close();
        end
    end
    f:write('},\nitems = {\n');
    for _, name in ipairs({ 'Hi-Potion', 'Hi-Ether', 'Echo Drops', 'Hi-Elixir', 'Sublime Sushi', 'Fire Crystal', 'Ice Crystal', 'Light Crystal',
        "Archmage's Coat +3", 'Wicce Petasos +3', 'Fotia Belt', 'Twilight Mail', 'Alexandrite', 'One Byne Bill', 'Remedy', 'Holy Water',
        'Instant Warp', 'Warp Ring', 'Rolanberry', 'Warp Cudgel', 'Marin Staff +1', 'Ammurapi Shield', 'Potion', 'Imperial Bronze Piece',
        'Ruby', 'Perdu Sword', 'Wicce Coat +3', 'Nyame Gauntlets', 'Agwu\'s Cap', 'Ether', 'Vile Elixir +1' }) do
        local it = rm:GetItemByName(name, 0);
        if (it) then
            local d = it.Description and it.Description[1] or '';
            f:write(('[%d] = { name = %s, type = %d, targets = %d, slots = %d, desc = %s },\n'):format(it.Id, q(it.Name[1]), it.Type or 0,
                it.Targets or 0, it.Slots or 0, q(d)));
            if (it.ImageSize and it.ImageSize > 0) then
                local g = io.open(OUT .. '/item_' .. it.Id .. '.bmp', 'wb'); g:write(it.Bitmap); g:close();
            end
        else
            f:write(('-- missing %s\n'):format(name));
        end
    end
    f:write('},\nki = {\n');
    for _, id in ipairs({ 2972, 3072, 3073, 3074, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 }) do
        f:write(('[%d] = %s,\n'):format(id, q(rm:GetString('keyitems.names', id))));
    end
    f:write('},\n}\n');
    f:close();
    print('resdump done');
end);
