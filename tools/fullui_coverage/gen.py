"""gen.py (r17f): the 184 windows of generated/fullui_names.inc, each with how Full UI handles it, as the table in
docs/fullui-coverage.md (between its GEN markers). Run from the repo root: python3 tools/fullui_coverage/gen.py

Status, from the code as it stands (host/modern.c FU_REPLACE, fu_classic_hidden; xi_ui_generic.lua):
  Native        - one of Full UI's own pages replaces it (FU_REPLACE), or it is a short choice (3 items or fewer)
                  the host draws as Full UI's alert card
  Generic list  - more than 3 items, every one with a fixed caption: the safety net's list, rows by name
  Original shown - the rows have no fixed caption past the first few (a list of things: items, names, results):
                  the safety net's list still taps, but its rows read "Choice N" - "Show original" is how they are read
A window not in the table at all is Unknown (its name and item count go to fullui.log the first time it shows)."""
import re, collections, sys

REPLACE = {'inventor': 'Bags', 'menuwind': 'Menu', 'equip': 'Equipment', 'mgcmenu': 'Magic', 'magic': 'Magic',
           'abimenu': 'Abilities', 'abiselec': 'Abilities', 'ability': 'Abilities', 'playermo': 'Actions', 'attackmo': 'Actions'}
# (r17f) windows a Full UI sheet now draws in place (claimed by name): exact name -> how
COVERED = {'jobchang': 'our job change panel (claimed)', 'jobcselu': 'our job change panel (claimed; Back)',
           'shopmain': 'our shop sheet (xi_ui_shop)', 'shopbuy': 'our shop sheet (xi_ui_shop)', 'shopsell': 'our shop sheet (xi_ui_shop)',
           'guildsho': 'our shop sheet (xi_ui_shop)', 'trade': 'our trade sheet (xi_ui_trade; OK asks first)',
           'delivery': 'our delivery box sheet (xi_ui_post)', 'post': 'our delivery box sheet (xi_ui_post)',
           'auc1': 'our auction house sheet (xi_ui_auction)'}
# (r17f) the world-windows thread's sheets: every window in xi_ui_world's W.FAMILY (read from the file, so the doc
# follows the code)
def world_family(path='kraken-ui/ashita/addons/libs/xi_ui_world.lua'):
    try:
        src = open(path).read()
    except OSError:
        return {}
    a = src.index('W.FAMILY = {'); b = src.index('};', a)
    return dict(re.findall(r'(\w+) = \'(\w+)\'', src[a:b]))
WORLD = world_family()
for _n, _fam in WORLD.items():
    COVERED.setdefault(_n, 'our world sheet (xi_ui_world: %s)' % _fam)
# lists of things whose rows the table cannot name (their count is the data's, not the layout's)
LISTS = {'shopbuy', 'shopsell', 'shopmain', 'guildsho', 'bazaar', 'delivery', 'post', 'post2', 'mogpost', 'rmpost', 'trade', 'handover',
         'storage', 'storage2', 'mogcont', 'itmstora', 'mnstorag', 'lootope', 'flistmai', 'searchna', 'scname', 'link1', 'link2', 'link3',
         'link4', 'auc1', 'auc2', 'auc3', 'auc4', 'aucitem', 'aucammo', 'aucarmor', 'aucfood', 'aucmagic', 'aucmater', 'aucmeals', 'aucweapo',
         'missionm', 'mes1rcv', 'mes2frnd', 'mes3send', 'fellow', 'bluesibo', 'merit1', 'merit2', 'merit3'}
