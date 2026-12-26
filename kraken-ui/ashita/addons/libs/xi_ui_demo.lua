--[[ xi_ui_demo.lua (fullui-video): the demo switch for filming. /fullui demo on|off (film is the same), off at every
launch and never saved, so it cannot stay on by accident. While on, drawing only:
  - every player name our UI draws (yours, party and alliance members, other players we have listed) is drawn as a
    neutral stand-in: Adventurer, Party 2..6, Ally 1..12, Player 1.. (whole words only, never inside another word);
  - our chat views show only system and battle lines: no say, shout, yell, tell, party, linkshell, unity or emote
    text, no floating bubbles and no tell toasts.
Nothing is sent and no game state changes; commands still use the real names (a /tell typed while on would carry
the real name into the compose bar's text, which the stand-in filter also draws as the stand-in). Full UI off: this
module is never consulted. The game's own name plates over heads and the game's own chat window are not ours. --]]
local D = { on = false };
local map, nplayers = {}, 0;   -- real name -> stand-in
local any = false;

function D.reset() map, nplayers, any = {}, 0, false; end
function D.set(on) D.on = on == true; if (not D.on) then D.reset(); end end

-- name: a real name we are about to show; kind 'self' | 'party' | 'ally' | 'pc'; slot: the party slot (0..17)
function D.see(name, kind, slot)
    if (not D.on or type(name) ~= 'string' or #name < 3 or not name:match('^%a+$')) then return; end
    local cur = map[name];
    local want;
    if (kind == 'self' or slot == 0) then want = 'Adventurer';
    elseif (slot and slot >= 1 and slot <= 5) then want = 'Party ' .. (slot + 1);
    elseif (slot and slot >= 6) then want = 'Ally ' .. (slot - 5);
    end
    if (want) then if (cur ~= want) then map[name] = want; any = true; end return; end
    if (cur == nil and kind == 'pc') then nplayers = nplayers + 1; map[name] = 'Player ' .. nplayers; any = true; end
end

-- the text as drawn: each known name (a whole word) replaced
function D.filter(s)
    if (not D.on or not any or s == nil or s == '') then return s; end
    if (not s:find('%a%a%a')) then return s; end
    for real, alias in pairs(map) do
        if (s:find(real, 1, true)) then s = s:gsub('%f[%a]' .. real .. '%f[%A]', alias); end
    end
    return s;
end

-- may a chat entry be shown ({ ch = ... } from xi_ui_chat)
function D.chat_ok(e)
    if (not D.on or e == nil) then return true; end
    return e.ch == 'battle' or e.ch == 'system';
end
-- a list of { e = entry } rows with the hidden ones left out (the same table while off)
function D.rows(list)
    if (not D.on) then return list; end
    local out = {};
    for _, r in ipairs(list) do if (D.chat_ok(r.e)) then out[#out + 1] = r; end end
    return out;
end

return D;
