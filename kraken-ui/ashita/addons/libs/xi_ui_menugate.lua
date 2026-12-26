--[[ xi_ui_menugate.lua (r17n; r17o: the one rule for NPC event menus, the host's own card included): the game's own
menu with the docked cluster is the default for every selection menu.

r17o: every NPC event menu (rows the game letters from the event's message) is the game's own window by default; the host
draws no card of it either (modern.c ev_native) unless this module says card for it (xi.ui.menu_card) - and that only
under /fullui menus auto (Float.cfg.menus == 'auto', saved), with every row read strictly and held still. MG.sync is
called every frame (xi_ui_float claim_sync): the one place that decides, for the host and for Full UI's own pages.

Onzozo, 2026-12-09: "menus that were selection based ... stay original menu with the up and down OK button on the right
hand side? I think that's a nice simple fix for a lot of stuff because it works and it doesn't cover the menu."

A selection menu (a window with rows) gets our own card or named list only while ALL of these hold:
  * every row is read strictly: its text real (no U+FFFD, no "Choice N"), none named through the loose match
  * the row count is the game's
  * the read has held still: the same rows for MG.STABLE_FRAMES frames and MG.STABLE_S seconds
Until then nothing of ours is drawn over it (at most MG.GIVE_UP_S); a menu that never gets there is the game's.
Once our card is up, any of them failing (the rows flicker, change, a read fails) switches it ONCE to the game's own
window and the cluster, and it stays there until that menu closes: no back and forth within one menu.
Kept native always: Home Points and Survival Guides (Onzozo: "let's not worry about the teleports"), and every menu when
/fullui menus native (Float.cfg.menus == 'native', saved). Each menu kept native is one line of fullui-fallbacks.log
(kind 'native', the menu and why), once per menu opened, so the menus worth naming later can be seen.
Hand-built pages of ours (Job Change, the world's sheets, shops) are not selection menus read from the screen: not here.

  MG.decide(key, rows, n_game, now, extra) -> 'card' | 'wait' | 'native', why
     key     the menu's identity while it is open (its short name and the window); a new key is a new menu
     rows    { text... } the rows as our card would show them (nil / '' a row not read)
     n_game  how many rows the game's window has
     extra   { loose = true } (a row named loosely), { always = 'why' } (keep native, e.g. a Home Point)
  MG.mode()  'auto' | 'native'
  MG.clear() the menu closed --]]
local MG = {};
MG.STABLE_FRAMES = 4;
MG.STABLE_S = 0.25;
MG.GIVE_UP_S = 1.0;
MG.cur = nil;        -- { key, since, sig, sig_t, frames, card, native }
MG.log = {};         -- the previews: the reasons logged (and the fallbacks log on the phone)
MG.flog = nil;

local function FB() local ok, m = pcall(require, 'xi_ui_fallback'); return ok and type(m) == 'table' and m or nil; end

-- (r17o) 'native' unless /fullui menus auto: the game's own menus are the default
function MG.mode()
    local ok, F = pcall(require, 'xi_ui_float');
    if (ok and type(F) == 'table' and F.cfg and F.cfg.menus == 'auto') then return 'auto'; end
    return 'native';
end

function MG.clear() MG.cur = nil; end

local function latch(c, why)
    c.native = why;
    MG.log[#MG.log + 1] = { key = c.key, why = why };
    if (MG.flog) then pcall(MG.flog, ('menus: %s kept as the game\'s own window and the cluster (%s)'):format(tostring(c.key), why)); end
    local fb = FB();
    if (fb and fb.note) then pcall(fb.note, 'native', c.name or c.key, why); end
    return 'native', why;
end

function MG.decide(key, rows, n_game, now, extra)
    extra = extra or {};
    local c = MG.cur;
    if (c == nil or c.key ~= key) then
        c = { key = key, name = extra.name, since = now, sig = nil, sig_t = now, frames = 0, card = false, native = nil };
        MG.cur = c;
    end
    if (c.native) then return 'native', c.native; end
    if (extra.always) then return latch(c, extra.always); end
    if (MG.mode() == 'native') then return latch(c, 'the default (/fullui menus auto for cards)'); end
    -- strict: every row read, none loose, as many as the game's
    local why;
    rows = rows or {};
    if (extra.loose) then why = 'a row named through other text (loose match)';
    elseif (#rows ~= (n_game or #rows)) then why = ('%d rows read, the game has %d'):format(#rows, n_game or -1);
    else
        for i, t in ipairs(rows) do
            if (type(t) ~= 'string' or t == '' or t:find('\239\191\189', 1, true) or t:match('^Choice %d+$')) then why = ('row %d not read'):format(i); break; end
        end
    end
    if (why) then
        if (c.card) then return latch(c, why .. ' while our card was up'); end
        if (now - c.since >= MG.GIVE_UP_S) then return latch(c, why); end
        c.sig, c.sig_t, c.frames = nil, now, 0;
        return 'wait', why;
    end
    local sig = table.concat(rows, '\n');
    if (c.sig ~= sig) then
        if (c.card) then return latch(c, 'its rows changed while our card was up'); end
        c.sig, c.sig_t, c.frames = sig, now, 0;
    end
    c.frames = c.frames + 1;
    if (c.card) then return 'card'; end
    if (c.frames >= MG.STABLE_FRAMES and now - c.sig_t >= MG.STABLE_S) then c.card = true; return 'card'; end
    if (now - c.since >= MG.GIVE_UP_S) then return latch(c, 'its rows never held still'); end
    return 'wait', 'settling';
end

-- (r17o) what this menu is now, without counting a frame: 'card' | 'native' | 'wait' (nil: not this menu)
function MG.verdict(key)
    local c = MG.cur;
    if (c == nil or c.key ~= key) then return nil; end
    return c.native and 'native' or (c.card and 'card' or 'wait');
end

-- (r17o) the one per-frame decision for an NPC event menu in front (m: the host's reading of it, xi.ui.event_menu; nil
-- when it named none). Tells the host: menu_card(short) for our card, else the game's own window (game_draws).
-- Returns the verdict. ui: xi.ui; pass: function (short) handing the window to the game ('' ends it)
MG.card_name = nil;
function MG.sync(key, short, m, ui, pass, now, extra)
    local rows, n = {}, 0;
    if (m and m.options) then
        n = #m.options;
        for k, o in ipairs(m.options) do rows[k] = (o.known ~= false) and o.text or ''; end
    end
    extra = extra or {};
    if (m and m.loose) then extra.loose = true; end
    local how = MG.decide(key, rows, (m and n > 0) and n or -1, now, extra);
    local want = (how == 'card') and short or '';
    if (MG.card_name ~= want) then
        MG.card_name = want;
        if (ui and ui.menu_card) then pcall(ui.menu_card, want); end
    end
    if (how == 'native' and pass) then pass(short); end
    return how;
end

return MG;