FRIENDLY = [('abimenu', 'Abilities'), ('abiselec', 'Abilities'), ('abisort', 'Ability sort'), ('alarm', 'Alarm'), ('armsort', 'Armor sort'),
    ('attackmo', 'Actions (engaged)'), ('aucyn', 'Auction confirm'), ('auc', 'Auction House'), ('ause', 'Item use (auction)'),
    ('bankmenu', 'Storage'), ('battlemo', 'Battle menu'), ('bazaar', 'Bazaar'), ('blkmain', 'Blacklist'), ('blu', 'Blue magic set'),
    ('charlnk', 'Character links'), ('chatctrl', 'Chat control'), ('choco', 'Chocobo'), ('chsc', 'Character search'), ('cmb', 'Combat menu'),
    ('comgenre', 'Comment genre'), ('commenu', 'Comment menu'), ('comyn', 'Comment confirm'), ('conf', 'Config'), ('configwi', 'Config'),
    ('dead', 'Death (home point)'), ('delivery', 'Delivery Box'), ('emosort', 'Emote sort'), ('fe_main', 'Fellow'), ('fellow', 'Adventuring Fellow'),
    ('flistmai', 'Friend List'), ('flmes', 'Friend message'), ('guildsho', 'Guild shop'), ('handover', 'Hand over'), ('inspect', 'Check'),
    ('itmsort', 'Item sort'), ('itmstora', 'Item storage'), ('iuse', 'Item use'), ('jobchang', 'Job change'), ('jobcsel', 'Job change list'),
    ('link', 'Linkshell'), ('lnowin', 'Linkshell'), ('lootope', 'Treasure Pool'), ('lscswin', 'Linkshell'), ('magselec', 'Magic list'),
    ('mapscan', 'Map scan'), ('mapv', 'Map'), ('map0', 'Map'), ('mcr', 'Macros'), ('menuwind', 'Main Menu'), ('merityn', 'Merit confirm'),
    ('merit', 'Merit Points'), ('mes1rcv', 'Messages received'), ('mes2frnd', 'Friend messages'), ('mes3send', 'Messages sent'),
    ('mgcmenu', 'Magic'), ('mgcsort', 'Magic sort'), ('missionm', 'Missions'), ('mnstorag', 'Mog storage'), ('mogcont', 'Mog House storage'),
    ('mogext', 'Mog House exit'), ('mogpost', 'Mog delivery'), ('mp_', 'Monstrosity'), ('muse', 'Item use (mog)'), ('myroom', 'Mog House'),
    ('normalmo', 'Normal menu'), ('ok', 'OK'), ('olstat', 'Online status'), ('playermo', 'Actions'), ('plnt', 'Gardening'),
    ('post', 'Delivery Box'), ('prtyjoin', 'Party invite'), ('prty', 'Party'), ('pupequip', 'Automaton'), ('region', 'Region Info'),
    ('resyn', 'Synthesis results'), ('rmlo', 'Mog House layout'), ('rmpost', 'Mog post'), ('sc', 'Search'), ('search', 'Search'),
    ('shopbuy', 'Shop: buy'), ('shopmain', 'Shop'), ('shopsell', 'Shop: sell'), ('socialme', 'Social menu'), ('sortyn', 'Sort confirm'),
    ('statcom', 'Status'), ('storage', 'Storage'), ('stringdl', 'Text entry'), ('textcol', 'Text colour'), ('trade', 'Trade'),
    ('tskill', 'Trust / skills'), ('warnings', 'Warnings'), ('wepsort', 'Weapon sort'), ('yesno', 'Yes / no'), ('acoption', 'Account option')]

