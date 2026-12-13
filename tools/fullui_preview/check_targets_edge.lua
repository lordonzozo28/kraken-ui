-- check_targets_edge.lua (hotfix tgt, Onzozo: "i don't really love the nearby enemies list ... I want this to feel
-- streamlined"): the right edge's rules in xi_ui_edge. The column shows only what fights you or your party (claimed by
-- one of you; engaged on one of you; hit one of you in a recent 0x028), five at most, the ones on you first then the
-- lowest HP; the next-target button cycles fighting-first (a long press back); town hides; one owner of the edge (the
-- game window's cluster, then a prompt, then the target pieces); a game window keeps the target; zoning clears.
--   build/luajit tools/fullui_preview/check_targets_edge.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
package.path = STAGE .. '/addons/libs/?.lua;' .. package.path;
local E = require('xi_ui_edge');
local bad, checks = 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local function names(l) local t = {}; for _, m in ipairs(l) do t[#t + 1] = m.name; end return table.concat(t, ','); end

-- you (sid 0x100, index 1000), a party member (0x101, 1001), an alliance member (0x200, 1100); a stranger 0x999
local party = { { slot = 0, sid = 0x100, tidx = 1000, zone = 100 }, { slot = 1, sid = 0x101, tidx = 1001, zone = 100 } };
local alliance = { { { slot = 6, sid = 0x200, tidx = 1100 } }, {} };
local P = E.people(party, alliance);
ok(P.me_sid == 0x100 and P.me_idx == 1000 and P.sids[0x200] and P.idxs[1100], 'people: you, the party, the alliance');

local now = 100;
E.on_zone(100, 0);   -- (in the zone long enough: settled)
local function mob(idx, name, o) o = o or {}; return { idx = idx, name = name, sid = 0x01000000 + idx, dist = o.dist or 5, hpp = o.hpp or 1,
    claim = o.claim or 'none', claim_id = o.claim_id or 0, status = o.status or 0, tgt = o.tgt or 0 }; end
local mobs = {
    mob(10, 'Mine', { claim = 'party', claim_id = 0x100, status = 1, tgt = 1000, hpp = 0.9 }),
    mob(11, 'Partys', { claim = 'party', claim_id = 0x101, status = 1, tgt = 1001, hpp = 0.4 }),
    mob(12, 'Allys', { claim = 'party', claim_id = 0x200, status = 1, tgt = 1100, hpp = 0.6 }),
    mob(13, 'EngagedOnParty', { status = 1, tgt = 1001, hpp = 0.8 }),            -- unclaimed (yet), engaged on a member
    mob(14, 'Idle', { hpp = 1.0, dist = 2 }),                                       -- unclaimed, idle: never
    mob(15, 'Others', { claim = 'other', claim_id = 0x999, status = 1, tgt = 2000, hpp = 0.2 }),   -- another party's: never
    mob(16, 'OthersOnUs', { claim = 'other', claim_id = 0x999, status = 1, tgt = 1000, hpp = 0.3 }), -- claimed by another: never
    mob(17, 'Hitter', { hpp = 0.7, dist = 9 }),                                     -- unclaimed, hit you in a 0x028
    mob(18, 'Loading', { hpp = 0.5 }),                                              -- not loaded yet (no name)
};
mobs[9].name = '';
mobs[9].status = 1; mobs[9].tgt = 1000;
-- a 0x028: Hitter's melee on you; a party member's cure on the party (not hate); a pet-like actor's ward on you (category 13: not hostile)
ok(E.on_action({ actor_id = 0x01000000 + 17, actor_index = 17, category = 1, targets = { { id = 0x100 } } }, P, now - 3), 'the hit is remembered');
ok(not E.on_action({ actor_id = 0x101, actor_index = 1001, category = 4, targets = { { id = 0x100 } } }, P, now), 'one of you acting: not hate');
ok(not E.on_action({ actor_id = 0x01000000 + 14, actor_index = 14, category = 13, targets = { { id = 0x100 } } }, P, now), 'a pet ability: not hate');
ok(not E.on_action({ actor_id = 0x01000000 + 14, actor_index = 14, category = 1, targets = { { id = 0x999 } } }, P, now), 'a hit on a stranger: not hate');

-- the filter
local f = E.fighting(mobs, P, now);
local set = {}; for _, m in ipairs(f) do set[m.name] = true; end
ok(set.Mine and set.Partys and set.Allys, 'claimed by you / the party / the alliance: in (' .. names(f) .. ')');
ok(set.EngagedOnParty, 'unclaimed, engaged on a party member: in');
ok(set.Hitter, 'hit you in a recent 0x028: in');
ok(not set.Idle, 'an unclaimed idle monster: out');
ok(not set.Others and not set.OthersOnUs, 'another party\'s claim: out');
ok(not set.Loading, 'not loaded yet: skipped');
-- the cap and the order: on you first (Mine, Hitter), then the lowest HP
ok(#f == 5, 'five at most (' .. #f .. ')');
ok(names(f) == 'Hitter,Mine,Partys,Allys,EngagedOnParty', 'on you first, then the lowest HP: ' .. names(f));
-- the hit forgotten after E.HATE_S
local later = E.fighting(mobs, P, now + E.HATE_S + 1);
local hset = {}; for _, m in ipairs(later) do hset[m.name] = true; end
ok(not hset.Hitter, 'an old hit forgotten after ' .. E.HATE_S .. ' s');
-- a field that is not there (an older host: no claim_id): the claim word decides
local old = { { idx = 40, name = 'OldParty', hpp = 0.5, claim = 'party' }, { idx = 41, name = 'OldOther', hpp = 0.5, claim = 'other' }, { idx = 42, name = 'OldNone', hpp = 0.5, claim = 'none' } };
ok(names(E.fighting(old, P, now)) == 'OldParty', 'no claim id: the claim word (party in, others out)');
-- nothing fighting: no list
ok(#E.fighting({ mob(14, 'Idle') }, P, now) == 0, 'nothing fighting: the list is gone');

-- the cycle: the fighting list first, then the attackable near (nearest first, another's claim never)
local pool = E.pool(f, mobs, false);
ok(names(pool) == 'Hitter,Mine,Partys,Allys,EngagedOnParty,Idle', 'the pool: fighting first, then near (' .. names(pool) .. ')');
ok(E.cycle(pool, 0, 1).name == 'Hitter', 'no target: next is the first');
ok(E.cycle(pool, 0, -1).name == 'Idle', 'no target: previous is the last');
ok(E.cycle(pool, 10, 1).name == 'Partys', 'next after Mine');
ok(E.cycle(pool, 10, -1).name == 'Hitter', 'previous before Mine (the long press)');
ok(E.cycle(pool, 14, 1).name == 'Hitter', 'next wraps round');
ok(E.cycle({ mobs[1] }, 10, 1) == nil, 'only the target: nothing to go to');
ok(E.cycle({}, 0, 1) == nil, 'empty pool: nothing');
ok(names(E.pool(f, mobs, true)) == names(f), 'in town the pool is the fighting list alone');

-- town
E.on_zone(230, 0);
ok(E.is_town(230), 'South San d\'Oria is a town');
E.tick(230, mobs, 10);
ok(E.is_town(230), 'a city stays a town even with a monster listed');
E.on_zone(101, 0);
ok(E.is_town(101), 'a field zone with no monster seen yet: quiet');
E.tick(101, {}, 10);
ok(E.is_town(101), 'still none seen: quiet');
E.tick(101, mobs, 11);
ok(not E.is_town(101), 'a monster seen: not a town');

-- the arbiter: every combination of the three
local want = {
    { false, false, false, nil }, { false, false, true, 'targets' }, { false, true, false, 'prompt' }, { false, true, true, 'prompt' },
    { true, false, false, 'gm' }, { true, false, true, 'gm' }, { true, true, false, 'gm' }, { true, true, true, 'gm' } };
for _, c in ipairs(want) do
    ok(E.owner({ gm = c[1], prompt = c[2], targets = c[3] }) == c[4],
        ('owner gm=%s prompt=%s targets=%s -> %s'):format(tostring(c[1]), tostring(c[2]), tostring(c[3]), tostring(c[4])));
end
-- (hotfix) a full page of ours open: under the cluster and a prompt, over the target pieces
ok(E.owner({ page = true, targets = true }) == 'page', 'owner: a page over the target pieces');
ok(E.owner({ page = true, prompt = true, targets = true }) == 'prompt', 'owner: a prompt over a page');
ok(E.owner({ page = true, gm = true }) == 'gm', 'owner: the cluster over a page');

-- a game window mid-fight: the pieces yield, the target is put back on close when the game dropped it
E.on_zone(101, 0);
local alive = function (i) return i == 10; end
ok(E.yield_step('targets', 10, alive) == nil, 'fighting: nothing to put back');
ok(E.yield_step('gm', 10, alive) == nil, 'the window opens: the target kept');
ok(E.yield_step('gm', 0, alive) == nil, 'the game dropped it under the window: wait');
ok(E.yield_step('targets', 0, alive) == 10, 'the window closes: the target put back');
ok(E.yield_step('targets', 0, alive) == nil, 'once');
E.yield_step('gm', 10, alive);
ok(E.yield_step('targets', 10, alive) == nil, 'the target still there on close: nothing sent');
E.yield_step('gm', 11, alive);
ok(E.yield_step(nil, 0, alive) == nil, 'the kept one gone (dead / out of range): not put back');

-- zoning clears: the hate, the town flag, the kept target; nothing until the zone settles
E.on_zone(101, 0);
E.on_action({ actor_id = 0x01000000 + 17, actor_index = 17, category = 1, targets = { { id = 0x100 } } }, P, 50);
E.yield_step('gm', 10, alive);
E.tick(102, mobs, 52);
ok(next(E.state.hate) == nil, 'zoning: the hits forgotten');
ok(E.state.saved == 0 and E.yield_step('targets', 0, alive) == nil, 'zoning: no target put back in the new zone');
ok(#E.fighting(mobs, P, 52.5) == 0 and not E.ready(52.5), 'zoning: nothing shown while the zone loads');
ok(#E.fighting(mobs, P, 52 + E.SETTLE_S) > 0, 'settled: the list back');
ok(E.state.seen_mob == false and E.is_town(102), 'zoning: the town flag starts over (quiet until a monster is seen)');

-- the first zone seen (a reload in place): already loaded, no wait
E.state.zone = nil;
E.tick(133, mobs, 500);
ok(E.ready(500) and #E.fighting(mobs, P, 500) > 0, 'a reload in place: the list at once');

io.stdout:write(('check_targets_edge: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
