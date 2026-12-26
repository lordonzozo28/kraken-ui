-- check_keepout.lua (r17r1, Onzozo 9 Dec: "the time and battery and signal of native iOS covers the party. Can we just
-- move it out?"): on the REAL floating layer, every shape, nothing of ours drawn as a docked element (this frame's
-- elements, the target chips, the fan, the follow chips, the burst nodules' window, the chat drawer's tab and the
-- feather) crosses a place iOS draws over (F.keepout: the inner
-- screen turned, iOS's status items at the top right - see xi_ui_float F.keepout_for). Drawer open / shut,
-- engaged / idle, a full party and an alliance.
--   build/luajit tools/fullui_preview/check_keepout.lua [kraken-ui/ashita]
local STAGE = arg and arg[1] or 'kraken-ui/ashita';
local HERE = (arg and arg[0] or ''):match('^(.*)/') or 'tools/fullui_preview';
local f = assert(io.open(HERE .. '/run.lua', 'rb'));
local src = f:read('*a'); f:close();
local cut = src:find('\n%-+ scenarios\nlocal SC0');
assert(cut, 'check_keepout: run.lua has no scenarios marker to cut at');
local body = [==[
ERRORS = {};
local bad, checks, rects_seen = 0, 0, 0;
local function ok(c, what) checks = checks + 1; if (not c) then bad = bad + 1; io.stdout:write('FAIL ', what, '\n'); end end
local Fl = require('xi_ui_float');
local function cross(a, k) return a[1] < k[1] + k[3] and a[1] + a[3] > k[1] and a[2] < k[2] + k[4] and a[2] + a[4] > k[2]; end
for _, sname in ipairs({ 'cover', 'inner', 'cover_land', 'inner_land' }) do
    local scr = SCREENS[sname];
    for _, drawer in ipairs({ true, false }) do
        for _, st in ipairs({ { 0, 0 }, { 1, 210 } }) do
            for _, ally in ipairs({ false, true }) do
                local o = { name = 'ko', drawer_model = true, float = true };
                MOCK.my_status, MOCK.target_index, MOCK.battle_index = st[1], st[2], (st[1] == 1) and 210 or 0;
                MOCK.solo, MOCK.alliance_on = false, ally;
                Fl.pop, Fl.fan_open = nil, (st[2] ~= 0) or nil;
                Fl.cfg.drawer_open = drawer;
                local cm, g;
                for _ = 1, 4 do cm, g = frame_float(scr, o); end
                local tag = ('%s %s %s%s'):format(sname, drawer and 'drawer' or 'no drawer', (st[1] == 1) and 'engaged' or 'idle', ally and ' alliance' or '');
                local K = Fl.keepout;
                if (sname == 'inner_land') then ok(K ~= nil and #K > 0, tag .. ': a keep-out for the status items'); end
                local all = {};
                for id, r in pairs(Fl.frame_rects or {}) do if (type(r) == 'table' and r[3]) then all[#all + 1] = { r[1], r[2], r[3], r[4], id = tostring(id) }; end end
                for _, r in ipairs(Fl.chip_rects or {}) do all[#all + 1] = { r[1], r[2], r[3], r[4], id = 'chip ' .. tostring(r[5]) }; end
                for _, b in ipairs(Fl.fan_rects or {}) do all[#all + 1] = { b[1], b[2], b[3], b[4], id = 'fan ' .. tostring(b[5]) }; end
                if (Fl.nodule_win) then local n = Fl.nodule_win; all[#all + 1] = { n[1], n[2], n[3], n[4], id = 'burst nodules' }; end   -- (hot-burst) the bands' nodules on the tray's edge
                for _, q in ipairs(require('xi_ui_log').controls or {}) do all[#all + 1] = { q[1], q[2], q[3], q[4], id = 'chat control' }; end   -- (hot-burst) the tab, the feather
                if (sname == 'inner_land' and st[1] == 1) then pcall(save, ('r17r1/keepout_inner_land_%s_%s'):format(drawer and 'drawer' or 'nodrawer', ally and 'ally' or 'party'), scr, cm, g); end
                for _, k in ipairs(K or {}) do
                    for _, a in ipairs(all) do
                        rects_seen = rects_seen + 1;
                        ok(not cross(a, k), ('%s: %s (%d,%d %dx%d) under iOS\'s status items (%d,%d %dx%d)'):format(tag, a.id, a[1], a[2], a[3], a[4], k[1], k[2], k[3], k[4]));
                    end
                end
            end
        end
    end
end
MOCK.alliance_on = false;
ok(#ERRORS == 0, 'no guarded errors: ' .. table.concat(ERRORS, ' | '));
io.stdout:write(('check_keepout: %d checks, %d failed\n'):format(checks, bad));
os.exit(bad == 0 and 0 or 1);
]==];
local chunk = assert(loadstring(src:sub(1, cut) .. body, '=check_keepout'));
arg = { [0] = HERE .. '/run.lua', STAGE, (os.getenv('KO_OUT') or ((os.getenv('TMPDIR') or '/tmp') .. '/fullui_ko')) };
chunk();
