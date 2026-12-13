--[[
  xi_ui_floaticons -- (floaticons, Onzozo 11 Dec: "can we generate icons for this stuff, like the floating text for gold,
  XP, limit points, anything that would become floating text?") ONE registry: every kind of line Full UI floats over
  the picture -> its painted icon (addons/fullui/art/fi_<pic>.png, 96 px, a painted object on clear, the family of
  the Items satchel). A kind nobody registered gets the generic icon (the bell), so a new kind never shows bare.

  Who asks, and with what kind:
    xi_ui_lootfloat   its entry kinds (obtain, pool, won, lost, key, gil, exp, limit, cp, ep, level, merit, jp, skill,
                      currency kinds, quest, roe ...): Fi.KIND maps them
    xi_ui_toast       tell, invite, treasure, info
    xi_ui_moments     defeat (and zone: the title keeps its ornament, no icon)
    xi_ui_expbar      the numbers popover: exp, limit, cp, ep
    the chat / combat stacks (xi_ui_log, hooked after the log lane merges): a combat part's kind (hit, hurt, miss,
                      kill, heal, chain, other, exp, drop) and Fi.classify(line) for a system row
  Off (Layout > Customize "Floating text icons", cfg.float_icons = false), Pictures off or safe mode: Fi.draw draws
  nothing and returns false; the caller lays out its text as before.

    local Fi = require('xi_ui_floaticons')
    Fi.icon(cat)                      -> pic name (never nil: the fallback's), texture ref or nil
    Fi.draw(dl, cat, x, y, size, o)   the icon in the square x, y, size; o = { a = 0..1, id = item id, status = id }
                                      (an item id: the game's own item icon first; a status id: the game's status icon)
                                      -> true when drawn
    Fi.inline(dl, cat, x, ty, fs, o)  the icon left of a line of text drawn at ty in fs pt, sized to the text and
                                      sitting on its baseline -> the advance (icon + gap; 0 when nothing drawn)
    Fi.classify(text, me)             -> a category for a game line (system / combat rows), its status name or nil
    Fi.on()                           the switch (and Pictures / safe mode)
--]]

local K = require('xi_ui_ios');

local Fi = {};
Fi.DIR = 'fullui/art/fi_';
Fi.FALLBACK = 'info';

-- category -> { pic, glyph (the line glyph a test / Pictures-off caller may use), tone (K.C key), label }
Fi.CAT = {
    -- gil and the points
    gil = { 'gil', 'coin', 'yellow', 'Gil gained' },
    gil_spent = { 'gil_spent', 'coin', 'label2', 'Gil spent' },
    exp = { 'exp', 'star', 'teal', 'Experience points' },
    limit = { 'limit', 'crown', 'purple', 'Limit points' },
    cp = { 'cp', 'trophy', 'blue', 'Capacity points' },
    ep = { 'ep', 'sparkle', 'pink', 'Exemplar points' },
    jp = { 'jp', 'trophy', 'blue', 'Job point' },
    merit = { 'merit', 'crown', 'purple', 'Merit point' },
    level_up = { 'level_up', 'chevron_u', 'yellow', 'Level up' },
    level_down = { 'level_down', 'chevron_d', 'red', 'Level down' },
    skill_up = { 'skill_up', 'chevron_u', 'green', 'Skill up' },
    -- items
    item = { 'item', 'bag', 'green', 'Item obtained' },
    item_lost = { 'item_lost', 'bag', 'red', 'Item lost or used' },
    key_item = { 'key_item', 'key', 'yellow', 'Key item' },
    pool = { 'pool', 'chest', 'orange', 'Treasure pool drop' },
    lot = { 'lot', 'chest', 'orange', 'Lot' },
    pass = { 'pass', 'hand', 'label2', 'Pass' },
    won = { 'won', 'crown', 'label2', 'Pool item won' },
    -- currencies
    sparks = { 'sparks', 'sparkle', 'orange', 'Sparks of eminence' },
    accolades = { 'accolades', 'star', 'yellow', 'Unity accolades' },
    conquest = { 'conquest', 'flag', 'red', 'Conquest points' },
    imperial = { 'imperial', 'globe', 'yellow', 'Imperial standing' },
    allied = { 'allied', 'envelope', 'blue', 'Allied notes' },
    currency = { 'currency', 'coin', 'label', 'Currency' },
    -- quests and records
    quest = { 'quest', 'book', 'orange', 'Quest accepted' },
    quest_done = { 'quest_done', 'check', 'green', 'Quest complete' },
    mission = { 'mission', 'flag', 'blue', 'Mission' },
    roe = { 'roe', 'pencil', 'teal', 'Records of Eminence progress' },
    roe_done = { 'roe_done', 'trophy', 'yellow', 'Records of Eminence complete' },
    -- status
    status_on = { 'status_on', 'chevron_u', 'teal', 'Status gained' },
    status_off = { 'status_off', 'chevron_d', 'label2', 'Status worn off' },
    -- the fight's beats and people
    skillchain = { 'skillchain', 'link', 'yellow', 'Skillchain' },
    burst = { 'burst', 'sparkle', 'purple', 'Magic burst' },
    defeat = { 'defeat', 'check', 'green', 'Defeated' },
    ko = { 'ko', 'xmark', 'red', 'You were KO\'d' },
    raise = { 'raise', 'sparkle', 'yellow', 'Raise offered' },
    party_join = { 'party_join', 'people', 'green', 'Joined the party' },
    party_leave = { 'party_leave', 'door', 'label2', 'Left the party' },
    tell = { 'tell', 'chat', 'purple', 'Tell received' },
    invite = { 'invite', 'envelope', 'green', 'Party invite' },
    info = { 'info', 'bell', 'orange', 'Notice' },
    -- compact combat glyphs
    hit = { 'hit', 'sword', 'label', 'Hit' },
    crit = { 'crit', 'bolt', 'orange', 'Critical hit' },
    miss = { 'miss', 'dot', 'label2', 'Miss' },
    guard = { 'guard', 'shield', 'blue', 'Parry, evade, block' },
    magic = { 'magic', 'sparkle', 'indigo', 'Magic damage' },
    heal = { 'heal', 'plus', 'green', 'Heal' },
    ws = { 'ws', 'swords', 'yellow', 'Weapon skill' },
};
-- the order of the contact sheet and the checks
Fi.ORDER = { 'gil', 'gil_spent', 'exp', 'limit', 'cp', 'ep', 'jp', 'merit', 'level_up', 'level_down', 'skill_up',
    'item', 'item_lost', 'key_item', 'pool', 'lot', 'pass', 'won', 'sparks', 'accolades', 'conquest', 'imperial',
    'allied', 'currency', 'quest', 'quest_done', 'mission', 'roe', 'roe_done', 'status_on', 'status_off', 'skillchain',
    'burst', 'defeat', 'ko', 'raise', 'party_join', 'party_leave', 'tell', 'invite', 'info', 'hit', 'crit', 'miss',
    'guard', 'magic', 'heal', 'ws' };

-- the emitters' own kinds -> a category (lootfloat entries, toasts, moments, the combat parts, the exp bar's modes)
Fi.KIND = {
    obtain = 'item', drop = 'item', temp = 'item', lost = 'item_lost', used = 'item_lost', key = 'key_item',
    treasure = 'pool', level = 'level_up', skill = 'skill_up',
    hurt = 'hit', kill = 'defeat', chain = 'skillchain', other = 'info', zone = 'info', engage = 'hit',
    parry = 'guard', evade = 'guard', block = 'guard', counter = 'guard', spell = 'magic', ma = 'magic', ja = 'info',
    unity = 'accolades', bayld = 'currency', notes = 'allied', standing = 'imperial',
};