# (r17f) who builds each window's native surface: this thread's lanes (Full UI integrator, r17f), the trade-windows
# thread, the world-windows thread, or unassigned (the safety net's generic list until someone takes it)
OWNERS = [
    (('shop', 'guildsho', 'auc', 'ause', 'delivery', 'post', 'mogpost', 'rmpost', 'bazaar', 'trade', 'handover'), 'trade-windows thread'),
    (('map', 'mapv', 'mapscan', 'resyn', 'plnt', 'myroom', 'rmlo', 'mogext', 'region', 'configwi', 'conf', 'storage', 'itmstora',
      'mogcont', 'mnstorag', 'muse', 'bankmenu', 'dead', 'chatctrl', 'textcol', 'fulllog', 'warnings'), 'world-windows thread'),
    # (r17f, coordinator 16:08Z) the world thread's next commit: party lists, search, chocobo, fellow, misc (exact names
    # where a prefix would also catch another owner's window: prty1-8 not prtyjoin, merit1-3 not merityn)
    (('prty1', 'prty2', 'prty3', 'prty4', 'prty5', 'prty6', 'prty7', 'prty8',
      'scsibori', 'searchma', 'searchjo', 'searchle', 'searchna', 'searchra', 'scoption', 'scchar', 'sccomite', 'sccomls',
      'sccompar', 'scindex', 'scmlev', 'scname', 'chscjob', 'chsclev', 'chscnati', 'chscrace',
      'chocobat', 'choconor', 'chocopc', 'fellow', 'fe_main', 'charlnk', 'alarm', 'merit1', 'merit2', 'merit3', 'missionm'),
     'world-windows thread'),
    (('jobchang', 'jobcsel'), 'this thread: lane 3 (panels)'),
    (('inventor', 'equip', 'iuse', 'itmsort', 'armsort', 'wepsort', 'lootope'), 'this thread: lane 3 (panels)'),
    (('menuwind', 'mgcmenu', 'magic', 'magselec', 'abimenu', 'abiselec', 'ability', 'mgcsort', 'abisort', 'statcom', 'blu', 'pupequip'),
     'this thread (Full UI pages)'),
    (('playermo', 'attackmo', 'battlemo', 'normalmo', 'inspect', 'cmb'), 'this thread: lane 1 (targeting)'),
    (('yesno', 'ok', 'comyn', 'commenu', 'comgenre', 'query', 'prtyjoin', 'merityn', 'sortyn', 'aucyn', 'stringdl'), 'this thread: lane 2 (prompts)'),
    (('flistmai', 'flmes', 'mes1rcv', 'mes2frnd', 'mes3send', 'link', 'lnowin', 'lscswin', 'socialme', 'olstat', 'blkmain'), 'this thread: lane 4 (log and chat)'),
]
# (r17f, coordinator 16:17Z) what no thread owns yet goes to the world-windows thread next (the safety-net test stays
# until its commit lands)
# (r17f, world batch 3 6f83bfa) the world thread drew them; what xi_ui_world does not claim (tskill1, mp_kncst) is the
# world thread's still, on the safety net with its own test until it does
NEXT_WORLD = ('mcr', 'mp_', 'acoption', 'emosortw', 'tskill1')
def owner(n):
    if n.startswith(NEXT_WORLD):
        return 'world-windows thread' if n in WORLD else 'world-windows thread (safety net, tested)'
    for prefixes, who in OWNERS:
        if any(n.startswith(p) for p in prefixes):
            return who
    return 'unassigned'

def friendly(n):
    for p, f in FRIENDLY:
        if n.startswith(p):
            return f
    return 'Game window'

def table(path='generated/fullui_names.inc'):
    d = collections.OrderedDict()
    for m in re.finditer(r'\{ "([^"]+)", (\d+), "((?:[^"\\]|\\.)*)" \}', open(path).read()):
        d.setdefault(m.group(1), []).append(m.group(3))
    rows = []
    for name, caps in d.items():
        if name in COVERED:
            st, how = 'Native', COVERED[name]
        elif name in REPLACE:
            st, how = 'Native', 'our ' + REPLACE[name] + ' page'
        elif name in LISTS:
            st, how = 'Original shown', 'generic list, rows "Choice N" past the named ones; Show original to read them'
        elif len(caps) <= 3:
            st, how = 'Native', 'alert card (3 items or fewer)'
        else:
            st, how = 'Generic list', 'generic list, rows by name'
        rows.append((name, friendly(name), len(caps), st, how, ', '.join(caps[:6]) + (' ...' if len(caps) > 6 else ''), owner(name)))
    return rows

if __name__ == '__main__':
    rows = table()
    counts = collections.Counter(r[3] for r in rows)
    out = ['| Window | What it is | Captions | Status | Owner | How | Its captions |', '|---|---|---|---|---|---|---|']
    for r in rows:
        out.append('| `%s` | %s | %d | %s | %s | %s | %s |' % (r[0], r[1], r[2], r[3], r[6], r[4], r[5].replace('|', '/')))
    own = collections.Counter(r[6].split(':')[0] for r in rows)
    summary = 'Of the %d windows: Native %d, Generic list %d, Original shown %d. Owners: %s.' % (len(rows), counts['Native'], counts['Generic list'], counts['Original shown'], ', '.join('%s %d' % kv for kv in own.most_common()))
    doc = 'docs/fullui-coverage.md'
    s = open(doc).read()
    a, b = s.index('<!-- GEN -->'), s.index('<!-- /GEN -->')
    s = s[:a] + '<!-- GEN -->\n' + summary + '\n\n' + '\n'.join(out) + '\n' + s[b:]
    open(doc, 'w').write(s)
    print(summary)
