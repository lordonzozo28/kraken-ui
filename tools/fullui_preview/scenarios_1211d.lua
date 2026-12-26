-- scenarios_1211d.lua (fullui-1211d-polish): the states of the 12-11d polish round, each one of Onzozo's rough edges.
--   p1211d/magic_trusts     Magic > Trusts: every trust its own picture (trustsets' portraits by name; a job badge or
--                           the role's picture where none), never the one shared spell picture
--   p1211d/tray_items       Edit tray > Items: the real item icons (the game's), long names on two lines, never cut
--   p1211d/status_names     the HUD's effects and a member's Status list: the game's own names (580 is "Haste"), an id
--                           the game's table has no name for (700) shows its picture alone, never "Status 700"
--   p1211d/mappage_finding_* the Map overlay's first look, before it knows the area: one centred line, no controls
--   p1211d/party            the Party page: real content only (no hint lines, no "Pulling <t>" phrase)
-- Each state's promise is checked on what it drew (sc.items_check, run.lua's per-state hook): CHECKS below.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local G = require('xi_ui_game');
    local ctx = F.ctx;
    local A = require('xi_ui_actions');
    local Ty = require('xi_pg_tray');
    local Grp = require('xi_ui_group');
    local MapP = require('xi_ui_map');
    P1211D = P1211D or {};   -- (the checks' counts: proof they ran)
    local list = {};
    local function base(opts)
        opts = opts or {};
        MOCK.clock = MOCK.clock + 10;
        MOCK.solo = opts.party ~= true;
        MOCK.alliance_on = false;
        MOCK.my_status = 0;
        MOCK.target_index = opts.target or 0;
        MOCK.castpct, MOCK.pool_on = nil, false;
        MOCK.buffs = opts.buffs or { 33, 40, 41, 43, 42, 612, 580, 71 };
        if (F.Toast) then F.Toast.queue = {}; end
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.theme = 'dark';
        REG.trusts = false;
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        if (G.mobs_invalidate) then G.mobs_invalidate(); end
        ctx.casting = {};
    end
    local CHECKS = {};
    local function add(stem, setup, extra)
        local sc = { name = 'p1211d/' .. stem, float = true, frames = 3, drawer_model = true, setup = setup, p1211d = stem };
        for k, v in pairs(extra or {}) do sc[k] = v; end
        local key = stem:match('^mappage_finding') and 'map' or stem;
        if (CHECKS[key] or CHECKS[stem]) then sc.items_check = function (c) return (CHECKS[stem] or CHECKS[key])(c, sc); end; end
        list[#list + 1] = sc;
    end
    local function texts(cmds) local t = {}; for _, c in ipairs(cmds) do if (c[1] == 'text') then t[#t + 1] = { s = tostring(c[5]), x = c[2][1], y = c[2][2], size = c[3] }; end end return t; end
    local function images(cmds) local t = {}; for _, c in ipairs(cmds) do if (c[1] == 'image') then t[#t + 1] = { ref = c[2], x = c[3][1], y = c[3][2], x1 = c[4][1], y1 = c[4][2] }; end end return t; end
    -- every promise is a line in CHECKS[stem](c): c.err(text) on a broken one
    -- 1: each trust row's picture is its own (no two trusts the same picture); Shantotto and Shantotto II two rows
    CHECKS.magic_trusts = function (c)
        local _, _, secs_ = A.Magic.rows(F.ctx);
        local rows = {};
        for _, sec in ipairs(secs_) do for _, r in ipairs(sec.rows) do if (r.spell) then rows[#rows + 1] = r; end end end   -- (curate 2: the Saved sets rows are not spells)
        local names = {};
        for _, r in ipairs(rows) do names[r.spell.name] = true; if (r.pic == nil) then c.err(r.spell.name .. ': a trust row with no picture of its own'); end end
        if (not (names['Shantotto'] and names['Shantotto II'])) then c.err('Shantotto and Shantotto II not two rows (a trust taken as a tier)'); end
        local tx, im = texts(c.cmds), images(c.cmds);
        local seen, n = {}, 0;
        for _, t in ipairs(tx) do
            if (names[t.s]) then
                for _, i in ipairs(im) do
                    if (i.x1 <= t.x and i.y <= t.y + 20 and i.y1 >= t.y and tostring(i.ref):find('portraits/')) then
                        if (seen[i.ref] and seen[i.ref] ~= t.s) then c.err(t.s .. ' and ' .. seen[i.ref] .. ': the same picture'); end
                        seen[i.ref] = t.s; n = n + 1;
                    end
                end
            end
        end
        if (n == 0) then c.err('no trust portrait drawn'); end
        P1211D.trusts = (P1211D.trusts or 0) + n;
    end
    -- 2: the Items section: the game's icons, and no item name cut ("..."); two lines allowed
    CHECKS.tray_items = function (c)
        local tx, im = texts(c.cmds), images(c.cmds);
        local items = 0;
        for _, i in ipairs(im) do if (tostring(i.ref):find('^ITEM:')) then items = items + 1; end end
        local names, shown = {}, 0;
        for _, s in ipairs(Ty.sections(F.ctx)) do if (s.name == 'Items') then for _, it in ipairs(s.items) do names[#names + 1] = it.name; end end end
        for _, t in ipairs(tx) do for _, nm in ipairs(names) do if (t.s == nm or (#t.s >= 4 and nm:sub(1, #t.s) == t.s)) then shown = shown + 1; break; end end end
        if (shown > 0 and items == 0) then c.err('no item icon of the game\'s drawn in the Items section'); end   -- (a short screen shows no list: nothing to check)
        for _, t in ipairs(tx) do
            if (t.s:sub(-3) == '...') then
                local pre = t.s:sub(1, -4);
                for _, nm in ipairs(names) do if (#pre > 0 and nm:sub(1, #pre) == pre) then c.err(('"%s" cut to "%s"'):format(nm, t.s)); break; end end
            end
        end
        P1211D.items = (P1211D.items or 0) + items;
    end
    -- 3: never "Status N"; the game's name for 580 (Haste); no name for 700
    local function no_status_n(c)
        for _, t in ipairs(texts(c.cmds)) do if (t.s:find('Status %d+') or t.s:find('effect %d+')) then c.err('"' .. t.s .. '" drawn'); end end
        if (G.buff_name(580) ~= 'Haste') then c.err('580 is not the game\'s "Haste": ' .. tostring(G.buff_name(580))); end
        if (G.buff_name(700) ~= nil) then c.err('700 has a name: ' .. tostring(G.buff_name(700))); end
        local BN = require('xi_buff_names');   -- the game's table as read (DAT 55732): its ends and its holes
        if (BN.name(0) ~= 'KO' or BN.name(612) ~= 'Colure Active' or BN.name(255) ~= nil or BN.name(514) ~= nil or BN.LAST ~= 635 or BN.name(636) ~= nil) then
            c.err('xi_buff_names is not the game\'s table as read'); end
        P1211D.status = (P1211D.status or 0) + 1;
    end
    CHECKS.status_names = no_status_n;
    CHECKS.status_member = function (c)
        no_status_n(c);
        local haste = false;
        for _, t in ipairs(texts(c.cmds)) do if (t.s == 'Haste') then haste = true; end end
        if (not haste) then c.err('the member\'s 580 not shown as Haste'); end
        for _, t in ipairs(texts(c.cmds)) do if (t.s:find('^Times with')) then c.err('the hint line "' .. t.s .. '" drawn'); end end
    end
    -- 4: the first look: one centred state inside the picture's place, its line within it; the panel without zoom, the
    -- location button or the size
    CHECKS.map = function (c, sc)
        local st = MapP.state_drawn;
        local L = MapP.ov_rects;
        if (st == nil or st.title ~= 'Finding where you are') then c.err('no "Finding where you are" state drawn'); return; end
        local mr = L and L.map;
        if (mr) then
            local cy = st.y + st.h * 0.5;
            if (math.abs(cy - (mr[2] + mr[4] * 0.5)) > 2 or math.abs(st.x - mr[1]) > 0.5) then c.err('the state not centred in the map\'s place'); end
            for _, t in ipairs(texts(c.cmds)) do
                if (t.s == 'Finding where you are' or t.s:find('^Finding')) then
                    if (t.y < mr[2] or t.y + t.size > mr[2] + mr[4]) then c.err('the line outside the map\'s place'); end
                end
            end
        end
        if (sc.p1211d:find('panel')) then
            local b = MapP.ov_btn or {};
            if (not MapP.ov_nomap or b.minus or b.plus or b.centre) then c.err('zoom / location drawn with no map'); end
            if (not (b.nearby and b.game and b.size and b.close)) then c.err('Nearby, Map options, size and Close not all there'); end
            if (MapP.ov_rects.btn ~= b) then c.err('the buttons drawn are not the ones published (P.ov_rects.btn)'); end
        end
        P1211D.map = (P1211D.map or 0) + 1;
    end
    -- 5: the Party page: no hint lines, no raw <t>
    CHECKS.party = function (c)
        for _, t in ipairs(texts(c.cmds)) do
            if (t.s:find('<t>') or t.s:find('^Change them') or t.s:find('^A coloured button') or t.s:find('^Release asks')) then c.err('"' .. t.s .. '" drawn'); end
        end
        for _, p in ipairs(Grp.phrases({ phrases = { 'Ready', 'Pulling <t>', 'Hi' } })) do if (p:find('<t>')) then c.err('a saved "' .. p .. '" kept'); end end
        P1211D.party = (P1211D.party or 0) + 1;
    end

    -- 1. Magic > Trusts: the mock's three trusts and six more (one with no picture at all: Noillurie)
    local MORE = { [899] = 'Ayame (UC)', [900] = 'Shantotto II', [979] = "Selh'teus", [942] = 'Noillurie', [904] = 'Valaineral', [970] = 'Lion II' };
    local Tr = require('xi_ui_trusts');
    local function sp(name, id)
        local lv = {}; for j = 1, 24 do lv[j] = -1; end
        return { Name = { name, name }, Type = 8, ManaCost = 0, Targets = 1, LevelRequired = lv, Index = id };
    end
    add('magic_trusts', function ()
        base();
        for id, n in pairs(MORE) do MOCK.SPELLS[id] = sp(n, id); end
        Tr.DATA = { trusts = { { name = 'Kupipi', job = 'WHM', role = 'healer', icon = 'kupipi' }, { name = 'Joachim', job = 'BRD', role = 'support', icon = 'joachim' } } };
        Tr.flush();
        if (A.flush) then A.flush(); end
        A.Magic.kind = 8; A.Magic.open = nil;
        Fl.open('Magic', ctx);
    end, { teardown = function ()
        Fl.pop = nil; for id in pairs(MORE) do MOCK.SPELLS[id] = nil; end
        Tr.DATA = nil; Tr.flush(); if (A.flush) then A.flush(); end A.Magic.kind = nil;
    end });

    -- 2. Edit tray, its Items section (the mock's usable items, long names among them)
    add('tray_items', function ()
        base();
        Fl.open('Tray', ctx);
        local secs = Ty.sections(ctx);
        for i, s in ipairs(secs) do if (s.name == 'Items') then Ty.sec = i; end end
        Ty.page = 1;
    end, { teardown = function () Fl.pop = nil; Ty.sec, Ty.page = 1, 1; end });

    -- 3. effects: the HUD with 580 (the game's "Haste") and 700 (no name in the game's table), a member's Status list
    add('status_names', function () base({ buffs = { 33, 40, 580, 700, 71, 41 }, target = 210, party = true }); end, { real_band = true });
    add('status_member', function ()
        base({ party = true });
        MOCK.party_icons = MOCK.party_icons or {};
        MOCK._icons0 = MOCK.party_icons[0x10003];
        MOCK.party_icons[0x10003] = { 40, 580, 700, 41 };
        Grp.invalidate();
        Fl.open('Party', ctx);
        if (ctx.pages.Party and ctx.pages.Party.open_member) then ctx.pages.Party.open_member('Torvin'); end
    end, { teardown = function () Fl.pop = nil; MOCK.party_icons[0x10003] = MOCK._icons0; if (ctx.pages.Party) then ctx.pages.Party.view = nil; end Grp.invalidate(); end });

    -- 4. the Map overlay's first look: no area known yet (the first 3 s), mini and panel
    for _, mode in ipairs({ 'mini', 'panel' }) do
        add('mappage_finding_' .. mode, function ()
            base({ target = 210, party = true });
            MapP.tab = 1; MapP.v = { key = nil, cx = 256, cy = 256, follow = true };
            MapP.sim_map = nil;
            MapP.sim_people = { me = { idx = 1, x = 0, y = 0, z = 0, yaw = 0 }, list = {} };
            MapP.ov_open(ctx, mode);
        end, { teardown = function () MapP.sim_people = nil; if (MapP.ov) then MapP.ov_close(); end end });
    end

    -- 5. the Party page in a party of five
    add('party', function () base({ party = true }); Grp.invalidate(); Fl.open('Party', ctx); end, { teardown = function () Fl.pop = nil; end });
    return list;
end