function Fi.cat(kind)
    if (kind == nil) then return Fi.FALLBACK; end
    if (Fi.CAT[kind]) then return kind; end
    local k = Fi.KIND[kind];
    if (k and Fi.CAT[k]) then return k; end
    return Fi.FALLBACK;
end

-------------------------------------------------------------------------------- the switch and the pictures

local function cfg()
    local F = package.loaded['xi_ui_float'];
    return type(F) == 'table' and type(F.cfg) == 'table' and F or nil;
end
function Fi.on()
    if (Fi.force ~= nil) then return Fi.force; end
    local F = cfg();
    if (F == nil) then return true; end
    if (F.cfg.float_icons == false or F.cfg.no_art) then return false; end
    if (F.safe and F.safe()) then return false; end
    return true;
end

local art = nil;
local function Art()
    if (art == nil) then local ok, A = pcall(require, 'xi_ui_art'); art = (ok and type(A) == 'table' and A.png) and A or false; end
    return art or nil;
end
local function game()
    local ok, G = pcall(require, 'xi_ui_game');
    return ok and type(G) == 'table' and G or nil;
end

function Fi.icon(cat)
    local c = Fi.CAT[Fi.cat(cat)];
    local A = Art();
    local ref = nil;
    if (A) then local ok, r = pcall(A.png, Fi.DIR .. c[1]); ref = ok and r or nil; end
    if (ref == nil and c[1] ~= Fi.FALLBACK) then
        local f = Fi.CAT[Fi.FALLBACK];
        if (A) then local ok, r = pcall(A.png, Fi.DIR .. f[1]); ref = ok and r or nil; end
        return c[1], ref, true;
    end
    return c[1], ref;
