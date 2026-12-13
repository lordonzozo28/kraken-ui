-- replay.lua (heal): session tapes from the phone (xi_ui_tape: config/addons/fullui/tapes/*.lua, copied off it by
-- pull_tapes.sh into tests/fullui_tapes/) replayed headlessly, run by run.lua in REPLAY=<folder or file> mode.
--   For each tape, points along it (its first and last sample, evenly between, and the sample before every error and
--   every mark the player made): the answers in force there (each recorded call answers as the phone saw it; what the
--   tape never saw answers from the preview's fake game), the last packets and chat lines before it fed through Full
--   UI's own handlers. At each point the HUD is drawn; at the first, last and error points every page is opened too
--   (ctx.pages, Status, Party; the Map as its overlay). Four shapes each, through run.lua's machinery: the drawn-error
--   check, the touch-area checks and, with TAPTEST=1, a tap on every control.
--   A tape that cannot be read, a Lua error, a guarded surface failing: a failure. One "FAIL replay: ..." line each.
-- Preview tooling only (never shipped to the phone).
return function (E)
    local MOCK, F, REG, K = E.MOCK, E.F, E.REG, E.K;
    local Fl = require('xi_ui_float');
    local Gm = require('xi_ui_game');
    local T = require('xi_ui_tape');
    local ctx = F.ctx;
    local R = { tapes = {}, points = 0, states = 0, events = 0, ev_seen = {} };
    local store = nil;

    -- the tapes: a file, or every *.lua in a folder (sorted)
    local where = E.dir;
    local files = {};
    if (where:match('%.lua$')) then files[1] = where;
    else
        local p = io.popen('ls "' .. where .. '" 2>/dev/null');
        if (p) then for l in p:lines() do if (l:match('%.lua$')) then files[#files + 1] = where .. '/' .. l; end end p:close(); end
        table.sort(files);
    end
    for _, path in ipairs(files) do
        local tape, err = T.load(path);
        if (not tape) then ERRORS[#ERRORS + 1] = 'replay: ' .. path .. ': unreadable: ' .. tostring(err);
        elseif (#tape.samples == 0) then ERRORS[#ERRORS + 1] = 'replay: ' .. path .. ': no samples';
        else
            tape.name = path:match('([^/]+)%.lua$');
            for k, e in ipairs(tape.events) do e.k = k; end   -- (in time order, the file's order among equals)
            table.sort(tape.events, function (a, b) if (a.t ~= b.t) then return a.t < b.t; end return a.k < b.k; end);
            if (tape.cut) then io.stderr:write('replay: ', tape.name, ': cut short (', tape.cut:sub(1, 80), '): read as far as it goes\n'); end
            R.tapes[#R.tapes + 1] = tape;
        end
    end

    -- answering: G and xi's namespaces answer from the point's store (the fake's own function still runs first)
    local function cur() return store; end
    T.answer(Gm, 'G.', cur);
    for _, ns in ipairs(T.NS) do if (xi and xi[ns]) then T.answer(xi[ns], 'xi.' .. ns .. '.', cur); end end

    local function base()
        MOCK.clock = MOCK.clock + 10;
        if (F.Toast) then F.Toast.queue = {}; end
        Fl.pop, Fl.search, Fl.job_up, Fl.bubbles = nil, nil, false, {};
        Fl.set_moving(nil); Fl.show_menu(nil);
        Fl.cfg.theme = 'dark';
        REG.front, REG.replace, REG.chat_text = nil, nil, nil;
        if (Gm.mobs_invalidate) then Gm.mobs_invalidate(); end
        ctx.casting = {};
        local Pm = package.loaded['xi_ui_map']; if (Pm and Pm.ov) then Pm.ov_close(); end
    end
    -- the point: its answers, then the last 200 events at or before it through Full UI's handlers
    local function at(tape, i)
        base();
        store = T.state_at(tape, i);
        local t = tape.samples[i].t;
        local from = 1;
        local upto = 0;
        for k, e in ipairs(tape.events) do if (e.t <= t) then upto = k; end end
        from = math.max(1, upto - 199);
        for k = from, upto do
            local e = tape.events[k];
            local ok, err = true, nil;
            if (e.kind == 'pkt' and F.on_packet) then ok, err = pcall(F.on_packet, { id = e.a, data = e.b, size = #(e.b or '') });
            elseif (e.kind == 'text' and F.on_text) then ok, err = pcall(F.on_text, { mode = e.a, message = e.b });
            end
            -- (on the phone a handler's error is the addon's error: here a failure, once per event)
            if (not ok and not R.ev_seen[e]) then R.ev_seen[e] = true; ERRORS[#ERRORS + 1] = ('%s: the %s event at %.1f s: %s'):format(tape.name, e.kind, e.t, tostring(err)); end
            R.events = R.events + 1;
        end
    end

    function R.scenarios()
        local list = {};
        local pages = {};
        for name in pairs(ctx.pages or {}) do pages[#pages + 1] = name; end
        for _, name in ipairs({ 'Status', 'Party' }) do if (not (ctx.pages or {})[name]) then pages[#pages + 1] = name; end end
        table.sort(pages);
        for _, tape in ipairs(R.tapes) do
            local n = #tape.samples;
            local pts, why = {}, {};
            local function add(i, w) i = math.max(1, math.min(n, i)); if (not why[i]) then pts[#pts + 1] = i; why[i] = w; end end
            add(1, 'first'); add(n, 'last');
            for k = 1, 5 do add(math.floor(n * k / 6 + 0.5), 'along'); end
            for _, e in ipairs(tape.events) do
                if (e.kind == 'err' or e.kind == 'mark') then
                    local j = 1;
                    for s = 1, n do if (tape.samples[s].t <= e.t) then j = s; end end
                    add(j, e.kind);
                end
            end
            table.sort(pts);
            for _, i in ipairs(pts) do
                R.points = R.points + 1;
                local stem = ('replay/%s/%04d_%s'):format(tape.name, i, why[i]);
                list[#list + 1] = { name = stem .. '_hud', float = true, frames = 3, drawer_model = true, replay = true,
                    setup = function () at(tape, i); end };
                if (why[i] ~= 'along') then
                    for _, page in ipairs(pages) do
                        list[#list + 1] = { name = stem .. '_' .. page:lower():gsub('%W', '_'), float = true, frames = 3, drawer_model = true, replay = true,
                            setup = function () at(tape, i); Fl.open(page, ctx); end,
                            teardown = function () Fl.pop = nil; end };
                    end
                end
            end
        end
        R.states = #list;
        return list;
    end

    function R.finish()
        store = nil;
        local uniq, was = {}, {};
        for _, e in ipairs(ERRORS) do if (not was[e]) then was[e] = true; uniq[#uniq + 1] = e; end end
        -- tests/fullui_tapes/known.txt: failures already reported to their lane (a plain substring a line, # comments);
        -- listed as KNOWN, never failing the run; anything else fails
        local known = {};
        local kf = io.open((where:match('%.lua$') and where:match('^(.*)/') or where) .. '/known.txt', 'r');
        if (kf) then for l in kf:lines() do if (l ~= '' and not l:match('^#')) then known[#known + 1] = l; end end kf:close(); end
        local bad, nknown = {}, 0;
        for _, e in ipairs(uniq) do
            local k = false;
            for _, s in ipairs(known) do if (e:find(s, 1, true)) then k = true; end end
            if (k) then nknown = nknown + 1; io.stdout:write('KNOWN replay: ', e, '\n'); else bad[#bad + 1] = e; io.stdout:write('FAIL replay: ', e, '\n'); end
        end
        uniq = bad;
        io.stdout:write(('replay: %d tapes, %d points, %d states x 4 shapes, %d events fed, %d answers from the tapes, %d taps, %d failures, %d known\n'):format(
            #R.tapes, R.points, R.states, R.events, T.answered or 0, TAPS or 0, #uniq, nknown));
        if (#R.tapes == 0) then io.stdout:write('replay: no tapes in ', where, '\n'); end
        os.exit(#uniq > 0 and 1 or 0);
    end
    return R;
end
