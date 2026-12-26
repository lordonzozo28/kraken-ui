-- content_fixture.lua (fullui-sortie): a Sortie run half done, for the gallery's content states and check_content.lua.
-- No files are read or written (Ct.sim_store); the radar, bag 3 and the key items are Ct.sim's.
local X = {};

X.radar = { list = {
    { idx = 901, name = 'Diaphanous Device #B', kind = 'npc', dist = 12.4, dx = 8, dy = 9 },
    { idx = 902, name = 'Diaphanous Bitzer #B', kind = 'npc', dist = 31.0, dx = -20, dy = 23 },
    { idx = 903, name = 'Gate #B3', kind = 'npc', dist = 18.2, dx = 18, dy = -2 },
    { idx = 904, name = 'Biune Porxie', kind = 'mob', dist = 41.5, dx = 30, dy = 28 },
    { idx = 905, name = 'Biune Elemental', kind = 'mob', dist = 9.0, dx = 4, dy = -8 },
    { idx = 906, name = 'Biune Umbril', kind = 'mob', dist = 14.0, dx = -10, dy = -9 },
    { idx = 907, name = 'Biune Elemental', kind = 'mob', dist = 22.0, dx = -15, dy = 16 },
} };
X.temp = { { name = "Obsid. Wing" }, { name = "Ra'Kaznar key #A" }, { name = "Ra'Kaznar plate #A" }, { name = "Ra'Kaznar metal #A" }, { name = "Ra'Kaznar sheet #A" } };
X.lines = {
    'Onzozo received 42 gallimaufry for a total of 81234.',
    'Onzozo received 100 gallimaufry for a total of 81334.',
    'Onzozo received 500 gallimaufry for a total of 81834.',
    'Ally received 500 gallimaufry for a total of 9001.',
    "You obtain the temporary item: Ra'Kaznar shard #A!",
    "You lose the temporary item: Ra'Kaznar shard #A.",
    '#A treasure coffer status report: 6/7 #?: 1/4.',
    '#B treasure coffer status report: 2/7 #?: 1/4.',
};

function X.start(Ct)
    Ct.reset();
    local okPc, Pc = pcall(require, 'xi_pg_content'); if (okPc and type(Pc) == 'table') then Pc.armed = nil; end
    Ct.sim_store = { v = Ct.VERSION, runs = {}, last = {}, marks = {} };
    Ct.sim = { zone = 133, temp = X.temp, radar = X.radar, people = { me = { x = 100, y = -50, z = 0 }, list = {} }, ki = {} };
    Ct.load('Onzozo');
    Ct.zone_changed(133, "Outer Ra'Kaznar [U2]", os.time() - 1250);
    Ct.tick({ party = { { name = 'Onzozo', zone = 133 } } }, 1000);
    for _, l in ipairs(X.lines) do Ct.on_text(121, l, 'Onzozo'); end
    Ct.toggle('Bc2');
    return Ct.active();
end
-- outside: in Kamihr Drifts, the last run 6 h ago, the Transposer near
function X.outside(Ct)
    Ct.reset();
    local okPc, Pc = pcall(require, 'xi_pg_content'); if (okPc and type(Pc) == 'table') then Pc.armed = nil; end
    Ct.sim_store = { v = Ct.VERSION, runs = {}, marks = {}, ruspix = { s = 14400, at = os.time() },
        last = { sortie = { t0 = os.time() - 6 * 3600, left = os.time() - 5 * 3600, gained = 21450, done = 34 } } };
    Ct.sim = { zone = 267, zone_name = 'Kamihr Drifts', temp = {}, ki = { { name = "Dull Ra'Kaznarian plate" } },
        radar = { list = { { idx = 77, name = 'Diaphanous Transposer', kind = 'npc', dist = 6.2, dx = 3, dy = 5 } } },
        people = { me = { x = 0, y = 0, z = 0 }, list = {} } };
    Ct.load('Onzozo');
    Ct.tick({ party = { { name = 'Onzozo', zone = 267 } } }, 1000);
end
function X.stop(Ct)
    Ct.sim, Ct.sim_store = { zone = 230 }, nil;   -- (r17h) back outside: the mock party's zone 133 would start a run
    Ct.reset();
end
return X;
