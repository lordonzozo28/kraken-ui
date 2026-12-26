--[[
  xi_ui_actions -- Full UI's own Magic and Abilities pages (addons/libs/xi_ui_actions.lua), built from data
  (round 9 step B), in place of the game's magic / ability lists:
    Magic      the spells the player knows and can cast now (main job or subjob level), grouped by kind
               (White, Black, Songs, Ninjutsu, Summoning, Blue, Geomancy, Trusts): MP cost, recast left.
    Abilities  segments: Abilities (job abilities), Weapon Skills (the weapon in hand's, lit at 1000 TP),
               Pet (pet commands); recast left / TP cost.
  A tap runs the game's own command (/ma "Fire" <t>, /ja "Provoke" <t>, /ws "Savage Blade" <t>, /pet ...), so
  the game itself targets (its own sub-target cursor for <stpc>) and sends. Nothing here builds a packet.
  Data: Ashita's resource manager (spells, abilities) and player (HasSpell, HasAbility, HasWeaponSkill,
  HasPetCommand, job levels) and recast (timers) - all read, never written.

    local A = require('xi_ui_actions')
    A.Magic.draw(ctx, w, h); A.Abilities.draw(ctx, w, h)
--]]

local imgui = require('imgui');
local K = require('xi_ui_ios');
local G = require('xi_ui_game');

local A = {};

local function mm() return AshitaCore and AshitaCore:GetMemoryManager() or nil; end
local function rm() return AshitaCore and AshitaCore:GetResourceManager() or nil; end
local function pc(f, ...) local ok, r = pcall(f, ...); if (ok) then return r; end return nil; end
local function name_of(r) local n = r and r.Name and (r.Name[1] or r.Name[0]) or nil; return n and require('xi_text').game(n) or nil; end   -- (r17m) UTF-8

-- spells' kinds (the resource's Type), in the game's order
local KINDS = {
    { id = 1, label = 'White' }, { id = 2, label = 'Black' }, { id = 5, label = 'Songs' }, { id = 4, label = 'Ninjutsu' },
    { id = 3, label = 'Summoning' }, { id = 6, label = 'Blue' }, { id = 7, label = 'Geomancy' }, { id = 8, label = 'Trusts' },
};
A.KINDS = KINDS;

-- the target a command takes from the resource's Targets bits (1 self, 2 player, 4 party, 8 ally, 16 npc,
-- 32 enemy): an enemy's <t>; yourself alone <me>; else the game's own sub-target cursor among players
-- (review) an enemy's only: the enemy bit with neither yourself (1) nor the party (4). A Cure carries the enemy bit
-- too in the game's table (it hurts undead); it is still a spell for a player, and goes to whom "Cast on" says.
function A.enemy_only(bits)
    bits = tonumber(bits) or 0;
    return bit.band(bits, 32) ~= 0 and bit.band(bits, 5) == 0;
end
function A.target_of(bits)
    bits = tonumber(bits) or 0;
    if (A.enemy_only(bits)) then return '<t>'; end
    if (bits == 0 or bits == 1) then return '<me>'; end
    return '<stpc>';
end

local function jobs()
    local p = pc(function () return mm():GetPlayer(); end);
    if (p == nil) then return 0, 0, 0, 0; end
    return tonumber(pc(p.GetMainJob, p)) or 0, tonumber(pc(p.GetMainJobLevel, p)) or 0,
        tonumber(pc(p.GetSubJob, p)) or 0, tonumber(pc(p.GetSubJobLevel, p)) or 0;
end

-------------------------------------------------------------------------------- spells

-- (r17f1) a level over 99 in the spell resource is a job-point gift on that job (100 Fire VI .. Water VI, Utsusemi: San,
-- Reraise IV; 550 Aspir III; 1200 Death): the main job at 99 with that many job points spent. Onzozo's BLM 99 lost every
-- tier VI from the band (100 <= 99 failed). The spent count reads 0 until the game holds it: knowing the spell is then
-- enough (HasSpell is the gate; the server taught it).
local function reaches(need, lvl, jp)
    need = tonumber(need) or -1;
    if (need == -1) then return false; end
    if (need <= 99) then return need <= lvl; end
    return lvl >= 99 and (jp == nil or jp <= 0 or jp >= need);
end
A.reaches = reaches;

local spell_cache, spell_at, spell_key = nil, -100, nil;
-- { [kind id] = { { id, name, mp, targets, lvl } ... } }: learned, and the main job or subjob reaches it
function A.spells()
    local now = G.now();
    local mj, ml, sj, sl = jobs();
    local key = mj .. ':' .. ml .. ':' .. sj .. ':' .. sl;
    if (spell_cache ~= nil and key == spell_key and now - spell_at < 5) then return spell_cache; end
    local out = {};
    local p, r = pc(function () return mm():GetPlayer(); end), rm();
    if (p ~= nil and r ~= nil) then
        local jp = tonumber(pc(p.GetJobPointsSpent, p, mj));
        for id = 1, 1023 do
            if (pc(p.HasSpell, p, id)) then
                local s = pc(r.GetSpellById, r, id);
                local nm = name_of(s);
                if (s ~= nil and nm ~= nil and nm ~= '') then
                    local lv = s.LevelRequired or {};
                    local need_m, need_s = lv[mj + 1] or -1, lv[sj + 1] or -1;
                    local ok_m = reaches(need_m, ml, jp);
                    local ok = ok_m or reaches(need_s, sl, nil);
                    -- (Trusts have no job levels: known is enough)
                    if (s.Type == 8) then ok = true; end
                    if (ok) then
                        local t = out[s.Type] or {};
                        out[s.Type] = t;
                        t[#t + 1] = { id = id, name = nm, mp = s.ManaCost or 0, targets = s.Targets or 0, element = tonumber(s.Element), type = s.Type,
                            index = s.Index or id, lvl = ok_m and math.min(need_m, 99) or need_s };
                    end
                end
            end
        end
        for _, t in pairs(out) do table.sort(t, function (a, b) return a.index < b.index; end); end
    end
    spell_cache, spell_at, spell_key = out, now, key;
    return out;
end

