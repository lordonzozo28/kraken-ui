--[[ xi_ui_slots.lua (r17f): the layout slot registry - who owns which part of the screen, and the overlap rule.

Each frame every surface that puts something on the picture claims its rect under its owner's name, in draw order:
  Sl.begin(W, H)                       -- xi_ui_float, once a frame, before anything is drawn
  Sl.claim(owner, x, y, w, h, opts)    -- returns true; opts.allow = { owner = true } may sit over those
  Sl.room(x, y, w, h, except)          -- true when the rect is clear of every claim (except: an owner name or set)
  Sl.below(x, w, foot, except)         -- the highest claimed top in that column under `foot` (where a stack must stop)
  Sl.overlaps()                        -- this frame's breaches: { a, b, ra, rb } (the previews' overlap assertion)
  Sl.of(owner)                         -- that owner's rects this frame

The regions (owners; a surface claims only its own; the default places, upright / turned, are in docs/fullui-conventions.md):
  status    the safe area's top strip (the game's own clock / iOS)        plate     the target plate, top centre
  party     party list, right column top                                   vitals    the vitals capsule, top left
  buffs     buff chips, under the vitals                                   targets   the right-edge mob chips (thumb zone)
  capsule   a chip's actions (Attack / Check / X)                          follow    tap targets over the monsters
  fan       the round action buttons, the thumb's corner                   chat      the left stack (chat / combat / system)
  chatbtn   the round chat button                                          band      the band row / the open band
  home      the home capsule                                               drawer    the pad's drawer
  sheet     a page, panel or card (one at a time; owns what it covers)     prompt    talk / choice / alert cards
  pinned    pinned pages' chips                                            moments   the area title card (never a finger)
A claim made while a `sheet` or `prompt` is up is not a breach where the sheet covers it (it is under it, out of reach). --]]
local Sl = {};

Sl.W, Sl.H = 0, 0;
Sl.list = {};
Sl.covers = { sheet = true, prompt = true, drawer = true };

local function over(a, b) return a[1] < b[1] + b[3] and b[1] < a[1] + a[3] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4]; end
Sl.over = over;

function Sl.begin(W, H)
    Sl.W, Sl.H = W, H;
    local l = Sl.list;
    for i = #l, 1, -1 do l[i] = nil; end
end

function Sl.claim(owner, x, y, w, h, opts)
    if (w == nil or h == nil or w <= 0 or h <= 0) then return false; end
    Sl.list[#Sl.list + 1] = { x, y, w, h, owner = owner, allow = opts and opts.allow or nil };
    return true;
end

local function excepted(owner, except)
    if (except == nil) then return false; end
    if (type(except) == 'string') then return owner == except; end
    return except[owner] == true;
end

function Sl.room(x, y, w, h, except)
    local r = { x, y, w, h };
    for _, c in ipairs(Sl.list) do
        if (not excepted(c.owner, except) and over(r, c)) then return false, c.owner; end
    end
    return true;
end

function Sl.below(x, w, foot, except)
    local top = foot;
    for _, c in ipairs(Sl.list) do
        if (not excepted(c.owner, except) and c[1] < x + w and c[1] + c[3] > x and c[2] < foot and c[2] + c[4] > foot - 400) then
            top = math.min(top, c[2]);
        end
    end
    return top;
end

function Sl.of(owner)
    local out = {};
    for _, c in ipairs(Sl.list) do if (c.owner == owner) then out[#out + 1] = c; end end
    return out;
end

function Sl.overlaps()
    local out = {};
    local l = Sl.list;
    for i = 1, #l do
        for j = i + 1, #l do
            local a, b = l[i], l[j];
            if (a.owner ~= b.owner and over(a, b)
                and not (a.allow and a.allow[b.owner]) and not (b.allow and b.allow[a.owner])
                and not Sl.covers[a.owner] and not Sl.covers[b.owner]) then
                out[#out + 1] = { a.owner, b.owner, a, b };
            end
        end
    end
    return out;
end

return Sl;
