--[[ xi_ui_router.lua: the one way every game window reaches a page (docs: "Full UI menu router: architecture note").

Onzozo: "can't you make like a wrapper layer that takes the incoming packet based on context or origination or some sort
of structure and route it properly to a display?" and "not the hand-built approach but the strategic long term goal
that will allow us to handle all edge cases".

Four layers:
  1 model     R.model(): the game's open windows, front first, each
                { name, short, n, cursor, scroll, value, input, items = { { item, x0, y0, x1, y1, text, grey, cursor } },
                  texts = { { x, y, s } } }      -- texts: what the window paints outside its items (title, question)
              From the host's xi.ui.model() when it exists (the text tap: every string the game paints, by window).
              Until then a shim over xi.ui.items (the front window only, text = its fixed caption or nil).
  2 classify  R.classify(win): an archetype from the window's STRUCTURE, never its name:
                list | grid | confirm | number | entry | info
  3 route     R.route(win): { how, arch, known, n, why }
                how = 'override'  a registered hand-built page takes it (R.register)
                      'page'      the archetype page, every row with its real text
                      'original'  the game's own window as it is (the never-leak rule: a row without real text is
                                  never drawn as "Choice N")
  4 overrides R.register(id, { names = { short... } | match = function (win), ok = function (win) })
              An override whose ok() is false (no data, an error) falls through to 2 and 3.

R.record writes each window's model and route to fullui.log once a session ("router: ..."), the lines the gallery's
fixtures and the coverage count are made from. No packets are read, built or sent here. --]]
local R = {};

R.overrides = {};      -- id -> { names = { [short] = true }, match =, ok = }
R.order = {};          -- ids in the order registered (the first that matches wins)
R.said = {};           -- record: once a session per window signature
R.sim = nil;           -- the previews: a model (a list of windows) in place of the host's
R.stats = { windows = 0, page = 0, original = 0, override = 0 };

local CANCEL = { no = true, cancel = true, decline = true, quit = true, wait = true, back = true, exit = true, ['never mind'] = true };

function R.short(name) return (tostring(name or ''):gsub('^menu%s+', ''):gsub('%s+$', '')):lower(); end

local function text_of(v)
    if (type(v) ~= 'string') then return nil; end
    v = v:gsub('^%s+', ''):gsub('%s+$', '');
    if (v == '') then return nil; end
    if (v:find('\239\191\189', 1, true)) then return nil; end   -- (U+FFFD: a glyph the host could not read; a part-read row is a missing row)
    return v;
end

-- one window of the host's own shape (xi.ui.items: name, kind, pager, question, value, rows) as a model window
function R.from_items(t, name)
    t = t or {};
    local win = { name = tostring(t.name or name or ''), n = #t, items = {}, texts = {}, value = t.value, pager = t.pager == true,
        input = t.input == true, shim = true };
    win.short = R.short(win.name);
    for k, r in ipairs(t) do
        win.items[k] = { item = r.item or k, x0 = r.x0 or 0, y0 = r.y0 or 0, x1 = r.x1 or 0, y1 = r.y1 or 0,
            text = text_of(r.text) or text_of(r.cap), grey = r.grey == true, cursor = r.cursor == true };
        if (r.cursor) then win.cursor = k; end
    end
    local q = text_of(t.question);
    if (q) then win.texts[1] = { s = q }; end
    return win;
end

-- a model window in the host's older shape (xi.ui.items'), for the pages that read that
function R.to_items(win)
    local t = { name = win.name, value = win.value, pager = win.pager, input = win.input,
        question = win.texts and win.texts[1] and win.texts[1].s or '' };
    for k, it in ipairs(win.items or {}) do
        t[k] = { item = it.item, cap = it.text or '', x0 = it.x0, y0 = it.y0, x1 = it.x1, y1 = it.y1, cursor = it.cursor == true, grey = it.grey };
    end
    return t;
end

