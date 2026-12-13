--[[ xi_ui_flow.lua (fixes 12-11, Onzozo: "I was expecting two smoke stacks, one for chat and one for combat" and "I thought I
could choose what shows up in the flow through the chat drawer menu"; "when running around I am accidentally hitting
the floating chat. Can we make it non interactive unless the drawer is pulled out")

What floats over the picture, and where. Two stacks (12-11e: side by side on one foot by default, Fl.stacks):
  combat   at the screen's edge, a narrow column: the fight, the spoils and the game's notices, one compact line each
           (xi_ui_combatfmt), every hit its own line unless cfg.log_combine_hits
  chat     right beside it (inward), most of the width: what people say
'stacked' (Customize: Stacks side by side off) is the fixes 12-11 arrangement: chat at the foot, combat above it.
Each kind of line goes to one of them, or nowhere ('off'): Fl.ROWS, chosen in the chat drawer's menu (the pulled-out
columns' sliders) and in Layout > Customize, the same settings (cfg.flow). A line kept out of the flow still lands in
the drawer's columns and the Chat page; a tell still raises its banner (xi_ui_toast: never switchable).
cfg.log_merge: the one combined stack, as before.

Touches (cfg.chat_tap): the floating lines are pictures, every touch the game's (the sticks, the camera, a tap on the
world), unless:
  'drawer' (default)  never on the stacks: the chat drawer (the pulled-out columns) is where a line is answered
  'any'               also while the pad's drawer is open (a hand on the controls, not running)
  'always'            as before: a tap on a chat line types its reply
  'never'             the drawer's rows type nothing either
--]]
local Fl = {};

-- { key, label, group ('chat' | 'battle' | 'other'), default }
Fl.ROWS = {
    { 'say', 'Say', 'chat', 'chat' },
    { 'shout', 'Shout and yell', 'chat', 'chat' },
    { 'party', 'Party', 'chat', 'chat' },
    { 'ls1', 'Linkshell 1', 'chat', 'chat' },
    { 'ls2', 'Linkshell 2', 'chat', 'chat' },
    { 'tell', 'Tells', 'chat', 'chat' },
    { 'emote', 'Emotes', 'chat', 'chat' },
    { 'unity', 'Unity and Assist', 'chat', 'chat' },
    { 'mine', 'Your party\'s fight', 'battle', 'combat' },
    { 'others', 'Others\' fights', 'battle', 'combat' },
    { 'loot', 'EXP and drops', 'battle', 'combat' },
    { 'system', 'Items, gil, effects, notices', 'other', 'combat' },
};
Fl.BY = {};
for _, r in ipairs(Fl.ROWS) do Fl.BY[r[1]] = r; end
Fl.WHERE = { 'chat', 'combat', 'off' };
Fl.WHERE_LABEL = { chat = 'Chat', combat = 'Combat', off = 'Hidden' };
Fl.TAP = { 'drawer', 'any', 'always', 'never' };
Fl.TAP_LABEL = { drawer = 'With the chat drawer out', any = 'With any drawer out', always = 'Always', never = 'Never' };

-- the chat channel of a line (xi_ui_chat's e.ch) as a flow key
local CH = { say = 'say', shout = 'shout', yell = 'shout', party = 'party', ls1 = 'ls1', ls2 = 'ls2', tell = 'tell',
    emote = 'emote', unity = 'unity', assist = 'unity', assistj = 'unity', assiste = 'unity' };
function Fl.chat_key(e) return CH[e and e.ch or ''] or 'say'; end

-- where a key goes: cfg.flow's, else its default (the old switches: others' fights hidden kept)
function Fl.where(cfg, key)
    local f = cfg and cfg.flow;
    local v = f and f[key];
    if (v == 'chat' or v == 'combat' or v == 'off') then return v; end
    if (key == 'others' and cfg and cfg.log_hide_others == true) then return 'off'; end
    local r = Fl.BY[key];
    return r and r[4] or 'chat';