end

local function white(a) return K.alpha(K.C.hi, 255 * math.max(0, math.min(1, a or 1))); end   -- (an image's tint: white in every theme)

-- the icon in the square (x, y, s). o.id: an item's own icon first; o.status: a status effect's own icon first
function Fi.draw(dl, cat, x, y, s, o)
    if (not Fi.on() or dl == nil) then return false; end
    o = o or {};
    local tint = white(o.a);
    local G = (o.id or o.status) and game() or nil;
    local own = nil;
    if (G and o.id and o.id > 0 and G.item_icon) then own = G.item_icon(o.id);
    elseif (G and o.status and G.status_icon) then own = G.status_icon(o.status); end
    if (own ~= nil) then
        if (K.image(dl, own, x, y, s, s, tint)) then return true; end
    end
    local _, ref = Fi.icon(cat);
    if (ref == nil) then return false; end
    local A = Art();
    local okd, drawn = pcall(A.image, dl, ref, x, y, s, s, 0, tint);
    return okd and drawn == true;
end

-- (the painted icons keep about 6% margin in their 96 px: drawn a little over the text's height so the object matches
-- the capitals) the icon's size for text of fs pt, and where it sits: its centre on the capitals' middle
Fi.SCALE = 1.3;
function Fi.size(fs) return math.floor(fs * Fi.SCALE + 0.5); end
function Fi.inline(dl, cat, x, ty, fs, o)
    local s = Fi.size(fs);
    local cy = ty + fs * 0.56;   -- (the capitals' middle in K.text's box: the baseline at about 0.8 fs, cap height 0.7 fs)
    if (Fi.draw(dl, cat, x, math.floor(cy - s * 0.5 + 0.5), s, o)) then return s + math.floor(fs * 0.3 + 0.5); end
    return 0;
end

-------------------------------------------------------------------------------- a game line's category

-- (GUESSes: FFXI's English, colour codes already out) the first rule that matches wins; nil: not a line we name
Fi.RULES = {
    { 'attains level %d+', 'level_up' }, { 'falls to level %d+', 'level_down' },
    { 'earns a merit point', 'merit' }, { 'earns a job point', 'jp' },
    { 'skill rises', 'skill_up' }, { 'skill reaches level', 'skill_up' },
    { 'experience points?', 'exp' }, { 'limit points?', 'limit' }, { 'capacity points?', 'cp' }, { 'exemplar points?', 'ep' },
    { 'sparks? of eminence', 'sparks' }, { 'unity accolades?', 'accolades' }, { 'conquest points?', 'conquest' },
    { 'imperial standing', 'imperial' }, { 'allied notes?', 'allied' },
    { 'bayld', 'currency' }, { 'cruor', 'currency' }, { 'beastman seals?', 'currency' }, { 'kindred', 'currency' },
    { 'zeni', 'currency' }, { 'gallimaufry', 'currency' }, { 'hallmarks?', 'currency' }, { 'escha silt', 'currency' },
    { 'escha beads?', 'currency' }, { 'mog segments?', 'currency' }, { 'gallantry', 'currency' },
    { '^records of eminence.*complete', 'roe_done' }, { 'objective complete', 'roe_done' }, { '^records of eminence', 'roe' },
    { '^quest accepted', 'quest' }, { '^quest completed?', 'quest_done' }, { 'quest .*complete', 'quest_done' },
    { '^mission', 'mission' }, { 'mission .*complete', 'mission' },
    { 'obtained key item', 'key_item' },
    { '[%d,]+ gil', 'gil' },
    { 'you were defeated', 'ko' }, { ' was defeated by the ', 'ko' }, { 'falls to the ground', 'ko' }, { 'is ko\'d', 'ko' },
    { 'raise', 'raise' }, { 'tractor', 'raise' },
    { 'joins? the party', 'party_join' }, { 'joined the party', 'party_join' }, { 'left the party', 'party_leave' },
    { 'leaves the party', 'party_leave' }, { 'has left the party', 'party_leave' },
    { 'invites you', 'invite' },
    { 'gains the effect of', 'status_on' }, { 'receives the effect of', 'status_on' },
    { 'effect wears off', 'status_off' }, { 'is no longer ', 'status_off' },
    { 'magic burst', 'burst' }, { 'skillchain', 'skillchain' },
    { 'critical hit', 'crit' }, { 'scores a critical', 'crit' },
    { 'parries', 'guard' }, { 'evades', 'guard' }, { 'blocks', 'guard' }, { 'anticipates', 'guard' }, { 'counters', 'guard' },
    { 'misses', 'miss' }, { '%f[%a]miss%f[%A]', 'miss' },
    { 'uses .* takes [%d,]+ points? of damage', 'ws' },
    { 'recovers [%d,]+ hp', 'heal' }, { 'recovers [%d,]+ mp', 'heal' }, { 'is healed', 'heal' },
    { 'defeats ', 'defeat' }, { 'was defeated', 'defeat' },
    { 'casts .* takes', 'magic' }, { 'magic damage', 'magic' },
    { 'hits? .* for [%d,]+', 'hit' }, { 'takes [%d,]+ points? of damage', 'hit' },
    { 'was lost', 'item_lost' }, { '\'s lot for ', 'lot' }, { '%f[%a]lots? on ', 'lot' }, { 'passes on ', 'pass' }, { 'passes', 'pass' },
    { 'obtains? ', 'item' }, { 'you find ', 'item' }, { 'obtained', 'item' },
};
function Fi.classify(text, me)
    if (type(text) ~= 'string' or text == '') then return nil; end
    local t = text:lower();
    if (type(me) == 'string' and me ~= '' and text:sub(1, #me + 1) == me .. ' '
        and (t:find(' was defeated', 1, true) or t:find(' falls to the ground', 1, true))) then return 'ko'; end
    for _, r in ipairs(Fi.RULES) do
        if (t:find(r[1])) then
            if (r[2] == 'status_on' or r[2] == 'status_off') then
                local nm = text:match('effect of (.-)[%.!]?$') or text:match('^(.-) effect wears off') or text:match('[Tt]he (.-) effect wears off');
                return r[2], nm;
            end
            return r[2];
        end
    end
    return nil;
end

-- a status effect's id from its name (xi_buff_names, once): Fi.draw's o.status, for the game's own icon
local by_name = nil;
function Fi.status_id(name)
    if (type(name) ~= 'string') then return nil; end
    if (by_name == nil) then
        by_name = {};
        local ok, B = pcall(require, 'xi_buff_names');
        if (ok and type(B) == 'table' and B.name) then
            for id = 0, 640 do local okN, n = pcall(B.name, id); if (okN and type(n) == 'string' and by_name[n:lower()] == nil) then by_name[n:lower()] = id; end end
        end
    end
    return by_name[name:lower():gsub('^the ', '')];
end

return Fi;