function A.flush() spell_cache = nil; end   -- (1211d polish) the next A.spells() reads again (the previews' stand-in spells)

function A.spell_recast(id)
    local t = pc(function () return mm():GetRecast():GetSpellTimer(id); end) or 0;
    return (t > 0) and math.ceil(t / 60) or 0;
end

-------------------------------------------------------------------------------- abilities

-- (r17f1) the pet commands only for a job that has a pet (Onzozo, on MNK: "Every job shows the pets, which doesn't make
-- sense"): the game's pet-command bits (HasPetCommand) read set on any job, so the Pet group / segment showed on all of
-- them. Kept for BST SMN PUP DRG GEO as main, BST SMN PUP GEO as the subjob (no wyvern for /DRG; xi_ui_petbar's SUB_OK),
-- or whenever a pet is out.
local PET_MAIN = { [9] = true, [14] = true, [15] = true, [18] = true, [21] = true };
local PET_SUB = { [9] = true, [15] = true, [18] = true, [21] = true };
local function pet_out()
    local P = package.loaded['xi_ui_petbar'];
    return type(P) == 'table' and type(P.pet) == 'function' and pc(P.pet) ~= nil;
end
function A.pet_job(mj, sj) return PET_MAIN[mj] == true or PET_SUB[sj] == true; end

local abil_cache, abil_at, abil_key = nil, -100, nil;
-- { ja = {...}, ws = {...}, pet = {...} } each { id, name, tp, targets, timer }
function A.abilities()
    local now = G.now();
    local mj, ml, sj, sl = jobs();
    local pets = A.pet_job(mj, sj) or pet_out();
    local key = mj .. ':' .. ml .. ':' .. sj .. ':' .. sl .. ':' .. tostring(pets);
    if (abil_cache ~= nil and key == abil_key and now - abil_at < 3) then return abil_cache; end
    local out = { ja = {}, ws = {}, pet = {} };
    local p, r = pc(function () return mm():GetPlayer(); end), rm();
    if (p ~= nil and r ~= nil) then
        for id = 0, 0x7FF do
            local list;
            if (id < 0x200) then
                if (pc(p.HasWeaponSkill, p, id)) then list = out.ws; end
            elseif (id < 0x600) then
                if (pc(p.HasAbility, p, id)) then list = out.ja; end
            elseif (id >= 0x700) then
                if (pets and pc(p.HasPetCommand, p, id)) then list = out.pet; end
            end
            if (list ~= nil) then
                local a = pc(r.GetAbilityById, r, id);
                local nm = name_of(a);
                if (a ~= nil and nm ~= nil and nm ~= '') then
                    list[#list + 1] = { id = id, name = nm, tp = a.TPCost or 0, mp = a.ManaCost or 0,
                        targets = a.Targets or 0, timer = a.RecastTimerId or -1 };
                end
            end
        end
        table.sort(out.ws, function (a, b) return a.name < b.name; end);
    end
    abil_cache, abil_at, abil_key = out, now, key;
    return out;
end

-- (r17f1) drop both lists (the preview's job changes within one cache window)
function A.forget() spell_cache, abil_cache = nil, nil; end

-- seconds left on an ability's recast timer (the game's 31 slots)
-- (hot-heat) the 31 slots read once a frame into timer -> seconds (each icon on the board read all 64 values before);
-- between frames (G.frame_begin .. G.frame_end) read afresh on every call, as before
local rc_frame, rc_map = nil, nil;
local function recast_map()
    local f = G.frame_id and G.frame_id() or nil;
    if (f ~= nil and rc_frame == f and rc_map ~= nil) then return rc_map; end
    local map = {};
    local rc = pc(function () return mm():GetRecast(); end);
    if (rc ~= nil) then
        for i = 0, 31 do
            local id, t = pc(rc.GetAbilityTimerId, rc, i), pc(rc.GetAbilityTimer, rc, i);
            if (id ~= nil and t ~= nil and t > 0 and (id ~= 0 or i == 0) and map[id] == nil) then map[id] = math.ceil(t / 60); end
        end
    end
    rc_frame, rc_map = f, (f ~= nil) and map or nil;
    return map;
end
function A.ability_recast(timer)
    if (timer == nil or timer < 0) then return 0; end
    return recast_map()[timer] or 0;
end

-------------------------------------------------------------------------------- the pages

local function secs(s) if (s <= 0) then return nil; end return (s >= 60) and ('%d:%02d'):format(math.floor(s / 60), s % 60) or (s .. 's'); end

-- the commands, as the game types them (quotes for names with spaces)
-- (the base, Onzozo: "I struggled with spells that targeted me like cure") a spell a player can take goes to whom the
-- page's "Cast on" row says: yourself (the default), a party member by name, or the target; never the game's
-- sub-target cursor, which a finger cannot steer. who: 'me' | 't' | a name; nil: the target when it is a player, else yourself
-- (review) ONE place decides whom a command goes to, for spells, abilities, weapon skills and pet commands:
-- A.enemy_token()      an enemy's action: <t>; but <bt> (the monster you are fighting) when you are engaged and the
--                      cursor sits on something that is not a monster (a party row tapped to watch someone's HP)
-- A.player_token(who)  a player's action: 'me' -> <me>; 't' -> <t>; a party member's name -> their party slot
--                      (<p1>..<p5>: a name with a space or an apostrophe never reaches the command line; a member in
--                      another zone -> <me>); nil (no "Cast on" there: the tray, a typed row) -> the cursor when it is
--                      on a player or on a party member (a trust is one), else yourself
function A.enemy_token()
    local idx = G.target and G.target() or 0;
    if (type(idx) ~= 'number' or idx <= 0) then return '<t>'; end
    local e = G.entity and G.entity(idx) or nil;
    if (e and e.kind ~= 'mob' and G.my_status and G.my_status() == 1) then return '<bt>'; end
    return '<t>';
end
function A.player_token(who)
    if (who == 'me') then return '<me>'; end
    if (who == 't') then return '<t>'; end
    local party = G.party and G.party() or {};
    if (who == nil) then
        local tidx, sid = 0, 0;
        if (G.target) then tidx, sid = G.target(); end
        if (type(tidx) ~= 'number' or tidx <= 0) then return '<me>'; end
        if (tidx >= 0x400 and tidx < 0x700) then return '<t>'; end
        for i, m in ipairs(party) do if (i > 1 and ((m.tidx or 0) == tidx or (sid ~= 0 and m.sid == sid))) then return '<t>'; end end
        return '<me>';
    end
    for i, m in ipairs(party) do
        if (i > 1 and m.name == who) then
            if (m.away) then return '<me>'; end
            return G.slot_token(m.slot or (i - 1));
        end
    end
    return '<me>';   -- (no longer in the party)
end
local function token(bits, who)
    local tg = A.target_of(bits);
    if (tg == '<stpc>') then return A.player_token(who); end
    if (tg == '<t>') then return A.enemy_token(); end
    return tg;
end
function A.cast_cmd(sp, who) return ('/ma "%s" %s'):format(sp.name, token(sp.targets, who)); end
function A.ja_cmd(a, who) return ('/ja "%s" %s'):format(a.name, token(a.targets, who)); end
function A.ws_cmd(a) return ('/ws "%s" %s'):format(a.name, token(a.targets)); end
function A.pet_cmd(a) return ('/pet "%s" %s'):format(a.name, token(a.targets)); end

-- (actions, K4) ONE rule for a finger picking a target, for every place that picks one (the chips beside the plate,
-- the follow chips over heads, the Targets page, the plate's swipe, the fight capsule's Attack); xi_ui_float's
-- F.pick_target and F.target_act are its callers there. t = { idx, kind?, claim? }; o.attack: the tap asked for the
-- fight (the capsule's Attack, a tap on the chip already targeted); o.send: how a command goes (G.cmd).
--   a player, an NPC, a pet: the cursor moves, nothing is sent
--   a monster, idle: the cursor moves; /attack only when the tap asked for it (o.attack)
--   a monster, engaged, the one you fight: nothing at all (/attack on it is the game's toggle: it would disengage)
--   a monster, engaged, another: the cursor moves and auto-attack follows it (A.ATTACK at the new cursor)
--   engaged but the monster you fight not readable (0), or another party's claim: the cursor only (never risk the
--   toggle; never pull someone else's claim)
-- Returns what it did: 'none' | 'cursor' | 'attack' | 'switch' | 'same' | 'unsure' | 'claimed'.
-- (phone check: /attack <t> while engaged on another monster switches, it does not disengage)
A.ATTACK = '/attack <t>';
function A.pick_target(t, o)
    o = o or {};
    local idx = t and tonumber(t.idx) or 0;
    if (idx <= 0) then return 'none'; end
    local e = (t.kind ~= nil) and t or (G.entity and G.entity(idx)) or {};
    local kind, claim = e.kind or t.kind, t.claim or e.claim;
    local cur = G.target and G.target() or 0;
    if (cur ~= idx) then G.set_target(idx); end
    if (kind ~= 'mob') then return 'cursor'; end
    local send = o.send or G.cmd;
    local engaged = G.my_status and G.my_status() == 1;
    if (not engaged) then
        if (o.attack) then return A.ask_attack(idx, send, cur ~= idx); end
        return 'cursor';
    end
    local bt = G.battle_target and G.battle_target() or 0;
    if (bt == idx) then return 'same'; end
    if (bt <= 0) then return 'unsure'; end
    if (claim == 'other') then return 'claimed'; end
    send(A.ATTACK);
    return 'switch';
end

-- (r17r3, Onzozo: "i had to press the current form three times") the phone's log of that fight: three taps on Attack,
-- each sent /attack <t>; the first went out in the same frame the target was set (the game had not taken it: <t> was
-- nobody), and the engage itself waits for the server, so nothing showed for a second and the taps were repeated.
-- Now: /attack <t> only once the game's target IS that monster (up to 0.6 s after setting it), one ask at a time
-- (a second tap while it is pending is not sent again: a second /attack can turn the attack off), and A.attack_state
-- says what happened for the button (pending, engaged, failed + why), logged.
A.ATTACK_WAIT, A.ENGAGE_WAIT = 0.6, 3.0;
A.attack = nil;   -- { idx, at, sent_at, send, state = 'wait' | 'sent' | 'engaged' | 'failed', why }
local function now() return (G.now and G.now()) or os.clock(); end
function A.ask_attack(idx, send, just_set)
    local p = A.attack;
    if (p and p.idx == idx and (p.state == 'wait' or p.state == 'sent') and now() - p.at < A.ENGAGE_WAIT) then
        if (A.flog) then pcall(A.flog, 'attack: already asked ' .. string.format('%.1f', now() - p.at) .. ' s ago (not sent again)'); end
        return 'pending';
    end
    A.attack = { idx = idx, at = now(), send = send, state = 'wait' };
    A.attack_tick();
    return 'attack';
end
-- each frame (xi_ui_float): send when the target took, give up when it did not, watch for the engage
function A.attack_tick()
    local p = A.attack;
    if (p == nil) then return; end
    local t = now();
    local cur = G.target and G.target() or 0;
    if (p.state == 'wait') then
        if (cur == p.idx) then
            p.state, p.sent_at = 'sent', t;
            p.send(A.ATTACK);
            if (A.flog) then pcall(A.flog, ('attack: sent (the target took after %.2f s)'):format(t - p.at)); end
        elseif (t - p.at > A.ATTACK_WAIT) then
            G.set_target(p.idx);   -- (once more, the same path; never an /attack at a target that is not this one)
            if (G.target and G.target() == p.idx) then p.state, p.sent_at = 'sent', t; p.send(A.ATTACK);
                if (A.flog) then pcall(A.flog, 'attack: sent after setting the target again'); end
            else p.state, p.why, p.done_at = 'failed', 'cannot target it', t;
                if (A.flog) then pcall(A.flog, ('attack: not sent, the game did not take the target (%s after %.1f s)'):format(tostring(cur), t - p.at)); end
            end
        end
    elseif (p.state == 'sent') then
        if (G.my_status and G.my_status() == 1) then
            p.state, p.done_at = 'engaged', t;
            if (A.flog) then pcall(A.flog, ('attack: engaged %.2f s after it was sent'):format(t - (p.sent_at or p.at))); end
        elseif (t - (p.sent_at or p.at) > A.ENGAGE_WAIT) then
            p.state, p.why, p.done_at = 'failed', 'no engage', t;
            if (A.flog) then pcall(A.flog, ('attack: sent, not engaged after %.1f s (target %s)'):format(A.ENGAGE_WAIT, tostring(cur))); end
        end
    elseif (t - (p.done_at or t) > 1.2) then A.attack = nil; end
end
function A.attack_state(idx)
    local p = A.attack;
    if (p == nil or (idx and p.idx ~= idx)) then return nil; end
    return p.state, p.why, now() - p.at;
end

local function chips_row(dl, id, x, y, w, items, sel)
    local z = K.zone(id, x, y, w, 40);
    return K.chips(dl, z, K.scroll(id), x + K.T.margin, y + 4, w - K.T.margin * 2, 32, items, sel);
end

-------------------------------------------------------------------------------- (actions, K6) "Cast on", one component
-- The row of chips that says whom a player's action goes to: Magic, Abilities and Travel's Warp II draw this one
-- row. It offers only whom the action can reach (bits: the resource's Targets; nil: any player's action):
--   Me            when it takes yourself (1), unless o.others (Warp II: somebody else)
--   each member   in this zone, when it takes a player (2, 4, 8); sent by party slot (<p1>..<p5>, A.player_token);
--                 never one in another zone; o.no_trust leaves trusts out
--   the cursor's  player outside the party, when it takes a player (2): sent at <t>
-- Each page keeps its own choice (key); a choice that is no longer offered falls back to the first chip.
local CastOn = { sel = {} };
A.CastOn = CastOn;
function CastOn.items(ctx, bits, o)
    o = o or {};
    local any = bits == nil;
    bits = tonumber(bits) or 0;
    local items = {};
    if ((any or bit.band(bits, 1) ~= 0) and not o.others) then items[#items + 1] = { label = 'Me', who = 'me' }; end
    local party = (ctx and ctx.party) or (G.party and G.party()) or {};
    local named = {};
    if (any or bit.band(bits, 14) ~= 0) then
        for i, m in ipairs(party) do
            if (i > 1 and m.name and m.name ~= '' and not m.away and not (o.no_trust and m.trust)) then
                items[#items + 1] = { label = m.name, who = m.name };
                named[m.name] = true;
            end
        end
    end
    if (any or bit.band(bits, 2) ~= 0) then
        local tidx = G.target and G.target() or 0;
        local e = (type(tidx) == 'number' and tidx > 0 and G.entity) and G.entity(tidx) or nil;
        if (e and e.kind == 'pc' and e.name and not named[e.name]) then items[#items + 1] = { label = e.name, who = 't' }; end
    end
    return items;
end
-- the page's choice among what is offered now: who ('me' | 't' | a member's name), or nil when nobody can be offered
function CastOn.who(ctx, key, bits, o)
    local items = CastOn.items(ctx, bits, o);
    local want = CastOn.sel[key];
    for i, it in ipairs(items) do if (it.who == want) then return it.who, items, i; end end
    if (#items == 0) then return nil, items, 0; end
    return items[1].who, items, 1;
end
-- draws the row at x, y (44 tall): "Cast on" and the chips; with nobody to offer, o.none in its place (one line).
-- Returns who (nil: nobody) and the row's height.
function CastOn.draw(dl, ctx, key, x, y, w, bits, o)
    o = o or {};
    local C = K.C;
    local who, items, sel = CastOn.who(ctx, key, bits, o);
    local label = o.label or 'Cast on';
    K.text(dl, x + K.T.margin, K.vc(y + 4, 32, 12), 12, C.label2, label);
    local lw = K.tw(label, 12) + 8;
    if (#items == 0) then
        K.text(dl, x + K.T.margin + lw, K.vc(y + 4, 32, 13), 13, C.label3, K.fit(o.none or 'Nobody to cast on', 13, w - lw - K.T.margin * 2));
        CastOn.rect = { x, y, w, 44, key = key, none = true };
        return nil, 44;
    end
    local z = K.zone('##fu_caston_' .. key, x + lw, y, w - lw, 40);
    local t = K.chips(dl, z, K.scroll('##fu_caston_' .. key), x + lw + K.T.margin, y + 4, w - lw - K.T.margin * 2, 32, items, sel);
    if (t and items[t]) then CastOn.sel[key] = items[t].who; who = items[t].who; K.haptic('light'); end
    CastOn.rect = { x, y, w, 44, key = key, items = items, sel = sel };
    return who, 44;
end
-- whether who can take an action with these bits (a command is never sent at somebody it cannot reach)
function A.who_fits(who, bits, o)
    if (who == nil) then return false; end
    for _, it in ipairs(CastOn.items(nil, bits, o)) do if (it.who == who) then return true; end end
    return false;
end

local function run(ctx, cmd)
    local Fl = package.loaded['xi_ui_float'];
    if (cmd == '/attack off' and Fl and Fl.disengage) then Fl.disengage('actions'); if (ctx and ctx.pop_close) then ctx.pop_close(); end return; end   -- (r17q: one per second)
    K.haptic('medium');
    G.cmd(cmd);
    if (A.flog) then A.flog('ran ' .. cmd); end
    if (ctx and ctx.pop_close) then ctx.pop_close(); end
end

local Magic = { kind = nil, open = nil, cast = nil };
A.Magic = Magic;

local okArt, Art = pcall(require, 'xi_ui_art');
if (not okArt) then Art = nil; end
local okSF, SF = pcall(require, 'xi_ui_spellfav');   -- (pg-macro) the player's starred spells, per job
if (not okSF or type(SF) ~= 'table') then SF = nil; end
local okW, WSD = pcall(require, 'xi_ws');   -- (round 11) weapon skills' skillchain properties (the phone's data)
if (not okW or type(WSD) ~= 'table') then WSD = nil; end

-- the game's element ids (the spell resource's Element): its name
local EL_NAME = { [0] = 'Fire', [1] = 'Ice', [2] = 'Wind', [3] = 'Earth', [4] = 'Thunder', [5] = 'Water', [6] = 'Light', [7] = 'Dark' };
local EL_ORDER = { 'Fire', 'Ice', 'Wind', 'Earth', 'Thunder', 'Water', 'Light', 'Dark', 'Other' };
local EL_HEAD = { Light = 'Light · Healing', Dark = 'Dark', Other = 'Other' };
local function element_of(sp)
    return EL_NAME[sp.element or -1] or (Art and Art.element(sp.name)) or 'Other';
end
-- a spell's family and tier: 'Fire VI' -> 'Fire', 6; 'Utsusemi: Ni' -> 'Utsusemi', 2
local ROMAN = { I = 1, II = 2, III = 3, IV = 4, V = 5, VI = 6, VII = 7 };
local NIN = { Ichi = 1, Ni = 2, San = 3 };
function A.family(name)
    local b, t = name:match('^(.-)%s+([IV]+)$');
    if (b and ROMAN[t]) then return b, ROMAN[t]; end
    local h, w = name:match('^(.-):%s*(%a+)$');
    if (h and NIN[w]) then return h, NIN[w]; end
    return name, 1;
end
-- (the base, Onzozo: "filtering on white magic I had to scroll a while to get to cure ... ease of access and strategy")
-- a family's purpose, by what a player reaches for: Heal first, then Buff, Debuff, Nuke, Travel
local PURPOSE_ORDER = { 'Recent', 'Heal', 'Buff', 'Debuff', 'Nuke', 'Travel', 'Other' };
local HEAL = { 'Cure', 'Cura', 'Curaga', 'Raise', 'Reraise', 'Arise', 'Regen', 'Poisona', 'Paralyna', 'Blindna', 'Silena', 'Stona', 'Viruna', 'Cursna',
    'Erase', 'Esuna', 'Sacrifice', 'Full Cure', 'Wild Carrot', 'Magic Fruit', 'Pollen', 'Healing Breeze', 'White Wind', 'Plenilune Embrace' };
local TRAVEL = { 'Warp', 'Escape', 'Retrace', 'Tractor' };
local DEBUFF = { 'Dia', 'Diaga', 'Bio', 'Paralyze', 'Slow', 'Silence', 'Blind', 'Poison', 'Poisonga', 'Gravity', 'Bind', 'Sleep', 'Sleepga', 'Dispel', 'Dispelga',
    'Addle', 'Distract', 'Frazzle', 'Break', 'Breakga', 'Stun', 'Repose', 'Flash', 'Drain', 'Aspir', 'Burn', 'Frost', 'Choke', 'Rasp', 'Shock', 'Drown',
    'Inundation', 'Absorb', 'Curse', 'Virus', 'Dread Spikes', 'Impact', 'Kaustra' };
local function set_of(t) local o = {}; for _, n in ipairs(t) do o[n] = true; end return o; end
HEAL, TRAVEL, DEBUFF = set_of(HEAL), set_of(TRAVEL), set_of(DEBUFF);
function A.purpose(fam, bits)
    if (HEAL[fam]) then return 'Heal'; end
    if (TRAVEL[fam] or fam:find('^Teleport') or fam:find('^Recall')) then return 'Travel'; end
    bits = tonumber(bits) or 0;
    if (A.enemy_only(bits)) then
        if (DEBUFF[fam] or fam:find('^Absorb') or fam:find('Requiem') or fam:find('Elegy') or fam:find('Lullaby') or fam:find('Threnody')) then return 'Debuff'; end
        return 'Nuke';
    end
    return 'Buff';
end
Magic.recent = {};   -- the families cast last, newest first (this session)
-- (actions, K6) "Cast on" is A.CastOn (key 'magic'): 'me' | 't' | a party member's name

local TARGET_WORD = function (bits)
    bits = tonumber(bits) or 0;
    if (A.enemy_only(bits)) then return 'Enemy'; end
    if (bits == 0 or bits == 1) then return 'Self'; end
    if (bit.band(bits, 4) ~= 0) then return 'Party'; end
    return 'Ally';
end

-- the trailing part of an action row: its cost and a recast ring (or a TP ring), right-aligned in w
local function trailing(dl, x, y, w, h, cost, cost_col, cd, frac, ring_col)
    local C = K.C;
    local rr = 13;
    local cx, cy = x + w - rr - 2, y + h * 0.5;
    if (cd and cd > 0) then
        K.ring(dl, cx, cy, rr, frac or 1, C.orange, 3);
        local t = (cd >= 60) and (math.floor(cd / 60) .. 'm') or tostring(cd);
        K.text_c(dl, cx - rr, K.vc(cy - 6, 12, 11), 2 * rr, 11, C.orange, t, 'semibold');
    elseif (ring_col and (frac or 0) < 1) then   -- (a weapon skill short of TP: how far along; ready: nothing, no noise)
        K.ring(dl, cx, cy, rr, frac or 0, ring_col, 3);
    else
        cx = x + w + 4;   -- (ready: the cost alone at the right)
        rr = 0;
    end
    if (cost and cost ~= '') then
        K.text_r(dl, cx - rr - 10, K.vc(y, h, 15), 15, cost_col or C.label2, cost, 'semibold');   -- (round 11)
    end
end

local recast_max = {};
local function frac_of(key, left)
    if (left <= 0) then recast_max[key] = nil; return 0; end
    recast_max[key] = math.max(recast_max[key] or 0, left);
    return left / recast_max[key];
end

-- (round 11) the Magic page: a kind's spells by element (section headers), each family one row (Fire, Fire II ..
-- Fire VI collapse): its picture, its name with the tier it would cast, a second line (element, whom it takes,
-- how many tiers), the MP and a recast ring at the right. A tap casts the highest tier ready now (MP, recast); a
-- long press opens the family's tiers as chips under it, a tap there casts that tier.
-- (1211d polish, Onzozo: every trust had the same picture) a trust's row: its portrait (trustsets' pictures by name, through
-- xi_ui_trusts), else its job's badge, else its role's picture
-- (curate) Customize's Trusts page as the game's (the Curated preset): no browse page, the Magic list has them
local function trusts_game() local okP, P = pcall(require, 'xi_ui_parts'); return okP and type(P) == 'table' and P.game_page and P.game_page('Trusts') == true; end
local function trust_pic(dl, x, y, s, row)
    local okT, Tr = pcall(require, 'xi_ui_trusts');
    if (not okT or type(Tr) ~= 'table' or Tr.tile == nil) then return false; end
    local ok, drawn = pcall(Tr.tile, dl, row.spell and row.spell.name or row.title, x, y, s, not row.ready);
    return ok and drawn or false;
end
A.trust_pic = trust_pic;

function Magic.rows(ctx)
    local C = K.C;
    local all = A.spells();
    local kinds = {};
    for _, k in ipairs(KINDS) do if (all[k.id] and #all[k.id] > 0) then kinds[#kinds + 1] = { id = k.id, label = k.label, count = #all[k.id] }; end end
    -- (pg-macro) the starred families of this job: a "Starred" chip first (the filter), every kind's starred spells
    local pool = nil;
    if (SF and #kinds > 0 and SF.count() > 0) then
        pool = {};
        for _, k in ipairs(KINDS) do for _, sp in ipairs(all[k.id] or {}) do if (SF.is((A.family(sp.name)))) then pool[#pool + 1] = sp; end end end
        if (#pool > 0) then table.insert(kinds, 1, { id = 'fav', label = 'Starred', count = SF.count() }); else pool = nil; end
    end
    if (Magic.kind == 'fav' and pool == nil) then Magic.kind = nil; end
    local sel = (pool and #kinds > 1) and 2 or 1;
    for i, k in ipairs(kinds) do if (k.id == Magic.kind) then sel = i; end end
    local mp = G.player().mp or 0;
    local k = kinds[sel];
    local fams, order = {}, {};
    for _, sp in ipairs((k and k.id == 'fav') and pool or (k and all[k.id]) or {}) do
        local fam, tier = A.family(sp.name);
        if (sp.type == 8) then fam, tier = sp.name, 1; end   -- (1211d polish) a trust is its own: Shantotto and Shantotto II are two trusts, never two tiers
        local f = fams[fam];
        if (f == nil) then f = { name = fam, tiers = {}, el = element_of(sp) }; fams[fam] = f; order[#order + 1] = f; end
        sp.tier = tier;
        local cd = A.spell_recast(sp.id);
        sp.cd, sp.short = cd, sp.mp > mp;
        f.tiers[#f.tiers + 1] = sp;
    end
    local by_el = {};
    for _, f in ipairs(order) do
        table.sort(f.tiers, function (a, b) return a.tier < b.tier; end);
        -- the one a tap casts: the highest ready now; none ready: the highest (dimmed, the reason in its line)
        local best;
        for i = #f.tiers, 1, -1 do local t = f.tiers[i]; if (t.cd <= 0 and not t.short) then best = t; break; end end
        f.ready = best ~= nil;
        f.best = best or f.tiers[#f.tiers];
        f.purpose = A.purpose(f.name, f.best.targets);
        local list = by_el[f.purpose] or {};
        by_el[f.purpose] = list;
        local sp = f.best;
        local open = Magic.open == f.name;
        local sub = {};
        if (f.el ~= 'Other') then sub[1] = f.el; end
        sub[#sub + 1] = TARGET_WORD(sp.targets);
        if (#f.tiers > 1) then sub[#sub + 1] = #f.tiers .. ' tiers'; end
        if (not f.ready) then sub = { sp.cd > 0 and ('Recast ' .. secs(sp.cd)) or 'Not enough MP' }; end
        list[#list + 1] = { key = f.name, title = sp.name, sub = table.concat(sub, ' · '), fam = f, spell = sp,
            art = { 'ma', sp.name, dim = not f.ready }, isz = 36, h = open and 108 or 60, ready = f.ready, fav = SF and SF.is(f.name) or false,
            pic = (sp.type == 8) and trust_pic or nil };   -- (1211d polish) a trust: its own portrait, never the one shared spell picture
    end
    -- the families cast last, again at the top (their rows as they are below)
    if (#order > 6) then
        local rec = {};
        for _, name in ipairs(Magic.recent) do
            for _, list in pairs(by_el) do for _, row in ipairs(list) do
                if (row.key == name and #rec < 4) then local c = {}; for k_, v in pairs(row) do c[k_] = v; end c.key = 'recent:' .. name; rec[#rec + 1] = c; end
            end end
        end
        if (#rec > 0) then by_el.Recent = rec; end
    end
    local secs_ = {};
    for _, el in ipairs(PURPOSE_ORDER) do
        if (by_el[el]) then secs_[#secs_ + 1] = { header = (#order > 6) and el or nil, rows = by_el[el] }; end
    end
    if (#secs_ == 1) then secs_[1].header = nil; end
    -- (curate 2, Onzozo: trusts "just the save template action rather than the browse them") the Trust group's two actions
    -- over its list: summon a saved set (the exact variants, one at a time: xi_ui_trusts' queue) and save the trusts out now
    if (k and k.id == 8) then
        -- one slim row of two buttons over the list (Summon a set opens the saved sets under it; Save trusts as a set)
        local rows = { { key = 'tset:bar', bar = true, h = 48, draw = A.trust_bar_draw } };
        if (A.tsets_open) then for _, r in ipairs(A.trust_set_rows(ctx)) do if (r.tset) then rows[#rows + 1] = r; end end end
        table.insert(secs_, 1, { rows = rows });
    end
    return kinds, sel, secs_;
end

-- (curate 2) the trust-set rows: "Summon <set>" for each saved set (trustsets' store, read by xi_ui_trusts), and "Save
-- trusts out as a set" (trustsets' /trusts save <name>, the name typed in the chat bar). Tray: the same as commands
-- (xi_pg_tray's Commands list: /fullui trustset <name>, /trusts save)
local function set_draw(dl, x, y, w, h, row)
    local C = K.C;
    K.circle(dl, x + 18, y + h * 0.5, 16, row.save and C.fill or K.fade(C.teal, 0.25));
    K.glyph(dl, row.save and 'plus' or 'people', x + 18, y + h * 0.5, 16, row.save and C.tint or C.teal);
    K.text(dl, x + 44, y + 9, 16, row.save and C.tint or C.label, K.fit(row.title, 16, w - 56, 'semibold'), 'semibold');
    K.text(dl, x + 44, y + 30, 13, C.label2, K.fit(row.sub or '', 13, w - 56));
end
A.tsets_open = false;
function A.trust_bar_draw(dl, x, y, w, h, row)
    local C = K.C;
    local bw = math.floor((w - 8) * 0.5);
    A.tset_mid = x + bw + 4;
    K.rect(dl, x, y + 6, bw, 36, A.tsets_open and K.fade(C.teal, 0.3) or C.fill, 18);
    K.text_c(dl, x, K.vc(y + 6, 36, 15), bw, 15, C.label, A.tsets_open and 'Hide sets' or 'Summon a set', 'semibold');
    K.rect(dl, x + bw + 8, y + 6, bw, 36, C.fill, 18);
    K.text_c(dl, x + bw + 8, K.vc(y + 6, 36, 15), bw, 15, C.tint, 'Save as a set', 'semibold');
end
function A.trust_set_rows(ctx)
    local okT, Tr = pcall(require, 'xi_ui_trusts');
    if (not okT or type(Tr) ~= 'table' or not Tr.data) then return {}; end
    local okd, d = pcall(Tr.data);
    local rows = {};
    local busy = Tr.busy and Tr.busy() and Tr.q or nil;
    for _, st in ipairs((okd and type(d) == 'table' and d.sets) or {}) do
        local now = busy and busy.set == st.name;
        rows[#rows + 1] = { key = 'tset:' .. tostring(st.name), title = now and ('Summoning ' .. st.name .. ' (tap to stop)') or ('Summon ' .. st.name),
            sub = table.concat(st.trusts or {}, ', '), tset = st, h = 56, draw = set_draw };
    end
    rows[#rows + 1] = { key = 'tset:save', title = 'Save trusts out as a set', sub = 'The trusts in your party now, by name', save = true, h = 56, draw = set_draw };
    return rows;
end
function A.trust_set_tap(ctx, row)
    local okT, Tr = pcall(require, 'xi_ui_trusts');
    if (not okT or type(Tr) ~= 'table') then return; end
    if (row.save) then
        K.haptic('light');
        if (ctx and ctx.pop_close) then ctx.pop_close(); end
        if (ctx and ctx.compose) then ctx.compose('/trusts save '); end
        return;
    end
    if (Tr.busy and Tr.busy()) then Tr.stop(); K.haptic('light'); return; end
    if (Tr.start and Tr.start(row.tset)) then K.haptic('medium'); if (ctx and ctx.pop_close) then ctx.pop_close(); end end
end

function Magic.want_h(ctx, w)
    local _, _, secs_ = Magic.rows(ctx);
    local n = 0;
    for _, sec in ipairs(secs_) do n = n + (sec.header and 34 or 12); for _, r in ipairs(sec.rows) do n = n + r.h; end end
    return 48 + 44 + n + 12;
end

local function remember(sp)
    local fam = A.family(sp.name);
    for i = #Magic.recent, 1, -1 do if (Magic.recent[i] == fam) then table.remove(Magic.recent, i); end end
    table.insert(Magic.recent, 1, fam);
    Magic.recent[5] = nil;
end

-- (r17r1, Onzozo: "I need ability and spell descriptions somewhere") a row's info button, after its name: the card
-- (xi_ui_detail) with the game's description; its tap never casts. -> true when tapped
A.INFO_W = 30;
function A.info_btn(dl, z, x, y, key)
    local C = K.C;
    local bx, by = x + 4, y + 4;
    A.info_rects = A.info_rects or {};
    A.info_rects[#A.info_rects + 1] = { bx, by, A.INFO_W, 34, key = key };
    K.glyph(dl, 'info', bx + 14, y + 19, 16, K.hit(z, 'press', bx, by, A.INFO_W, 34) and C.label or C.tint);
    return K.hit(z, 'tap', bx, by, A.INFO_W, 34);
end
local okDt, Dt = pcall(require, 'xi_ui_detail');
if (not okDt or type(Dt) ~= 'table') then Dt = nil; end
function A.open_card(it) if (Dt and it) then return Dt.open(it); end return false; end
function A.spell_card(sp) return { k = 'ma', name = sp.name, id = sp.id, mp = sp.mp, targets = sp.targets }; end
function A.abil_card(row) local a = row.ab or {}; return { k = row.kind, name = a.name, id = a.id, timer = a.timer, targets = a.targets, mp = a.mp, tp = a.tp }; end

local function row_draw(z)
    local C = K.C;
    return function (dl, x, y, w, h, row)
        local sp, f = row.spell, row.fam;
        local base = 60;
        local tc = row.ready and C.label or C.label2;
        local cost = (sp.mp > 0) and (sp.mp .. ' MP') or '';
        local more = f and (#f.tiers > 1 or SF) and not tostring(row.key or ''):find('^recent:');   -- (hot-chat2) the tiers' chevron
        local tw = w - 50 - (cost ~= '' and K.tw(cost, 15, 'semibold') + 10 or 0) - A.INFO_W - (more and A.INFO_W or 0);
        local title = K.fit(sp.name, 16, tw - (row.fav and 20 or 0), 'semibold');
        K.text(dl, x, y + 10, 16, tc, title, 'semibold');
        if (row.fav) then K.glyph(dl, 'star', x + K.tw(title, 16, 'semibold') + 11, y + 19, 14, C.yellow); end   -- (pg-macro) starred
        local ix = x + K.tw(title, 16, 'semibold') + (row.fav and 22 or 0);
        if (A.info_btn(dl, z, ix, y, sp.id)) then Magic.info = sp; end   -- (r17r1) its card
        -- (hot-chat2: no function by a hold alone) the family's tiers (and its star) by a tap on its chevron, as the hold
        if (more) then
            local bx, by = ix + 4 + A.INFO_W, y + 4;
            A.tier_rects = A.tier_rects or {};
            A.tier_rects[#A.tier_rects + 1] = { bx, by, A.INFO_W, 34, key = f.name };
            K.glyph(dl, (Magic.open == f.name) and 'chevron_u' or 'chevron_d', bx + 14, y + 19, 12, K.hit(z, 'press', bx, by, A.INFO_W, 34) and C.label or C.tint, 2);
            if (K.hit(z, 'tap', bx, by, A.INFO_W, 34)) then Magic.toggle = f.name; end
        end
        K.text(dl, x, y + 32, 13, (not row.ready) and C.orange or C.label2, K.fit(row.sub or '', 13, tw + A.INFO_W + (more and A.INFO_W or 0)));   -- (hud review: the buttons are the title line's; the words run under them)
        trailing(dl, x, y, w, base, cost, sp.short and C.red or nil, sp.cd, frac_of('ma' .. sp.id, sp.cd));
        if (h > base and f) then   -- the family open: its tiers as chips
            local cx, cy = x, y + base + 4;
            for _, t in ipairs(f.tiers) do
                local label = (t.tier > 1) and (select(2, t.name:match('^(.-)%s+([IV]+)$')) or t.name:match(':%s*(%a+)$') or t.name) or 'I';
                local cw = math.max(48, K.tw(label, 14, 'semibold') + 24);
                if (cx + cw > x + w) then break; end
                local ok = t.cd <= 0 and not t.short;
                local pressed = K.hit(z, 'press', cx, cy - 2, cw, 40);
                K.rect(dl, cx, cy, cw, 36, pressed and C.fill2 or (t == sp and K.fade(C.tint, 0.3) or C.fill), 18);
                K.text_c(dl, cx, K.vc(cy, 36, 14), cw, 14, ok and C.label or C.label3, label, 'semibold');
                if (K.hit(z, 'tap', cx, cy - 2, cw, 40)) then Magic.cast = t; end
                cx = cx + cw + 8;
                if (#f.tiers == 1) then break; end   -- (one tier: the row casts it; the open row is for the star)
            end
            if (SF) then   -- (pg-macro) the star: on / off for this job, at the open row's right end
                local sw = 44;
                local sx = x + w - sw;
                local pressed = K.hit(z, 'press', sx, cy - 2, sw, 40);
                K.rect(dl, sx, cy, sw, 36, pressed and C.fill2 or (row.fav and K.fade(C.yellow, 0.25) or C.fill), 18);
                K.glyph(dl, 'star', sx + sw * 0.5, cy + 18, 18, row.fav and C.yellow or C.label2);
                if (K.hit(z, 'tap', sx, cy - 2, sw, 40)) then Magic.star = f.name; Magic.cast = nil; end
            end
        end
    end;
end

function Magic.draw(ctx, w, h)
    local C = K.C;
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local kinds, sel, secs_ = Magic.rows(ctx);
    if (#kinds == 0) then
        K.empty(dl, x0, y0, w, h, 'sparkle', 'No spells', 'Spells your jobs can cast show here');
        return;
    end
    if (#kinds > 1) then   -- (the chips stay put: sticky over the list)
        local t = chips_row(dl, '##fu_magic_kinds', x0, y0, w, kinds, sel);
        if (t) then Magic.kind = kinds[t].id; Magic.open = nil; K.scroll_reset('fu_magic'); end
    end
    local top = (#kinds > 1) and 44 or 0;
    local who;
    do
        local rh;
        who, rh = CastOn.draw(dl, ctx, 'magic', x0, y0 + top, w, nil);
        top = top + rh;
    end
    local z = K.zone('##fu_magic', x0, y0 + top, w, h - top);
    local draw = row_draw(z);
    for _, sec in ipairs(secs_) do for _, r in ipairs(sec.rows) do if (r.fam) then r.draw = draw; end end end
    Magic.cast, Magic.info, A.info_rects, A.tier_rects, Magic.toggle = nil, nil, {}, {}, nil;
    local r = K.list(dl, z, K.scroll('fu_magic'), x0, y0 + top, w, h - top, secs_, { top = -6 });
    if (Magic.info) then A.open_card(A.spell_card(Magic.info)); Magic.info = nil; return; end   -- (r17r1) the card, never a cast
    if (Magic.toggle) then Magic.open = (Magic.open == Magic.toggle) and nil or Magic.toggle; Magic.toggle = nil; K.haptic('light'); return; end   -- (hot-chat2) the chevron, never a cast
    -- a long press on a family: its tiers (again: closed); a shortcut to its chevron's tap (hot-chat2)
    if (z.active and not z.moved and z.press) then
        for _, sec in ipairs(secs_) do for _, row in ipairs(sec.rows) do
            if (row._y and row.fam and (#row.fam.tiers > 1 or SF) and K.long(z, x0, row._y, w, 60)) then Magic.open = (Magic.open == row.fam.name) and nil or row.fam.name; end
        end end
    end
    if (Magic.star) then local fam = Magic.star; Magic.star = nil; if (SF) then SF.toggle(fam); K.haptic('light'); end return; end   -- (pg-macro) a star never casts
    if (Magic.cast) then remember(Magic.cast); run(ctx, A.cast_cmd(Magic.cast, who or 'me')); Magic.open = nil; return; end
    if (r and r.bar) then   -- (curate 2) the Trust group's two buttons
        if (z.tap and z.tap[1] < (A.tset_mid or x0 + w * 0.5)) then A.tsets_open = not A.tsets_open; K.haptic('light');
        else A.trust_set_tap(ctx, { save = true }); end
        return;
    end
    if (r and (r.tset or r.save)) then A.trust_set_tap(ctx, r); return; end   -- (curate 2) a saved set / save one
    if (r and r.spell) then
        if (r.ready) then remember(r.spell); run(ctx, A.cast_cmd(r.spell, who or 'me'));
        else K.haptic('warning'); end
    end
end

local Abil = { seg = 'ja' };
A.Abilities = Abil;
local SEGS = { { key = 'ja', label = 'Abilities' }, { key = 'ws', label = 'Weapon Skills' }, { key = 'pet', label = 'Pet' } };

-- (round 11) a weapon skill's line: its skillchain properties (the phone's xi_ws), else what it costs
function A.ws_props(name)
    local p = WSD and WSD.ws and WSD.ws[name] or nil;
    if (type(p) ~= 'table' or #p == 0) then return nil; end
    return table.concat(p, ' · ');
end

function Abil.rows(ctx)
    local C = K.C;
    local all = A.abilities();
    local segs = {};
    for _, s in ipairs(SEGS) do if (#all[s.key] > 0 or s.key ~= 'pet') then segs[#segs + 1] = { key = s.key, label = s.label, count = #all[s.key] }; end end
    local sel = 1;
    for i, s in ipairs(segs) do if (s.key == Abil.seg) then sel = i; end end
    local key = segs[sel].key;
    local tp = G.player().tp or 0;
    local rows = {};
    for _, a in ipairs(all[key]) do
        local cd = (key ~= 'ws') and A.ability_recast(a.timer) or 0;
        local cost, dim, sub = '', cd > 0, nil;
        if (key == 'ws') then
            dim = tp < 1000;
            sub = A.ws_props(a.name) or 'No skillchain';
            cost = '1000 TP';
        else
            if (a.tp > 0) then cost = a.tp .. ' TP'; dim = dim or tp < a.tp;
            elseif (a.mp > 0) then cost = a.mp .. ' MP'; end
            sub = (cd > 0) and ('Recast ' .. secs(cd)) or TARGET_WORD(a.targets);
        end
        rows[#rows + 1] = { key = a, title = a.name, sub = sub, ab = a, kind = key, cd = cd, cost = cost, dim = dim, tp = tp,
            art = { (key == 'pet') and 'pet' or key, a.name, dim = dim }, isz = 36, h = 60 };
    end
    return segs, sel, rows;
end

-- (actions, K6) the Abilities segment takes a "Cast on" row when one of its abilities can go to a player (a party
-- member; not an enemy's, not yourself alone): the bits all of them can take, or nil (no row)
function Abil.cast_bits(rows)
    local bits = 0;
    for _, r in ipairs(rows or {}) do
        local b = tonumber(r.ab and r.ab.targets) or 0;
        if (r.kind == 'ja' and not A.enemy_only(b) and bit.band(b, 14) ~= 0) then bits = bit.bor(bits, b); end
    end
    return (bits ~= 0) and bit.band(bits, 15) or nil;
end
function Abil.want_h(ctx, w)
    local _, _, rows = Abil.rows(ctx);
    return 44 + (Abil.cast_bits(rows) and 44 or 0) + 12 + math.max(1, #rows) * 60 + 12;
end

local function abil_draw_z(z) return function (dl, x, y, w, h, row)
    local C = K.C;
    local tw = w - 50 - (row.cost ~= '' and K.tw(row.cost, 15, 'semibold') + 10 or 0) - A.INFO_W;
    local title = K.fit(row.title, 16, tw, 'semibold');
    K.text(dl, x, y + 10, 16, row.dim and C.label2 or C.label, title, 'semibold');
    if (A.info_btn(dl, z, x + K.tw(title, 16, 'semibold'), y, row.ab and row.ab.id)) then Abil.info = row; end   -- (r17r1) its card
    K.text(dl, x, y + 32, 13, (row.cd > 0) and C.orange or C.label2, K.fit(row.sub or '', 13, tw + A.INFO_W));
    if (row.kind == 'ws') then
        trailing(dl, x, y, w, h, '', nil, 0, math.min(1, row.tp / 1000), row.tp >= 1000 and C.yellow or C.orange);
    else
        trailing(dl, x, y, w, h, row.cost, nil, row.cd, frac_of('ja' .. tostring(row.ab.timer), row.cd));
    end
end; end

function Abil.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local segs, sel, rows = Abil.rows(ctx);
    local t = chips_row(dl, '##fu_abil_segs', x0, y0, w, segs, sel);
    if (t) then Abil.seg = segs[t].key; K.scroll_reset('fu_abil'); end
    local top = 44;
    local cbits = Abil.cast_bits(rows);
    local who;
    if (cbits) then local rh; who, rh = CastOn.draw(dl, ctx, 'abil', x0, y0 + top, w, cbits); top = top + rh; end
    if (#rows == 0) then
        K.empty(dl, x0, y0 + top, w, h - top, 'bolt', 'Nothing here', (segs[sel].key == 'ws') and 'Weapon skills for the weapon in hand show here' or 'Your jobs\' abilities show here');
        return;
    end
    local z = K.zone('##fu_abil', x0, y0 + top, w, h - top);
    local draw = abil_draw_z(z);
    for _, r in ipairs(rows) do r.draw = draw; end
    Abil.info, A.info_rects = nil, {};
    local r = K.list(dl, z, K.scroll('fu_abil'), x0, y0 + top, w, h - top, { { rows = rows } }, { top = -6 });
    -- (r17r1) a long press on a row: its card (the lift never uses it)
    if (z.active and not z.moved and z.press) then
        for _, row in ipairs(rows) do if (row._y and K.long(z, x0, row._y, w, 60)) then Abil.info = row; end end
    end
    if (Abil.info) then A.open_card(A.abil_card(Abil.info)); Abil.info = nil; return; end
    if (r and r.ab) then
        if (r.dim) then K.haptic('warning'); return; end
        -- (K6) an ability that takes a player goes to whom "Cast on" says (one that does not take that one: yourself or,
        -- for an ability for somebody else alone, nothing - a warning, the row says whom it can go to)
        local jwho = nil;
        if (r.kind == 'ja' and cbits and not A.enemy_only(r.ab.targets) and bit.band(tonumber(r.ab.targets) or 0, 14) ~= 0) then
            jwho = who or 'me';
            if (not A.who_fits(jwho, r.ab.targets)) then
                if (A.who_fits('me', r.ab.targets)) then jwho = 'me'; else K.haptic('warning'); if (A.flog) then A.flog(r.ab.name .. ': not for ' .. tostring(jwho)); end return; end
            end
        end
        local cmd = (r.kind == 'ws') and A.ws_cmd(r.ab) or (r.kind == 'pet') and A.pet_cmd(r.ab) or A.ja_cmd(r.ab, jwho);
        run(ctx, cmd);
    end
end

-------------------------------------------------------------------------------- the action menu (round 10)
-- Our page in place of the game's action menu on a target (playermo / attackmo: the host closes the game's and
-- opens this one; the pad's Confirm while fighting opens it too). Its rows for what is targeted, each the game's
-- own command or one of our pages; "Game menu" opens the game's own (Trade, Request, Treasure ... are there).
local Act = {};
A.Actions = Act;

local function open(ctx, page) if (ctx and ctx.pop_open) then ctx.pop_open(page); end end

function Act.rows(ctx)
    local C = K.C;
    local okt, tidx = pcall(G.target);
    local t = (okt and tidx and tidx > 0) and G.entity(tidx) or nil;
    local me = (G.player and G.player()) or {};
    local engaged = G.my_status() == 1;
    local rows = {};
    local function add(r) r.key = r.title; rows[#rows + 1] = r; end
    -- (r17q) engaged: Disengage first whatever the cursor is on (the cursor can sit on a party member while you fight)
    if (engaged) then add({ title = 'Disengage', icon = 'flag', icon_bg = C.orange, art = { 'x', 'disengage' }, cmd = '/attack off' }); end
    if (t and t.kind == 'mob') then
        if (engaged) then
            add({ title = 'Switch Target', icon = 'target', icon_bg = C.orange, art = { 'x', 'claim' }, page = 'Targets' });
        else
            add({ title = 'Attack', sub = t.name, icon = 'sword', icon_bg = C.red, art = { 'x', 'attack' }, cmd = '/attack <t>' });
        end
    end
    add({ title = 'Magic', icon = 'sparkle', icon_bg = C.indigo, page = 'Magic' });
    add({ title = 'Abilities', icon = 'bolt', icon_bg = C.orange, page = 'Abilities' });
    add({ title = 'Items', sub = 'What you can use', icon = 'bag', icon_bg = C.teal, art = { 'x', 'item' }, page = 'Bags', usable = true });   -- (r17f1) the usable list
    if (t and (t.kind == 'pc' or t.kind == 'party') and t.name and t.name ~= me.name) then
        add({ title = 'Tell ' .. t.name, icon = 'chat', icon_bg = C.green, compose = '/tell ' .. t.name .. ' ' });
        local party = G.party and G.party() or {};
        if (t.kind == 'pc' and (#party <= 1 or (G.is_leader and G.is_leader())) and #party < 6) then
            add({ title = 'Invite ' .. t.name, icon = 'plus', icon_bg = C.green, cmd = '/pcmd add <t>' });
        end
    end
    if (t == nil or t.name == me.name) then
        local all = A.spells();
        if (all[8] and #all[8] > 0) then add({ title = 'Trust', icon = 'people', icon_bg = C.teal, page = (ctx.pages and ctx.pages.Trusts and not trusts_game()) and 'Trusts' or 'Magic', kind = 8 }); end
    end
    if (t) then add({ title = 'Check', icon = 'info', icon_bg = C.gray, art = { 'x', 'check' }, cmd = '/check <t>' }); end
    add({ title = 'Menu', sub = 'Everything else of ours', icon = 'compass', icon_bg = C.tint, page = 'Menu' });   -- (r17r1, Onzozo: "I can't open the main menu while engaged")
    add({ title = 'Game menu', sub = 'The game\'s own, for everything else', title_col = C.label2, icon = 'list', icon_bg = C.gray, game = true });
    return rows, t;
end

function Act.want_h(ctx, w)
    local rows = Act.rows(ctx);
    local n = 0;
    for _, r in ipairs(rows) do n = n + ((r.sub and 52) or (K.T and K.T.row or 44)); end
    return n + 24;
end

function Act.draw(ctx, w, h)
    local dl = imgui.GetWindowDrawList();
    local x0, y0 = K.v2(imgui.GetCursorScreenPos());
    local rows = Act.rows(ctx);
    for _, r in ipairs(rows) do if (r.sub) then r.h = 52; end end
    local z = K.zone('##fu_actions', x0, y0, w, h);
    local r = K.list(dl, z, K.scroll('fu_actions'), x0, y0, w, h, { { rows = rows } }, { top = -6 });   -- (r17f: the first row clear of the title bar)
    if (not r) then return; end
    Act.activate(ctx, r);
end

-- (round 11) a row of the fight menu chosen (the sheet's list, or the popover at the target plate)
function Act.activate(ctx, r)
    if (A.flog) then A.flog('action menu: ' .. r.title); end
    if (r.cmd) then run(ctx, r.cmd);
    elseif (r.page) then
        if (r.kind) then Magic.kind = r.kind; end
        if (r.usable) then local B = package.loaded['xi_ui_bags']; if (B and B.show_usable) then B.show_usable(); end end   -- (r17f1)
        open(ctx, r.page);
    elseif (r.compose) then
        if (ctx.pop_close) then ctx.pop_close(); end
        if (ctx.compose) then ctx.compose(r.compose); end
    elseif (r.game) then
        -- (hot-range) the game's MAIN menu, as the Menu card's row: never xi.ui.game_menu (its Enter targets the nearest NPC)
        local okM, Mn = pcall(require, 'xi_ui_menu');
        if (okM and type(Mn) == 'table' and Mn.open_game_menu) then Mn.open_game_menu(ctx, 'Game menu');
        elseif (ctx.pop_close) then ctx.pop_close(); end
    end
end

return A;
