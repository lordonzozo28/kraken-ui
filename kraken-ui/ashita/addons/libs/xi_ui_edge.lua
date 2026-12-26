--[[ xi_ui_edge.lua (hotfix lane "tgt"): the right edge's rules, pure (no drawing, no game reads of its own), so the
previews can check them. xi_ui_float draws; this decides.

Onzozo: "i don't really love the nearby enemies list, although i don't know of a better solution"; "I want this to feel
streamlined". The plan:
  - Tapping in the scene is primary: the chips over things nearby (xi_ui_follow) stay.
  - The right-edge column shows ONLY what is fighting you or your party (Edge.fighting): claimed by you / a party or
    alliance member; or unclaimed, engaged, and its target is one of you; or it hit / targeted one of you in a recent
    action packet (0x028, xi_action's Ax.on: Edge.on_action). Another party's claim never. Five at most, the ones on
    YOU first, then the lowest HP. Nothing fighting: no column.
  - One 44 pt "next target" button on the edge (Edge.cycle over Edge.pool: the fighting list first, then the
    attackable monsters near, nearest first); a long press goes back. Shown only when there is something to cycle
    to (a fighting list, or attackable monsters near while out of town).
  - In town (Edge.TOWN, or a zone where no attackable monster has been seen since zone-in) no chips or column until
    the player taps someone.
  - ONE owner of the right edge at a time (Edge.owner): a game window's control cluster (xi_ui_gamemenu, F.gm_on()),
    then a prompt waiting for an answer (an invite, a treasure Lot / Pass, a raise or other yes / no alert), then a full
    page of ours open (hotfix: the Treasure page sat over the column, the button and the loot floats), then the
    target pieces (the column and the button). F.right_edge_owner() asks this once a frame; every piece asks that.
  - A game window opening mid-fight: the target pieces yield; the target is remembered (Edge.yield_step) and put back
    on close if the game dropped it. Zoning (Edge.tick) clears what we knew and shows nothing until the zone settles.

    local Edge = require('xi_ui_edge')
--]]
local Edge = {};

Edge.CAP = 5;          -- the column's most
Edge.HATE_S = 12;      -- an action on one of you counts this long
Edge.SETTLE_S = 1.5;   -- after zoning: nothing until the zone has been in for this long (entities still loading)
Edge.BTN = 44;         -- the next-target button's side

-- the city / town zones (the game's zone ids): no monster to fight, no chips until a tap
Edge.TOWN = {
    [230] = true, [231] = true, [232] = true, [233] = true,                 -- San d'Oria, Chateau d'Oraguille
    [234] = true, [235] = true, [236] = true, [237] = true,                 -- Bastok
    [238] = true, [239] = true, [240] = true, [241] = true, [242] = true,   -- Windurst, Heavens Tower
    [243] = true, [244] = true, [245] = true, [246] = true,                 -- Jeuno
    [247] = true, [248] = true, [249] = true, [250] = true, [252] = true,   -- Rabao, Selbina, Mhaura, Kazham, Norg
    [26] = true, [48] = true, [50] = true, [53] = true,                     -- Tavnazian Safehold, Al Zahbi, Whitegate, Nashmau
    [80] = true, [87] = true, [94] = true,                                  -- the [S] cities
    [256] = true, [257] = true, [280] = true, [284] = true,                 -- Adoulin, the Mog Garden, the Celennia library
};

-- the hostile categories of an action packet (a mob's melee, weapon skill / TP move, spell, ranged): xi_action's
Edge.HOSTILE = { [1] = true, [2] = true, [3] = true, [4] = true, [7] = true, [8] = true, [11] = true, [12] = true };

local state = { hate = {}, zone = nil, zone_at = -1e9, seen_mob = false, saved = 0, last_owner = nil };
Edge.state = state;

-- who "you" are: { me_sid, me_idx, sids = { [sid] = true }, idxs = { [idx] = true } } from G.party() / G.alliance()
function Edge.people(party, alliance)
    local P = { sids = {}, idxs = {}, me_sid = 0, me_idx = 0 };
    local function add(m)
        if (m == nil) then return; end
        if ((m.sid or 0) ~= 0) then P.sids[m.sid] = true; end
        if ((m.tidx or 0) ~= 0) then P.idxs[m.tidx] = true; end
    end
    for i, m in ipairs(party or {}) do
        add(m);
        if (i == 1) then P.me_sid, P.me_idx = m.sid or 0, m.tidx or 0; end
    end
    for _, p in ipairs(alliance or {}) do for _, m in ipairs(p) do add(m); end end
    return P;
end

-- (xi_action's Ax.on) a monster's action on one of you: remembered by its index for Edge.HATE_S
function Edge.on_action(rec, P, now)
    if (type(rec) ~= 'table' or not Edge.HOSTILE[rec.category or -1]) then return false; end
    P = P or Edge.P;
    if (P == nil) then return false; end
    if (P.sids[rec.actor_id or 0]) then return false; end   -- (one of you acting: not hate)
    local key = rec.actor_index or rec.actor_id;
    if (key == nil) then return false; end
    for _, t in ipairs(rec.targets or {}) do
        if (P.sids[t.id or 0]) then
            local old = state.hate[key];
            local fresh = old ~= nil and (now - (old.t or -1e9)) <= Edge.HATE_S;
            state.hate[key] = { t = now, me = (t.id == P.me_sid) or (fresh and old.me == true) };
            return true;
        end
    end
    return false;
end

local function hate_of(m, now)
    local h = state.hate[m.idx] or (m.sid and state.hate[m.sid]);
    if (h and (now - (h.t or -1e9)) <= Edge.HATE_S) then return h; end
    return nil;
end

-- is this monster fighting you or your party? returns fighting, on_me
function Edge.fights(m, P, now)
    if (m == nil or m.name == nil or m.name == '' or (m.hpp or 0) <= 0) then return false, false; end   -- (not loaded / dead)
    local cid = m.claim_id;
    if (cid ~= nil and cid ~= 0) then
        if (not P.sids[cid]) then return false, false; end   -- another party's fight: never
        return true, cid == P.me_sid or (m.tgt ~= nil and m.tgt == P.me_idx);
    end
    if (cid == nil and m.claim == 'other') then return false, false; end
    if (cid == nil and m.claim == 'party') then return true, m.tgt ~= nil and m.tgt == P.me_idx; end
    if (m.status == 1 and m.tgt ~= nil and m.tgt ~= 0 and P.idxs[m.tgt]) then return true, m.tgt == P.me_idx; end
    local h = hate_of(m, now);
    if (h) then return true, h.me == true; end
    return false, false;
end

-- the column: fighting you or your party, on you first, then the lowest HP, Edge.CAP at most
function Edge.fighting(mobs, P, now)
    local out = {};
    if (not Edge.ready(now)) then return out; end
    for _, m in ipairs(mobs or {}) do
        local f, me = Edge.fights(m, P, now);
        if (f) then m.on_me = me; out[#out + 1] = m; end
    end
    table.sort(out, function (a, b)
        if ((a.on_me == true) ~= (b.on_me == true)) then return a.on_me == true; end
        if ((a.hpp or 0) ~= (b.hpp or 0)) then return (a.hpp or 0) < (b.hpp or 0); end
        return (a.idx or 0) < (b.idx or 0);
    end);
    while (#out > Edge.CAP) do table.remove(out); end
    return out;
end

-- what the button cycles over: the fighting list, then the attackable monsters near (nearest first; another's
-- claim never); in town only the fighting list
function Edge.pool(fight, mobs, town)
    local out, seen = {}, {};
    for _, m in ipairs(fight or {}) do out[#out + 1] = m; seen[m.idx] = true; end
    if (not town) then
        local near = {};
        for _, m in ipairs(mobs or {}) do if (not seen[m.idx] and m.claim ~= 'other' and (m.hpp or 0) > 0 and m.name and m.name ~= '') then near[#near + 1] = m; end end
        table.sort(near, function (a, b) if ((a.dist or 0) ~= (b.dist or 0)) then return (a.dist or 0) < (b.dist or 0); end return a.idx < b.idx; end);
        for _, m in ipairs(near) do out[#out + 1] = m; end
    end
    return out;
end

-- the next (dir 1) or previous (dir -1) after the current target; nil when there is nothing else
function Edge.cycle(pool, cur, dir)
    local n = #(pool or {});
    if (n == 0) then return nil; end
    local at = 0;
    for i, m in ipairs(pool) do if (m.idx == cur) then at = i; end end
    local i;
    if (at == 0) then i = (dir < 0) and n or 1;
    else i = ((at - 1 + dir) % n) + 1; end
    local m = pool[i];
    if (m == nil or m.idx == cur) then return nil; end
    return m;
end

-- town: a city zone, or a zone where no attackable monster has been seen since zone-in
function Edge.is_town(zone)
    if (zone ~= nil and Edge.TOWN[zone]) then return true; end
    return not state.seen_mob;
end

-- once a frame: the zone (zoning clears everything), whether a monster has been seen
function Edge.tick(zone, mobs, now)
    if (zone ~= state.zone) then Edge.on_zone(zone, now); end
    if (Edge.ready(now) and mobs and #mobs > 0 and not Edge.TOWN[zone or -1]) then state.seen_mob = true; end
end
function Edge.on_zone(zone, now)
    local first = state.zone == nil;   -- (the first zone we see, a reload in place: already loaded, no wait)
    state.hate = {};
    state.zone, state.zone_at, state.seen_mob, state.saved, state.last_owner = zone, first and -1e9 or (now or 0), false, 0, nil;
end
function Edge.ready(now) return (now or 0) - (state.zone_at or -1e9) >= Edge.SETTLE_S; end

-- the right edge's one owner: 'gm' (a game window's cluster), 'prompt' (an answer waited for), 'targets' (the column
-- and the button, when they have something), or nil (the edge empty)
function Edge.owner(s)
    s = s or {};
    if (s.gm) then return 'gm'; end
    if (s.prompt) then return 'prompt'; end
    if (s.page) then return 'page'; end   -- (hotfix) a full page of ours open (the Treasure's Lot / Pass...): the target pieces yield
    if (s.targets) then return 'targets'; end
    return nil;
end

-- the target kept across a game window: the owner each frame and the target now; returns an index to put back
-- (the window closed and the game dropped the target), else nil. alive(idx): still there to target
function Edge.yield_step(owner, tidx, alive)
    local prev = state.last_owner;
    state.last_owner = owner;
    if (owner == 'gm' or owner == 'prompt') then
        if (prev ~= 'gm' and prev ~= 'prompt') then state.saved = tidx or 0; end
        if ((tidx or 0) ~= 0) then state.saved = tidx; end
        return nil;
    end
    local saved = state.saved or 0;
    state.saved = 0;
    if ((prev == 'gm' or prev == 'prompt') and (tidx or 0) == 0 and saved ~= 0 and (alive == nil or alive(saved))) then return saved; end
    return nil;
end

return Edge;
