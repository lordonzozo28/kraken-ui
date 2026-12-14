--[[
  xi_chain -- skillchain state per monster, from the game's own events (addons/libs/xi_chain.lua),
  on top of xi_skillchains (every weapon skill, chain spell, trust / monster TP move and pet
  ability by action id, and the game's chain rules).

    C.tracker() -> T
    T.chains                         [target id] = { name, props, sc, step, hit, at, till, closed }
    T:on_action(act, now, is_monster) -> landed   feed every parsed 0x028; landed = { target, sc, step, by }
                                     when a skillchain landed in it
    T:on_death(target)  T:clear()    a monster died / you zoned
    T:active(target_id, now) -> chain or nil      the chain on that target while its window lasts;
                                     chain.closable is true from about 3 s after the hit
    T:newest_burst(now) -> chain     the newest skillchain that landed anywhere (magic burst)
    C.result(open_props, close_props) -> name, level
    C.result_ws(open_props, name)    the same, for a weapon skill by name
    C.props_ws(name)                 a weapon skill's properties by name
    C.burst[sc] -> elements          C.LEVEL[sc] -> level
    C.landed(act) -> { { target, sc, add_param }... }   just the skillchain messages in one packet
--]]

local SCX = require('xi_skillchains');

local C = { SCX = SCX, burst = SCX.burst, LEVEL = SCX.LEVEL, SC_MSG = SCX.SC_MSG };

function C.result(open, close) return SCX.result(open, close); end
function C.props_ws(name) return SCX.by_name[name]; end
function C.result_ws(open, name) return SCX.result(open, SCX.by_name[name]); end

function C.landed(act)
    local out = {};
    for _, t in ipairs(act.targets or {}) do
        for _, a in ipairs(t.actions) do
            local sc = a.add_message and SCX.SC_MSG[a.add_message] or nil;
            if (sc ~= nil) then out[#out + 1] = { target = t.id, sc = sc, add_param = a.add_param }; break; end
        end
    end
    return out;
end

local T = {};
T.__index = T;

function C.tracker() return setmetatable({ chains = {} }, T); end

function T:on_action(act, now, is_monster) return SCX.on_action(act, now, self.chains, is_monster); end
function T:on_death(id) self.chains[id] = nil; end
function T:clear() self.chains = {}; end

function T:expire(now)
    for id, c in pairs(self.chains) do if (now >= c.till) then self.chains[id] = nil; end end
end

function T:active(id, now)
    self:expire(now);
    local c = id and self.chains[id] or nil;
    if (c == nil) then return nil; end
    c.closable = now >= (c.at or 0);
    return c;
end

function T:newest_burst(now)
    self:expire(now);
    local best = nil;
    for _, c in pairs(self.chains) do
        if (c.sc ~= nil and (best == nil or (c.hit or 0) > (best.hit or 0))) then best = c; end
    end
    return best;
end

return C;