-- the open windows, front first (never nil; an empty list: no game window is open)
function R.model()
    if (R.sim) then return R.sim; end
    local ui = xi and xi.ui;
    if (ui and ui.model) then
        local ok, m = pcall(ui.model);
        if (ok and type(m) == 'table') then
            if (m.name ~= nil or m.items ~= nil) then m = { m }; end   -- (one window given bare: the list of one)
            for _, w in ipairs(m) do
                w.short = R.short(w.name); w.items = w.items or {}; w.texts = w.texts or {}; w.n = w.n or #w.items;
                for k, it in ipairs(w.items) do it.text = text_of(it.text); if (it.cursor) then w.cursor = k; end end
                local keep = {};   -- (a line with a glyph the host could not read is not shown)
                for _, t in ipairs(w.texts) do t.s = text_of(t.s); if (t.s) then keep[#keep + 1] = t; end end
                w.texts = keep;
            end
            return m;
        end
    end
    if (ui and ui.items) then
        local ok, t = pcall(ui.items);
        if (ok and type(t) == 'table' and (t.name or '') ~= '') then return { R.from_items(t) }; end
    end
    return {};
end

-- how many columns the items stand in (their left edges, 6 units apart or more)
function R.columns(win)
    local xs = {};
    for _, it in ipairs(win.items or {}) do
        local seen = false;
        for _, x in ipairs(xs) do if (math.abs(x - it.x0) < 6) then seen = true; break; end end
        if (not seen) then xs[#xs + 1] = it.x0; end
    end
    return math.max(1, #xs);
end

function R.classify(win)
    local n = #(win.items or {});
    if (win.input) then return 'entry'; end
    if (n == 0) then
        local s = win.short or '';
        if (win.value ~= nil or s:find('num', 1, true) or s:find('cnt', 1, true) or s:find('qty', 1, true)) then return 'number'; end
        return 'info';
    end
    if (n <= 3) then
        for _, it in ipairs(win.items) do if (it.text and CANCEL[it.text:lower()]) then return 'confirm'; end end
    end
    if (n >= 4 and R.columns(win) >= 2) then return 'grid'; end
    return 'list';
end

-- rows with their real text, of how many
function R.known(win)
    local k = 0;
    for _, it in ipairs(win.items or {}) do if (it.text) then k = k + 1; end end
    return k, #(win.items or {});
end

function R.register(id, o)
    o = o or {};
    local names = {};
    for _, s in ipairs(o.names or {}) do names[R.short(s)] = true; end
    if (R.overrides[id] == nil) then R.order[#R.order + 1] = id; end
    R.overrides[id] = { names = names, match = o.match, ok = o.ok };
end

function R.override(win)
    for _, id in ipairs(R.order) do
        local o = R.overrides[id];
        local hit = o.names[win.short or ''] == true;
        if (not hit and o.match) then local ok, v = pcall(o.match, win); hit = ok and v == true; end
        if (hit) then
            if (o.ok == nil) then return id; end
            local ok, v = pcall(o.ok, win);
            if (ok and v ~= false) then return id; end
        end
    end
    return nil;
end

--[[ route: what this window becomes. opts.fill(win): a caller's own knowledge of the rows' text applied first (the
     world sheet's filled digits, a page's packet data), so a row it can name is not counted unknown. --]]
function R.route(win, opts)
    if (opts and opts.fill) then pcall(opts.fill, win); end
    local arch = R.classify(win);
    local known, n = R.known(win);
    local id = R.override(win);
    local out = { arch = arch, known = known, n = n };
    if (id) then out.how, out.id, out.why = 'override', id, 'a page of ours';
    elseif (n == 0) then
        -- a number is ours with the game's own keys; a window with nothing to list is the game's own picture
        if (arch == 'number' or arch == 'entry') then out.how, out.why = 'page', 'no rows needed';
        else out.how, out.why = 'original', 'nothing to list'; end
    elseif (known == n) then out.how, out.why = 'page', 'every row has its text';
    else out.how, out.why = 'original', ('%d of %d rows have no text'):format(n - known, n); end
    return out;
end

-- once a session a window and its shape: the route, then the model (the gallery's fixtures are made from these)
function R.record(flog, win, route)
    if (type(flog) ~= 'function') then return; end
    local key = (win.short or '') .. '#' .. tostring(#(win.items or {})) .. '#' .. tostring(route.how) .. '#' .. tostring(route.known);
    if (R.said[key]) then return; end
    R.said[key] = true;
    local st = R.stats;
    st.windows = st.windows + 1; st[route.how] = (st[route.how] or 0) + 1;
    flog(('router: %s arch %s -> %s%s (%d of %d rows with text; %s)%s'):format(win.short ~= '' and win.short or '?', route.arch, route.how,
        route.id and (' ' .. route.id) or '', route.known, route.n, route.why, win.shim and ' [captions only: no text tap yet]' or ''));
    for i, it in ipairs(win.items or {}) do
        if (i > 40) then flog(('router:   ... %d more'):format(#win.items - 40)); break; end
        flog(('router:   item %s rect %s,%s-%s,%s text "%s"%s%s'):format(tostring(it.item), tostring(it.x0), tostring(it.y0), tostring(it.x1), tostring(it.y1),
            it.text or '', it.cursor and ' (cursor)' or '', it.grey and ' (grey)' or ''));
    end
    for _, t in ipairs(win.texts or {}) do flog(('router:   text "%s"'):format(tostring(t.s))); end
end

-- a window the host itself replaced with a page of ours (its replace list: xi.ui.lifted's page): counted with the rest
function R.note(flog, front, page)
    local key = R.short(front) .. '#host#' .. tostring(page);
    if (R.said[key]) then return; end
    R.said[key] = true;
    R.stats.windows = R.stats.windows + 1; R.stats.override = (R.stats.override or 0) + 1;
    if (type(flog) == 'function') then flog(('router: %s -> override %s (the host\'s replace list)'):format(R.short(front), tostring(page))); end
end

return R;
