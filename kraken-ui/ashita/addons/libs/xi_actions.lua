--[[
  xi_actions -- the game's action packet (0x028), and what it says about your own actions
  (addons/libs/xi_actions.lua).

    A.parse(e) -> act
        act = { actor, tcount, category, param, targets = { { id, actions = { a... } }... } }
        a   = { animation, param, message, add_param, add_message, spike_message }
        Every target and every action is read (AoE and multi-hit moves included).

    A.lock() -> L        your own cast and animation lock, fed from your own actions:
        L:on_action(act, me, now)   call for every parsed 0x028
        L.casting, L.cast_at, L.finish_at, L.lock_until
        L:busy(now) -> 'casting' | 'busy' | nil
        Category 8 is a cast starting (param 24931) or interrupted (28787); 4 a spell finishing
        (2.5 s lock); 3/6/14/15 a weapon skill or ability (1.2 s); 2 a ranged attack (1 s);
        9/12 an item or a ranged attack starting (3.5 s).
--]]

local A = {};

function A.parse(e)
    local data, maxbits = e.data_raw, e.size * 8;
    local function rd(off, len) return ashita.bits.unpack_be(data, 0, off, len); end
    local act = { actor = rd(40, 32), tcount = rd(72, 10), category = rd(82, 4), param = rd(86, 16), targets = {} };
    local off = 150;
    for _ = 1, act.tcount do
        if (off + 36 > maxbits) then break; end
        local tgt = { id = rd(off, 32), actions = {} };
        local count = rd(off + 32, 4);
        off = off + 36;
        for _ = 1, count do
            if (off + 87 > maxbits) then break; end
            local x = { animation = rd(off + 5, 12), param = rd(off + 27, 17), message = rd(off + 44, 10) };
            local has_add = rd(off + 85, 1);
            off = off + 86;
            if (has_add == 1) then
                if (off + 37 <= maxbits) then x.add_param = rd(off + 10, 17); x.add_message = rd(off + 27, 10); end
                off = off + 37;
            end
            local has_spike = (off + 1 <= maxbits) and rd(off, 1) or 0;
            off = off + 1;
            if (has_spike == 1) then
                if (off + 34 <= maxbits) then x.spike_message = rd(off + 24, 10); end
                off = off + 34;
            end
            tgt.actions[#tgt.actions + 1] = x;
        end
        act.targets[#act.targets + 1] = tgt;
    end
    return act;
end

local Lock = {};
Lock.__index = Lock;

function A.lock()
    return setmetatable({ casting = false, cast_at = 0, finish_at = 0, lock_until = 0 }, Lock);
end

function Lock:on_action(act, me, now)
    if (act.actor ~= me) then return; end
    local c = act.category;
    if (c == 8) then
        if (act.param == 24931) then self.casting, self.cast_at = true, now;
        elseif (act.param == 28787) then self.casting, self.finish_at = false, now; end
    elseif (c == 4) then
        self.casting, self.finish_at, self.lock_until = false, now, now + 2.5;
    elseif (c == 3 or c == 6 or c == 14 or c == 15) then
        self.lock_until = math.max(self.lock_until, now + 1.2);
    elseif (c == 2) then
        self.lock_until = math.max(self.lock_until, now + 1.0);
    elseif (c == 9 or c == 12) then
        if (act.param == 24931) then self.lock_until = now + 3.5; end
    end
end

function Lock:busy(now)
    if (self.casting and now - self.cast_at < 12) then return 'casting'; end
    if (now < self.lock_until) then return 'busy'; end
    return nil;
end

return A;