end
function Fl.set(cfg, key, where)
    if (Fl.BY[key] == nil) then return false; end
    if (where ~= 'chat' and where ~= 'combat' and where ~= 'off') then return false; end
    cfg.flow = cfg.flow or {};
    cfg.flow[key] = (where ~= Fl.BY[key][4]) and where or nil;
    if (key == 'others') then cfg.log_hide_others = (where == 'off') or nil; end
    return true;
end
function Fl.cycle(cfg, key)
    local w = Fl.where(cfg, key);
    local nxt = (w == 'chat') and 'combat' or (w == 'combat') and 'off' or 'chat';
    Fl.set(cfg, key, nxt);
    return nxt;
end
function Fl.reset(cfg) cfg.flow = nil; cfg.log_hide_others = nil; end

-- a combat group's key: the spoils, a fight your party is in, or someone else's
function Fl.battle_key(p, party)
    if (p == nil) then return 'mine'; end
    if (p.kind == 'exp' or p.kind == 'drop') then return 'loot'; end
    if (next(party or {}) == nil) then return 'mine'; end
    local mine = (p.who and party[p.who]) or (p.to and party[p.to]) or p.who == 'Skillchain' or p.who == 'You' or p.to == 'You';
    return mine and 'mine' or 'others';
end

function Fl.tap_mode(cfg)
    local v = cfg and cfg.chat_tap;
    if (v == 'any' or v == 'always' or v == 'never') then return v; end
    return 'drawer';
end
-- may the floating stack take a finger this frame (the drawer's columns ask with drawer = true)
function Fl.taps(cfg, drawer)
    local m = Fl.tap_mode(cfg);
    if (m == 'never') then return false; end
    if (m == 'always') then return true; end
    if (drawer) then return true; end
    if (m == 'any') then return cfg.drawer_open == true; end
    return false;
end

-- (12-11e) the stacks' arrangement: 'side' (side by side, the default), 'stacked' (combat above chat), 'one' (combined)
Fl.STACKS_LABEL = { side = 'Side by side', stacked = 'One above the other', one = 'One combined' };
function Fl.stacks(cfg)
    if (cfg and cfg.log_merge == true) then return 'one'; end
    return (cfg and cfg.log_stacks == 'stacked') and 'stacked' or 'side';
end
function Fl.cycle_stacks(cfg)
    local nxt = ({ side = 'stacked', stacked = 'one', one = 'side' })[Fl.stacks(cfg)];
    cfg.log_merge = (nxt == 'one') or nil;
    if (nxt ~= 'one') then cfg.log_stacks = nxt; end
    return nxt;
end
-- (12-11e) the combat column's names: 3 letters (default), 2, or whole (0)
Fl.NAMES_LABEL = { [3] = '3 letters', [2] = '2 letters', [0] = 'Whole' };
function Fl.names(cfg)
    local n = tonumber(cfg and cfg.log_actor);
    if (n == 2 or n == 0) then return n; end
    return 3;
end
function Fl.cycle_names(cfg)
    local nxt = ({ [3] = 2, [2] = 0, [0] = 3 })[Fl.names(cfg)];
    cfg.log_actor = nxt;
    return Fl.NAMES_LABEL[nxt];
end

function Fl.lines(cfg)
    local out = {};
    for _, r in ipairs(Fl.ROWS) do out[#out + 1] = ('%s: %s'):format(r[2], Fl.WHERE_LABEL[Fl.where(cfg, r[1])]); end
    out[#out + 1] = 'Tap floating chat: ' .. Fl.TAP_LABEL[Fl.tap_mode(cfg)];
    out[#out + 1] = 'Stacks: ' .. Fl.STACKS_LABEL[Fl.stacks(cfg)];
    out[#out + 1] = 'Combine repeated hits: ' .. ((cfg.log_combine_hits == true) and 'on' or 'off');
    out[#out + 1] = 'Combat names: ' .. Fl.NAMES_LABEL[Fl.names(cfg)];
    return out;
end

return Fl;
