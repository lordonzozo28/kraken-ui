--[[ xi_ui_world.lua (r17f, world-windows thread): Full UI's own versions of the game's world windows - the Mog House
(its menu, storage, layout, gardening), the storage bag lists, Config, the map's menus, region info, chat control and
the system prompts (defeated, synthesis result, warnings). 46 windows, by the coverage doc's Owner column.

Each window is claimed by name (xi.ui.claim, as xi_ui_jobs does), so the host keeps the game's drawing of it hidden and
the safety net leaves it alone. Every tap goes through the game's own window: xi.ui.pick(item) moves the game's cursor
to the item and confirms it; Close is the window's own Exit / Back item when it has one, else the game's Escape. No
packets. Show original is always there (the game's window as it is, the pad drawer to drive it).

Four families (W.FAMILY):
  menu    an action list: a coloured icon tile per row (drawn glyph / SF Symbol), the window's question under the
          title, a destructive row (Remove All, Empty Pot) in red, the window's Exit / Back as the Close button
  alert   two or three buttons: the alert card (iOS's own UIAlertController when Layout -> iOS controls -> alerts is on)
  bags    a storage window's bag list: each bag with its count / max and a fill bar read from the bags themselves
          (G.bags), and a Find tab: every item in those bags, A to Z, with the bag it is in (a tap picks that bag)
  config  a Config page: the window's items grouped by row (the layout's own heights), each row a segmented control;
          a row with an uncaptioned item (a slider) gets - / + (the game's left / right)

The rows' text: the window's fixed captions (xi.ui.items' cap, host/fullui_names.inc). Rows the DAT has no caption for
read "Choice N" (a digit missing from a run of digits is filled: 1 2 _ 4 -> 3).

Host calls it would use when they land (built against stubs meanwhile, see HANDOFF-world-windows.md):
  xi.ui.items' rows gain `label` (the setting's name on a Config row: the text the window draws beside it) and `on`
  (which value of a row is the current one) - until then a Config row has no name and no current value marked. --]]
local K = require('xi_ui_ios');
local G = require('xi_ui_game');
local W = {};

W.sim = nil;            -- the previews: an items table in place of xi.ui.items
W.last = nil;           -- what the last frame drew (run.lua's checks): { family, name, rows, tappable, rect, ... }
W.tab = {};             -- bags: per window, 1 Bags / 2 Find
W.find = '';            -- bags: the Find tab's search text (iOS's search field)

-- ---------------------------------------------------------------- the windows
W.FAMILY = {
    myroom = 'menu', mogext = 'menu', muse = 'menu',
    rmlo1 = 'menu', rmlo2 = 'menu', rmlo3 = 'menu', rmlo4 = 'menu',
    plnt1 = 'menu', plnt2 = 'menu', plnt3 = 'menu', plnt4 = 'menu', plnt5 = 'menu', plnt6 = 'menu',
    -- (r17f1) the map's windows (map0, mapv1, mapv2, mapscan) are NOT ours: claimed, the game's map picture was hidden
    -- under a list card (Onzozo: "the map is completely broken"); the game's own map shows until a map picture exists
    region = 'menu', chatctrl = 'menu',
    configwi = 'menu', conf11l = 'menu', conf11m = 'menu', conf5m = 'menu', conftxtc = 'menu',
    dead = 'alert', resynus = 'alert', confyn = 'alert', warnings = 'alert',
    textcol3 = 'config', conf5w1 = 'config', conf5w2 = 'config',   -- (their layouts: ON / OFF or OK / Cancel and sliders)
    -- (batch 2) party, search, chocobo, fellow, merits, missions, alarm, a player's links
    prty1 = 'menu', prty2 = 'menu', prty3 = 'menu', prty4 = 'menu', prty5us = 'menu', prty6 = 'menu', prty7 = 'menu', prty8 = 'menu',
    scsibori = 'menu', searchma = 'menu', searchle = 'menu', searchna = 'menu', searchra = 'menu', scoption = 'menu',
    sccomite = 'menu', sccomls = 'menu', sccompar = 'menu', chscnati = 'menu', chscrace = 'menu',
    searchjo = 'jobs', chscjob = 'jobs',
    chocobat = 'menu', choconor = 'menu', chocopc = 'menu', fellow = 'menu', fe_main = 'menu',
    charlnk = 'menu', alarm = 'menu', missionm = 'menu',   -- (r17f1) merit1-3 back to the game's own windows (Onzozo: slow, then garbled)
    -- (batch 3) macros' menus, Monstrosity's menus, the sort and account options
    mcrbedit = 'menu', mcresmn = 'menu', mcrledit = 'menu', mcrmenu = 'menu', mcrselop = 'menu', mcrmogc = 'bags',
    mp_abisc = 'menu', mp_mnabi = 'menu', mp_mncst = 'menu', mp_mnnm = 'menu', mp_mntp2 = 'menu', mp_pmode = 'menu', mp_stwin = 'menu',
    mp_dead = 'alert', emosortw = 'menu', acoption = 'menu',
    bankmenu = 'bags', itmstora = 'bags', mnstorag = 'bags', mogcont = 'bags', storage = 'bags', storage2 = 'bags',
    conf12wi = 'config', conf13wi = 'config', conf1us = 'config', conf2win = 'config', conf3win = 'config', conf4 = 'config',
    conf5win = 'config', conf6win = 'config', conf7 = 'config',
    -- (r17f) the typing windows: each field through the compose bar (F.text_entry), OK / Cancel the window's own
    scchar = 'entry', scindex = 'entry', scmlev = 'entry', scname = 'entry', mp_kncst = 'entry',
};
-- the typing windows' fields, top to bottom (the host's `label` / `help` win when they come): { label, placeholder }.
-- The search ones by the layout (two short fields side by side: a range; three long ones: words); best guesses until
-- the host names them
W.ENTRY = {
    scname = { { 'Name', 'A name to search' } },
    scmlev = { { 'Lowest level', 'From level' }, { 'Highest level', 'To level' } },
    scchar = { { 'From', 'The first to search' }, { 'To', 'The last to search' } },
    scindex = { { 'Word 1', 'A word to search' }, { 'Word 2', 'A word to search' }, { 'Word 3', 'A word to search' } },
    mp_kncst = { { 'From', 'The first number' }, { 'To', 'The last number' } },
};
W.TITLE = {
    scname = 'Search by name', scmlev = 'Level range', scchar = 'Search range', scindex = 'Search words', mp_kncst = 'Monstrosity',
    myroom = 'Mog House', mogext = 'Mog House', muse = 'Use or swap',
    rmlo1 = 'Layout', rmlo2 = 'Layout', rmlo3 = 'Layout', rmlo4 = 'Layout',
    plnt1 = 'Gardening', plnt2 = 'Gardening', plnt3 = 'Gardening', plnt4 = 'Gardening', plnt5 = 'Gardening', plnt6 = 'Gardening',
    map0 = 'Map', mapv1 = 'Map', mapv2 = 'Map marker', mapscan = 'Wide Scan',
    region = 'Region Info', chatctrl = 'Chat mode',
    configwi = 'Config', conf11l = 'Chat filters', conf11m = 'Chat windows', conf5m = 'Chat windows', conftxtc = 'Font colours',
    dead = 'You were defeated', resynus = 'Synthesis', confyn = 'Config', textcol3 = 'Font colour', warnings = 'Warning',
    conf5w1 = 'Config', conf5w2 = 'Config',
    prty1 = 'Party', prty2 = 'Party', prty3 = 'Party', prty4 = 'Alliance', prty5us = 'Language', prty6 = 'Party', prty7 = 'Alliance',
    prty8 = 'Treasure', scsibori = 'Search', searchma = 'Search', searchle = 'Rank', searchna = 'Nation', searchra = 'Race',
    scoption = 'Player', sccomite = 'Items', sccomls = 'Linkshells', sccompar = 'Parties', chscnati = 'Nation', chscrace = 'Race',
    searchjo = 'Job', chscjob = 'Job', chocobat = 'Chocobo', choconor = 'Chocobo', chocopc = 'Chocobo', fellow = 'Your fellow',
    fe_main = 'Fellow', charlnk = 'Player', alarm = 'Alarm', merit1 = 'Merit Points', merit2 = 'Merit Points', merit3 = 'Merit Points',
    missionm = 'Missions',
    mcrbedit = 'Macro', mcresmn = 'Macro', mcrledit = 'Macro line', mcrmenu = 'Macros', mcrselop = 'Macro set', mcrmogc = 'Equipment set',
    mp_abisc = 'Monstrosity', mp_mnabi = 'Monstrosity', mp_mncst = 'Monstrosity', mp_mnnm = 'Monstrosity', mp_mntp2 = 'Monster family',
    mp_pmode = 'Monstrosity', mp_stwin = 'Sort', mp_dead = 'Defeated', emosortw = 'Sort emotes', acoption = 'Account',
    bankmenu = 'Mog Safe', itmstora = 'Storage', mnstorag = 'Mog Wardrobe', mogcont = 'Storage', storage = 'Storage', storage2 = 'Storage',
    conf12wi = 'Config', conf13wi = 'Config', conf1us = 'Config', conf2win = 'Config', conf3win = 'Config', conf4 = 'Config',
    conf5win = 'Config', conf6win = 'Config', conf7 = 'Config',
};
-- the line under the title when the window holds no question of its own
W.SUB = {
    scname = 'Tap the field to type', scmlev = 'Tap a field to type', scchar = 'Tap a field to type', scindex = 'Tap a field to type',
    mp_kncst = 'Tap a field to type',
    myroom = 'What would you like to do?', mogext = 'Before you go out', muse = 'Use the item, or swap it?',
    rmlo1 = 'Furnishings', rmlo2 = 'Furnishings', rmlo3 = 'Furnishings', rmlo4 = 'Furnishings',
    plnt1 = 'The flowerpot', plnt2 = 'The flowerpot', plnt3 = 'The flowerpot', plnt4 = 'The flowerpot', plnt5 = 'The flowerpot', plnt6 = 'The flowerpot',
    map0 = 'The area map', mapv1 = 'The area map', mapv2 = 'This marker', mapscan = 'Scan the area',
    region = 'Who holds this region', chatctrl = 'Where your next line goes',
    configwi = 'The game\'s settings', conf11l = 'Choose a filter set', conf11m = 'Which window', conf5m = 'Which window', conftxtc = 'Choose what to colour',
    dead = 'Return to your home point, or wait here for a Raise.', resynus = 'Synthesize again?', confyn = 'Save these settings?',
    textcol3 = 'Use this colour?', conf5w1 = 'Turn this on?', conf5w2 = 'Turn this on?',
    prty1 = 'Find a party or set up your own', prty2 = 'Your party', prty3 = 'Your party (you lead it)', prty4 = 'An alliance',
    prty5us = 'Languages you speak', prty6 = 'Playing solo', prty7 = 'Your alliance (you lead it)', prty8 = 'How treasure is shared',
    scsibori = 'Narrow the search', searchma = 'Narrow the search', searchle = 'Search by rank', searchna = 'Search by nation',
    searchra = 'Search by race', scoption = 'This player', sccomite = 'What the comment is about', sccomls = 'What the comment is about',
    sccompar = 'What the comment is about', chscnati = 'Search by nation', chscrace = 'Search by race', searchjo = 'Search by job',
    chscjob = 'Search by job', chocobat = 'In a fight on your chocobo', choconor = 'On your chocobo', chocopc = 'On your chocobo',
    fellow = 'Talk to your adventuring fellow', fe_main = 'Your fellow\'s role', charlnk = 'This player', alarm = 'The alarm sound',
    merit1 = 'Spend or earn merits', merit2 = 'What your experience earns', merit3 = 'Raise or lower this merit', missionm = 'Choose a storyline',
    mcrbedit = 'This macro', mcresmn = 'This macro', mcrledit = 'This line', mcrmenu = 'What to edit', mcrselop = 'This macro set',
    mcrmogc = 'Where the set\'s gear is', mp_abisc = 'Your monster\'s actions', mp_mnabi = 'Your monster\'s actions',
    mp_mncst = 'Your monster', mp_mnnm = 'Your monster\'s name', mp_mntp2 = 'Choose a family', mp_pmode = 'Your monster',
    mp_stwin = 'How the list is sorted', mp_dead = 'Try again, or give up?', emosortw = 'How the list is sorted', acoption = 'This account',
    bankmenu = 'Choose a bag', itmstora = 'Choose a bag', mnstorag = 'Choose a wardrobe', mogcont = 'Choose a bag', storage = 'Choose a bag', storage2 = 'Choose a bag',
};
-- a caption's look: drawn glyph (xi_ui_ios G.*), SF Symbol (iOS's rows), tile colour (K.C key)
W.LOOK = {
    ['Storage'] = { 'chest', 'archivebox.fill', 'orange' }, ['Delivery Box'] = { 'envelope', 'shippingbox.fill', 'blue' },
    ['Change Jobs'] = { 'swords', 'person.crop.circle.badge.checkmark', 'purple' }, ['Gardening'] = { 'sparkle', 'leaf.fill', 'green' },
    ['Layout'] = { 'sliders', 'slider.horizontal.3', 'teal' }, ['Open Mog'] = { 'door', 'door.left.hand.open', 'tint' },
    ['Examine'] = { 'search', 'magnifyingglass', 'tint' }, ['Plant Seeds'] = { 'plus', 'leaf.arrow.triangle.circlepath', 'green' },
    ['Dry Flowers'] = { 'sparkle', 'sun.max.fill', 'yellow' }, ['Empty Pot'] = { 'xmark', 'trash.fill', 'red' },
    ['Feed Crystal'] = { 'sparkle', 'diamond.fill', 'purple' }, ['Harvest'] = { 'star', 'basket.fill', 'green' },
    ['Rearrange'] = { 'sliders', 'arrow.up.and.down.and.arrow.left.and.right', 'tint' }, ['Remove'] = { 'xmark', 'minus.circle.fill', 'orange' },
    ['Remove All'] = { 'xmark', 'trash.fill', 'red' }, ['Equip'] = { 'shield', 'checkmark.shield.fill', 'teal' },
    ['Markers'] = { 'pin', 'mappin.and.ellipse', 'red' }, ['Wide Scan'] = { 'target', 'dot.radiowaves.left.and.right', 'teal' },
    ['Change Map'] = { 'map', 'map.fill', 'green' }, ['Check'] = { 'info', 'info.circle.fill', 'tint' },
    ['Change Name'] = { 'pencil', 'pencil', 'orange' }, ['Track'] = { 'target', 'scope', 'red' }, ['Remote Scan'] = { 'globe', 'antenna.radiowaves.left.and.right', 'purple' },
    ['Conquest'] = { 'flag', 'flag.fill', 'red' }, ['Besieged'] = { 'shield', 'shield.lefthalf.filled', 'orange' },
    ['Campaign'] = { 'swords', 'flag.2.crossed.fill', 'purple' }, ['Colonization'] = { 'globe', 'globe.europe.africa.fill', 'green' },
    ['Say'] = { 'chat', 'bubble.left.fill', 'gray' }, ['Tell'] = { 'chat', 'bubble.left.and.text.bubble.right.fill', 'pink' },
    ['Party'] = { 'people', 'person.2.fill', 'teal' }, ['Linkshell'] = { 'link', 'link', 'green' }, ['Linkshell 2'] = { 'link', 'link', 'green' },
    ['Shout'] = { 'bell', 'megaphone.fill', 'orange' },
    ['Use'] = { 'hand', 'hand.tap.fill', 'tint' }, ['Swap'] = { 'sync', 'arrow.triangle.2.circlepath', 'orange' },
    ['Chat'] = { 'chat', 'bubble.left.fill', 'tint' }, ['For Self'] = { 'person', 'person.fill', 'teal' },
    ['For Others'] = { 'people', 'person.2.fill', 'purple' }, ['System'] = { 'gear', 'gearshape.fill', 'gray' },
    ['Window 1'] = { 'list', 'rectangle.split.1x2.fill', 'tint' }, ['Window 2'] = { 'list', 'rectangle.split.2x1.fill', 'teal' },
    ['Default'] = { 'sync', 'arrow.counterclockwise', 'gray' }, ['Shared'] = { 'people', 'rectangle.on.rectangle', 'purple' },
    ['Gameplay'] = { 'gamepad', 'gamecontroller.fill', 'tint' }, ['Chat Filters'] = { 'chat', 'line.3.horizontal.decrease.circle.fill', 'green' },
    ['Font Colors'] = { 'pencil', 'paintpalette.fill', 'pink' }, ['Windows'] = { 'list', 'macwindow', 'teal' },
    ['Misc.'] = { 'sliders', 'slider.horizontal.3', 'gray' }, ['Misc. 2'] = { 'sliders', 'slider.horizontal.3', 'gray' },
    ['Misc. 3'] = { 'sliders', 'slider.horizontal.3', 'gray' },
    ['Graphics'] = { 'star', 'sparkles.tv.fill', 'purple' }, ['Sound'] = { 'music', 'speaker.wave.2.fill', 'pink' },
    ['Controls'] = { 'gamepad', 'gamecontroller.fill', 'orange' }, ['Keyboard'] = { 'keyboard', 'keyboard.fill', 'gray' },
    ['Remodel'] = { 'hammer', 'hammer.fill', 'orange' },
    -- (batch 2)
    ['Seek Party'] = { 'search', 'person.2.badge.plus', 'teal' }, ['Find Member'] = { 'search', 'person.crop.circle.badge.questionmark', 'tint' },
    ['Autogroup'] = { 'sync', 'person.3.sequence.fill', 'purple' }, ['Languages'] = { 'globe', 'character.bubble.fill', 'green' },
    ['Request'] = { 'envelope', 'hand.raised.fill', 'orange' }, ['View Request'] = { 'list', 'tray.full.fill', 'orange' },
    ['Alarm Type'] = { 'bell', 'bell.fill', 'yellow' }, ['Member List'] = { 'people', 'list.bullet', 'teal' },
    ['Distribution'] = { 'chest', 'gift.fill', 'yellow' }, ['Disband'] = { 'xmark', 'person.2.slash.fill', 'red' },
    ['Rearrange'] = { 'sliders', 'arrow.up.arrow.down', 'tint' }, ['Focus'] = { 'target', 'scope', 'teal' },
    ['Chg. Leader'] = { 'crown', 'crown.fill', 'yellow' }, ['Rmv. Member'] = { 'xmark', 'person.fill.xmark', 'red' },
    ['Alliance'] = { 'people', 'person.3.fill', 'purple' }, ['Level Sync'] = { 'sync', 'arrow.triangle.2.circlepath.circle.fill', 'green' },
    ['Form'] = { 'plus', 'plus.circle.fill', 'green' }, ['Dissolve'] = { 'xmark', 'xmark.circle.fill', 'red' },
    ['Play Solo'] = { 'person', 'person.fill', 'gray' }, ['Lottery'] = { 'star', 'dice.fill', 'purple' }, ['Quartermaster'] = { 'chest', 'shippingbox.fill', 'orange' },
    ['English'] = { 'globe', 'character', 'tint' }, ['French'] = { 'globe', 'character', 'tint' }, ['German'] = { 'globe', 'character', 'tint' },
    ['Japanese'] = { 'globe', 'character.ja', 'red' }, ['Other'] = { 'dot', 'ellipsis.circle.fill', 'gray' },
    ['Area'] = { 'map', 'map.fill', 'green' }, ['Name'] = { 'person', 'person.text.rectangle.fill', 'tint' }, ['Job'] = { 'swords', 'person.crop.square.fill', 'purple' },
    ['Country'] = { 'flag', 'flag.fill', 'red' }, ['Race'] = { 'people', 'figure.2', 'teal' }, ['Level'] = { 'star', 'chart.bar.fill', 'orange' },
    ['Master Level'] = { 'crown', 'star.circle.fill', 'yellow' }, ['Rank'] = { 'trophy', 'medal.fill', 'yellow' },
    ['Friend'] = { 'smile', 'heart.fill', 'pink' }, ['Ballista'] = { 'swords', 'scope', 'orange' }, ['Comment'] = { 'chat', 'text.bubble.fill', 'gray' },
    ['Edit Comment'] = { 'pencil', 'square.and.pencil', 'gray' }, ['Monstrosity'] = { 'paw', 'pawprint.fill', 'purple' },
    ['Send Message'] = { 'envelope', 'envelope.fill', 'tint' }, ['Invite'] = { 'plus', 'person.badge.plus', 'green' },
    ['Cancel Request'] = { 'xmark', 'hand.raised.slash.fill', 'red' }, ['Want to Sell'] = { 'coin', 'tag.fill', 'green' },
    ['Want to Buy'] = { 'coin', 'cart.fill', 'tint' }, ['Looking for LS'] = { 'link', 'link.badge.plus', 'green' },
    ['Bastok'] = { 'flag', 'flag.fill', 'red' }, ['Windurst'] = { 'flag', 'flag.fill', 'green' }, ['San d\'Oria'] = { 'flag', 'flag.fill', 'blue' },
    ['Hume'] = { 'person', 'person.fill', 'orange' }, ['Elvaan'] = { 'person', 'person.fill', 'tint' }, ['Tarutaru'] = { 'person', 'person.fill', 'green' },
    ['Mithra'] = { 'person', 'cat.fill', 'pink' }, ['Galka'] = { 'person', 'person.fill', 'gray' },
    ['Attack'] = { 'sword', 'bolt.fill', 'red' }, ['Dig'] = { 'hammer', 'arrow.down.to.line', 'orange' }, ['Treasure'] = { 'chest', 'sparkles', 'yellow' },
    ['Dismount'] = { 'mount', 'arrow.down.circle.fill', 'gray' }, ['Trade'] = { 'sync', 'arrow.left.arrow.right', 'teal' },
    ['Talk'] = { 'chat', 'bubble.left.fill', 'tint' }, ['Magic'] = { 'sparkle', 'wand.and.stars', 'purple' }, ['Abilities'] = { 'bolt', 'bolt.fill', 'orange' },
    ['Items'] = { 'bag', 'bag.fill', 'green' }, ['Alter Ego Points'] = { 'star', 'star.fill', 'yellow' }, ['Offensive Caster'] = { 'sparkle', 'flame.fill', 'red' },
    ['Healer'] = { 'plus', 'cross.fill', 'green' }, ['Support'] = { 'shield', 'shield.fill', 'teal' },
    ['Search'] = { 'search', 'magnifyingglass', 'tint' }, ['Target'] = { 'target', 'scope', 'red' }, ['Warn Player'] = { 'bell', 'exclamationmark.triangle.fill', 'orange' },
    ['Mute Player'] = { 'xmark', 'speaker.slash.fill', 'gray' }, ['Thumbs Up'] = { 'smile', 'hand.thumbsup.fill', 'green' },
    ['Copy to Clipboard'] = { 'list', 'doc.on.doc.fill', 'gray' }, ['OFF'] = { 'xmark', 'bell.slash.fill', 'gray' },
    ['Categories'] = { 'list', 'list.bullet.rectangle', 'tint' }, ['Mode Switch'] = { 'sync', 'arrow.left.arrow.right.circle.fill', 'orange' },
    ['EXP'] = { 'star', 'chart.line.uptrend.xyaxis', 'green' }, ['Limit Points'] = { 'crown', 'chart.bar.xaxis', 'purple' },
    ['Raise'] = { 'plus', 'arrow.up.circle.fill', 'green' }, ['Lower'] = { 'xmark', 'arrow.down.circle.fill', 'orange' },
    ['Nations'] = { 'flag', 'flag.fill', 'red' }, ['Zilart'] = { 'book', 'book.fill', 'teal' }, ['Promathia'] = { 'book', 'book.fill', 'purple' },
    ['Aht Urhgan'] = { 'book', 'book.fill', 'orange' }, ['Altana'] = { 'book', 'book.fill', 'green' }, ['Adoulin'] = { 'book', 'book.fill', 'tint' },
    ['Add-ons'] = { 'list', 'square.stack.3d.up', 'gray' },
    -- (batch 3)
    ['Copy'] = { 'list', 'doc.on.doc.fill', 'tint' }, ['Paste'] = { 'list', 'doc.on.clipboard.fill', 'teal' }, ['Delete'] = { 'xmark', 'trash.fill', 'red' },
    ['Copy Line'] = { 'list', 'doc.on.doc.fill', 'tint' }, ['Paste Line'] = { 'list', 'doc.on.clipboard.fill', 'teal' },
    ['Delete Line'] = { 'xmark', 'trash.fill', 'red' }, ['Edit'] = { 'pencil', 'pencil', 'orange' },
    ['Use Current'] = { 'shield', 'tshirt.fill', 'green' }, ['Edit Macro'] = { 'pencil', 'command', 'tint' },
    ['Edit Equip. Set'] = { 'shield', 'tshirt.fill', 'teal' }, ['Confirm'] = { 'check', 'checkmark.circle.fill', 'green' },
    ['Monster Skills'] = { 'bolt', 'bolt.fill', 'orange' }, ['Monster Abilities'] = { 'sparkle', 'sparkles', 'purple' },
    ['Monster Traits'] = { 'star', 'star.fill', 'yellow' }, ['Species'] = { 'paw', 'pawprint.fill', 'teal' },
    ['Faculties'] = { 'sliders', 'slider.horizontal.3', 'gray' }, ['Descriptor 1'] = { 'pencil', 'textformat', 'tint' },
    ['Descriptor 2'] = { 'pencil', 'textformat', 'tint' }, ['Switch Target'] = { 'target', 'arrow.triangle.swap', 'orange' },
    ['Disengage'] = { 'xmark', 'figure.walk', 'gray' }, ['Manual'] = { 'hand', 'hand.point.up.left.fill', 'tint' },
    ['Unsort'] = { 'sync', 'arrow.uturn.backward', 'gray' }, ['Retry'] = { 'sync', 'arrow.clockwise', 'tint' }, ['Delete'] = { 'xmark', 'trash.fill', 'red' },
    -- the bags: one colour each, so a bag reads the same everywhere
    ['Inventory'] = { 'bag', 'bag.fill', 'tint' }, ['Mog Safe'] = { 'chest', 'lock.fill', 'orange' }, ['Mog Safe 2'] = { 'chest', 'lock.fill', 'orange' },
    ['Mog Locker'] = { 'key', 'key.fill', 'teal' }, ['Mog Satchel'] = { 'bag', 'bag.fill', 'purple' }, ['Mog Sack'] = { 'bag', 'takeoutbag.and.cup.and.straw.fill', 'green' },
    ['Mog Case'] = { 'chest', 'case.fill', 'blue' }, ['Mog Wardrobe'] = { 'shield', 'cabinet.fill', 'pink' },
    ['Temporary'] = { 'sparkle', 'clock.fill', 'gray' },
};
for i = 2, 8 do W.LOOK['Mog Wardrobe ' .. i] = W.LOOK['Mog Wardrobe']; end
W.LOOK_ANY = { 'dot', 'circle.fill', 'gray' };
for i = 1, 7 do W.LOOK[tostring(i)] = { 'bell', 'bell.fill', 'yellow' }; end
for i = 1, 10 do W.LOOK['Rank ' .. i] = { 'trophy', 'medal.fill', 'yellow' }; end
-- a window's own way out (the Close button picks it; it is not a row)
local CLOSE = { exit = true, back = true, x = true, cancel = true, quit = true };
-- the lettering's slips (host/fullui_names.inc has them as read)
local FIXCAP = { ['Copyto Clipboard'] = 'Copy to Clipboard' };
-- destructive: drawn in red, and never done on one tap: the first tap arms the row ("Tap again to Delete"), a second
-- tap on the same row within W.ARM_SECS picks it, Cancel (the foot's Close while armed) or any other row disarms.
-- Paste / Paste Line / Use Current overwrite a macro, a line or a gear set, so they count.
local DANGER = { ['Remove All'] = true, ['Empty Pot'] = true, ['Delete'] = true, ['Delete Line'] = true, ['Disband'] = true,
    ['Rmv. Member'] = true, ['Dissolve'] = true, ['Paste'] = true, ['Paste Line'] = true, ['Use Current'] = true };
W.DANGER = DANGER;
W.ARM_SECS = 4;
W.armed = nil;   -- { name, item, cap, at }
local function armed_on(name, r)
    local a = W.armed;
    if (a and (G.now() - a.at) > W.ARM_SECS) then W.armed = nil; a = nil; end
    return a ~= nil and a.name == name and a.item == r.item;
end
-- a row tapped: a destructive one arms first, everything else (and the armed row's second tap) picks
local function pick_row(env, name, r)
    if (DANGER[r.cap]) then
        if (armed_on(name, r)) then W.armed = nil; env.pick(r.item, r.title); return true; end
        W.armed = { name = name, item = r.item, cap = r.cap, at = G.now() };
        if (K.haptic) then K.haptic('warning'); end
        return false;
    end
    W.armed = nil;
    env.pick(r.item, r.title);
    return true;
end
W.pick_row = pick_row;
-- the bags by caption (G.BAGS ids)
W.BAG = { ['Inventory'] = 0, ['Mog Safe'] = 1, ['Storage'] = 2, ['Temporary'] = 3, ['Mog Locker'] = 4, ['Mog Satchel'] = 5,
    ['Mog Sack'] = 6, ['Mog Case'] = 7, ['Mog Wardrobe'] = 8, ['Mog Safe 2'] = 9, ['Mog Wardrobe 2'] = 10, ['Mog Wardrobe 3'] = 11,
    ['Mog Wardrobe 4'] = 12, ['Mog Wardrobe 5'] = 13, ['Mog Wardrobe 6'] = 14, ['Mog Wardrobe 7'] = 15, ['Mog Wardrobe 8'] = 16 };

function W.short(front) return (tostring(front or ''):gsub('^menu%s+', ''):gsub('%s+$', '')); end
-- (r17g, blocker: an NPC's yes / no became an invented "Config: Save these settings?" card over a live Yes) a window the
-- game shares between uses (confyn: Config's save and any NPC's yes / no) has no fixed title or question of ours: it is
-- claimed only while the game gives its own question for it (xi.ui.items' question); else the game's own window with Back
W.SHARED = { confyn = true };
function W.own_question(name, t)
    local q = t and tostring(t.question or '') or '';
    if (q ~= '') then return q; end
    if (W.SHARED[W.short(name)]) then return nil; end
    return W.SUB[W.short(name)];
end
-- (hot-fuback, Onzozo 12 Dec: "Game window.") the NPCs' menus and questions: the game's own window (the Touch Controller
-- comes for it) unless NPC choices as cards is on (/fullui menus auto)
W.NPC = { myroom = true, mogext = true, muse = true, rmlo1 = true, rmlo2 = true, rmlo3 = true, rmlo4 = true,
    plnt1 = true, plnt2 = true, plnt3 = true, plnt4 = true, plnt5 = true, plnt6 = true, confyn = true,
    chocobat = true, choconor = true, chocopc = true };
function W.npc_cards()
    local ok, F = pcall(require, 'xi_ui_float');
    return ok and type(F) == 'table' and F.cfg ~= nil and F.cfg.menus == 'auto';
end
function W.claims(front)
    local okP, P = pcall(require, 'xi_ui_parts');   -- (curate) Customize: Other game windows, the game's own
    if (okP and type(P) == 'table' and P.windows_game and P.windows_game()) then return false; end
    local name = W.short(front);
    if (W.NPC[name] and not W.npc_cards()) then return false; end
    if (W.FAMILY[name] == nil) then return false; end
    if (W.SHARED[name]) then return W.own_question(name, W.items(name)) ~= nil; end
    return true;
end
-- the window drawn this moment (within 0.3 s) is still name
function W.live(name) return W.drawn_name == name and G.now() - (W.drawn_at or -10) <= 0.3; end
function W.family(front) return W.FAMILY[W.short(front)]; end
function W.look(cap) return W.LOOK[cap] or W.LOOK_ANY; end

function W.items(name)
    if (W.sim) then return W.sim; end
    if (not (xi and xi.ui and xi.ui.items)) then return { name = name }; end
    local ok, t = pcall(xi.ui.items);
    if (ok and type(t) == 'table') then return t; end
    return { name = name };
end

-- the window's items as rows: caption (a missing digit filled from its neighbours), its rect, whether it is a way out
function W.rows(t)
    local rows = {};
    for k, r in ipairs(t or {}) do
        rows[k] = { item = r.item, cap = tostring(r.cap or ''), x0 = r.x0 or 0, y0 = r.y0 or 0, x1 = r.x1 or 0, y1 = r.y1 or 0,
            cursor = r.cursor == true, label = r.label, help = r.help, on = r.on };
    end
    -- a last item with no caption at the window's very top (y 0): the window's own frame element, not a choice
    local last = rows[#rows];
    if (last and last.cap == '' and last.y0 <= 0 and #rows > 1) then rows[#rows] = nil; end
    for k, r in ipairs(rows) do
        r.cap = FIXCAP[r.cap] or r.cap;
        if (r.cap == '') then
            -- Rank 2 _ Rank 4: the same words, the number between
            local pa, na = (rows[k - 1] and rows[k - 1].cap or ''):match('^(.-)(%d+)$');
            local pb, nb = (rows[k + 1] and rows[k + 1].cap or ''):match('^(.-)(%d+)$');
            if (pa and pb and pa == pb and pa ~= '' and tonumber(nb) - tonumber(na) == 2) then r.cap = pa .. (tonumber(na) + 1); end
            -- the three nations, the first one's apostrophe unread: _ Bastok Windurst
            if (k == 1 and rows[2] and rows[2].cap == 'Bastok' and rows[3] and rows[3].cap == 'Windurst') then r.cap = 'San d\'Oria'; end
            local a, b = rows[k - 1] and tonumber(rows[k - 1].cap), rows[k + 1] and tonumber(rows[k + 1].cap);
            if (a and b and b > a and (b - a) % 2 == 0) then r.cap = tostring(math.floor((a + b) / 2)); end   -- (1 _ 3, 20 _ 40)
            -- the newest bag the DAT's lettering does not read: the one after the last wardrobe (Mog Wardrobe 8)
            local pw = rows[k - 1] and rows[k - 1].cap:match('^Mog Wardrobe (%d)$');
            if (pw and rows[k + 1] == nil and tonumber(pw) < 8) then r.cap = 'Mog Wardrobe ' .. (tonumber(pw) + 1); end
        end
        r.title = r.cap;   -- (r17f2: a window with an unnamed row is the game's own, never drawn here)
        r.known = r.cap ~= '';
        r.close = CLOSE[r.cap:lower()] == true;
    end
    return rows;
end

-- config: the rows grouped by line (the layout's own y within 6 units, and items of a like height: a tall OK
-- button beside three short sliders is not their row), top to bottom, left to right. The window's own buttons (OK,
-- Cancel, Default as a lone row) are not rows: W.actions
W.ACTION = { ok = true, cancel = true };
function W.groups(rows)
    local gs = {};
    local sorted = {};
    for _, r in ipairs(rows) do if (not W.ACTION[r.cap:lower()] and not r.close) then sorted[#sorted + 1] = r; end end
    table.sort(sorted, function (a, b) if (math.abs(a.y0 - b.y0) > 6) then return a.y0 < b.y0; end return a.x0 < b.x0; end);
    for _, r in ipairs(sorted) do
        local h = r.y1 - r.y0;
        local g;
        for _, gg in ipairs(gs) do if (math.abs(r.y0 - gg.y0) <= 6 and math.abs(h - gg.h) <= 6) then g = gg; end end
        if (g == nil) then g = { y0 = r.y0, h = h, items = {} }; gs[#gs + 1] = g; end
        g.items[#g.items + 1] = r;
    end
    for _, g in ipairs(gs) do table.sort(g.items, function (a, b) return a.x0 < b.x0; end); end
    for _, g in ipairs(gs) do
        local slider = (#g.items == 1 and not g.items[1].known);
        g.slider = slider;
        g.label = g.items[1].label;
        g.help = (g.label == nil and tostring(g.items[1].help or '') ~= '') and tostring(g.items[1].help) or nil;   -- (host D: no label yet, the row's help line)
    end
    return gs;
end

-- ---------------------------------------------------------------- drawing
-- the sheet's glass in the theme (xi_ui_theme's panel: Dark glass, FFXI blue's double frame, Light glass), else the
-- float layer's material
function W.panel(env, dl, x, y, w, h, r, a)
    -- (router) a sheet (not the alert card) stands in the one page frame: its title bar, its Close
    if (env.page and W.framing and not W.pg) then
        W.pg = env.page.begin(dl, { material = function (d, px, py, pw, ph, pr)
            if (env.glass) then local ok = pcall(env.glass, d, px, py, pw, ph, pr, true); if (ok) then return; end end
            env.material(d, px, py, pw, ph, pr, a);
        end }, { id = 'world', title = W.cur_title or 'Choose', rect = { x, y, w, h }, frame_only = true });
        return;
    end
    if (env.glass) then local ok = pcall(env.glass, dl, x, y, w, h, r, true); if (ok) then return; end end
    env.material(dl, x, y, w, h, r, a);
end
local function close_of(rows)
    for _, r in ipairs(rows) do if (r.close) then return r; end end
    return nil;
end

local function tile(dl, look, x, y, s)
    local C = K.C;
    K.rect(dl, x, y, s, s, C[look[3]] or C.gray, 7);
    K.glyph(dl, look[1], x + s * 0.5, y + s * 0.5, s * 0.85, C.label);
end

-- the foot: Close (the window's own way out, else Escape) and Show original
local function foot(dl, z, env, x, fy, w, rows)
    local cl = close_of(rows);
    local bw = (w - 32 - 8) * 0.5;
    if (env.show_original_on and K.button(dl, z, x + 16, fy, bw, 44, 'Show original', 'gray', 15)) then env.show_original(); end   -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game")
    W.original_rect = env.show_original_on and { x + 16, fy, bw, 44 } or nil;
    local label = cl and ((cl.cap == 'x' or cl.cap == 'Back') and 'Close' or cl.cap) or 'Close';
    local arm = W.armed and (G.now() - W.armed.at) <= W.ARM_SECS and W.armed or nil;
    if (arm) then label = 'Cancel'; end
    if (K.button(dl, z, x + 16 + bw + 8, fy, bw, 44, label, 'gray', 15)) then
        if (arm) then W.armed = nil;   -- (Cancel: back to the menu, nothing picked)
        elseif (cl) then env.pick(cl.item, cl.title); else env.press('escape'); end
    end
    W.close_rect = { x + 16 + bw + 8, fy, bw, 44, arm and 'cancel' or (cl and cl.item or 'escape') };
end

local function head(dl, x, y, w, title, sub)
    local C = K.C;
    if (W.pg) then K.text(dl, x + 18, y + W.ph + 2, 13, C.label2, K.fit(sub, 13, w - 36)); return; end   -- (router: the frame has the title; (pg-status) the line under the frame's own bar, never across it)
    K.grabber(dl, x + w * 0.5, y + 6);
    K.text(dl, x + 18, y + 18, 18, C.label, K.fit(title, 18, w - 36, 'semibold'), 'semibold');
    K.text(dl, x + 18, y + 40, 13, C.label2, K.fit(sub, 13, w - 36));
end

-- the sheet's one zone: under the frame's title bar when it stands in the frame (two zones never share a place)
local function wzone(x, y, w, h)
    if (W.pg) then return K.zone('##fu_world', x, y + W.ph, w, h - W.ph); end   -- ((pg-status) the frame's title bar height, P.HEAD: its zone and ours never share a place)
    return K.zone('##fu_world', x, y, w, h);
end

local function sheet_rect(env, body)
    -- (pg-status) framed (the page frame's title bar on top): the frame's own bar height (xi_ui_page P.HEAD, 48 since
    -- polish r1; this sheet still assumed 44) plus the question line; else the older look's grabber, title and line
    W.ph = (env.page and env.page.HEAD) or 44;
    local framed = env.page ~= nil and W.framing;
    local HEAD, FOOT = framed and (W.ph + 18) or 62, 60;
    local h = math.min(HEAD + body + FOOT, env.bottom - env.top);
    local y = env.bottom - h;
    local a = K.appear('fu_world', true);
    return env.x, y + math.floor((1 - a) * 40), env.w, h, HEAD, FOOT;
end

-- iOS's segmented control drawn by K.segmented, its taps read from the sheet's one zone (ImGui gives a press to the
-- first zone under it, so a second zone over the sheet's would never get one); a 44 pt finger area around each segment
function W.segmented(dl, z, x, y, w, h, items, sel)
    K.segmented(dl, { inert = true }, x, y, w, h, items, sel);
    if (z == nil) then return nil; end
    local sw = (w - 4) / #items;
    local pad = math.max(0, (44 - h) * 0.5);
    for i = 1, #items do
        if (K.hit(z, 'tap', x + 2 + (i - 1) * sw, y - pad, sw, h + 2 * pad)) then return i; end
    end
    return nil;
end

-- the order the window shows its items in (its layout: top to bottom, left to right), not their numbers
function W.by_layout(list)
    local any = false;
    for _, r in ipairs(list) do if (r.y0 ~= 0 or r.x0 ~= 0) then any = true; end end
    if (not any) then return list; end
    table.sort(list, function (a, b) if (a.y0 ~= b.y0) then return a.y0 < b.y0; end if (a.x0 ~= b.x0) then return a.x0 < b.x0; end return a.item < b.item; end);
    return list;
end

-- jobs: the job list as a grid of job badges (xi_ui_jobs' look), the job's name under each
function W.draw_jobs(dl, env, t, rows, name)
    local C = K.C;
    local G2 = G;
    local okA, Art = pcall(require, 'xi_ui_art');
    if (not okA) then Art = nil; end
    local list = {};
    for _, r in ipairs(rows) do if (not r.close) then list[#list + 1] = r; end end
    local abbr = {};
    for j, n in ipairs(G2.JOB_NAMES or {}) do abbr[n] = G2.JOBS[j]; end
    local cell = 56;
    local cols = math.max(4, math.floor((env.w - 24) / cell));
    local nrows = math.ceil(#list / cols);
    local x, y, w, h, HEAD, FOOT = sheet_rect(env, nrows * (cell + 2) + 12);
    W.panel(env, dl, x, y, w, h, K.R.sheet, 248);
    env.hit(x, y, w, h);
    local z = wzone(x, y, w, h);
    local sub = (tostring(t.question or '') ~= '') and t.question or (W.SUB[name] or 'Choose a job');
    head(dl, x, y, w, W.TITLE[name] or 'Job', sub);
    local ly, lh = y + HEAD, h - HEAD - FOOT;
    local s = K.scroll('fu_world_jobs_' .. name);
    local off = K.scroll_apply(s, z, 'y', nrows * (cell + 2) + 12 - lh);
    K.clip(dl, x, ly, w, lh);
    local gx = x + math.floor((w - cols * cell) * 0.5);
    W.cells = {};
    local tappable = 0;
    for i, r in ipairs(list) do
        local c, rr = (i - 1) % cols, math.floor((i - 1) / cols);
        local cx, cy = gx + c * cell, ly - off + 6 + rr * (cell + 2);
        local bs = 32;
        local bx, by = cx + (cell - bs) * 0.5, cy + 2;
        local ab = abbr[r.cap];
        if (r.cursor) then K.rect(dl, bx - 3, by - 3, bs + 6, bs + 6, C.tint, 10); end
        if (Art and ab) then Art.job(dl, ab, bx, by, bs); else K.rect(dl, bx, by, bs, bs, C.fill, 8); end
        K.text_c(dl, cx, by + bs + 3, cell, 10, r.known and C.label2 or C.label3, K.fit(ab or r.title, 10, cell - 4));
        if (cy >= ly and cy + cell <= ly + lh) then
            W.cells[#W.cells + 1] = { cx, cy, cell, cell, r.item, r.title };
            tappable = tappable + 1;
            if (K.hit(z, 'tap', cx, cy, cell, cell)) then env.pick(r.item, r.title); end
        end
    end
    K.unclip(dl);
    W.drawn = { x = x, y = ly, w = w, h = lh, off = off };
    foot(dl, z, env, x, y + h - FOOT + 8, w, rows);
    return { family = 'jobs', rows = #list, tappable = tappable, rect = { x, y, w, h }, question = sub };
end

-- menu: an action list
function W.draw_menu(dl, env, t, rows, name)
    local C = K.C;
    local list = {};
    for _, r in ipairs(rows) do if (not r.close) then list[#list + 1] = r; end end
    W.by_layout(list);
    local rh = K.compact and 36 or 40;
    local x, y, w, h, HEAD, FOOT = sheet_rect(env, #list * rh + 16);
    env.hit(x, y, w, h);
    W.panel(env, dl, x, y, w, h, K.R.sheet, 248);
    local z = wzone(x, y, w, h);
    local sub = (tostring(t.question or '') ~= '') and t.question or (W.SUB[name] or ('Choose one of ' .. #list .. '.'));
    head(dl, x, y, w, W.TITLE[name] or 'Choose', sub);
    local ly, lh = y + HEAD, h - HEAD - FOOT;
    local tappable = 0;
    if (env.nat) then
        local secs = { { key = 'w', title = '', rows = {} } };
        local sig = { name };
        for _, r in ipairs(list) do
            local ttl = armed_on(name, r) and ('Tap again to ' .. r.title) or r.title;
            secs[1].rows[#secs[1].rows + 1] = { key = tostring(r.item), title = ttl, image = 'sf:' .. W.look(r.cap)[2],
                flags = (DANGER[r.cap] and 'd' or '') .. (r.cursor and 'c' or '') };
            sig[#sig + 1] = r.item .. ttl;
        end
        env.nat.list('world', x, ly, w, lh, 'rows', env.nat.row_h(K.compact), false, table.concat(sig, '|'), secs);
        for _, ev in ipairs(env.nat.take('world')) do
            if (ev.kind == 'select') then for _, r in ipairs(list) do if (tostring(r.item) == ev[1]) then pick_row(env, name, r); end end end
        end
        local L = env.nat.layouts and env.nat.layouts.world;
        tappable = L and L.geo and #L.geo.cells or 0;
    else
        local secs = { { rows = {} } };
        for _, r in ipairs(list) do
            local look = W.look(r.cap);
            local arm = armed_on(name, r);
            secs[1].rows[#secs[1].rows + 1] = { key = tostring(r.item), title = arm and ('Tap again to ' .. r.title) or r.title, h = rh,
                icon = look[1], icon_bg = C[look[3]] or C.gray,
                title_col = DANGER[r.cap] and C.red or (r.known and nil or C.label2), chevron = (name == 'configwi') };
        end
        local tapped = K.list(dl, z, K.scroll('fu_world_' .. name), x, ly, w, lh, secs, { top = -6 });
        if (tapped) then for _, r in ipairs(list) do if (tostring(r.item) == tapped.key) then pick_row(env, name, r); end end end
        tappable = #list;
        W.drawn = { x = x, y = ly, w = w, h = lh, row = rh, top = -6 + 6, keys = list };
    end
    foot(dl, z, env, x, y + h - FOOT + 8, w, rows);
    return { family = 'menu', rows = #list, tappable = tappable, rect = { x, y, w, h }, question = sub, list = list };
end

-- alert: the card (iOS's own alert when switched on)
function W.draw_alert(dl, env, t, rows, name)
    local C = K.C;
    local title = (not W.SHARED[name]) and W.TITLE[name] or 'A question';
    local msg = W.own_question(name, t) or '';
    local inst = W.inst;   -- (r17g) this card's window: a choice made after it is gone is dropped
    local btns = {};
    for _, r in ipairs(rows) do if (not (r.close and r.cap == 'x')) then btns[#btns + 1] = r; end end
    if (name == 'dead') then btns[#btns + 1] = { item = 'escape', title = 'Wait for a Raise' }; end
    -- (review) never a card with nothing to tap (the window's items not here yet, or none): Close is the game's Escape
    if (#btns == 0) then btns[#btns + 1] = { item = 'escape', title = 'Close' }; end
    if (env.nat and env.nat.use and env.nat.use('alerts')) then
        local acts = {};
        for i, r in ipairs(btns) do
            local kind = (r.item == 'escape' or (r.cap or ''):lower() == 'no' or (r.cap or ''):lower() == 'cancel') and 'cancel' or 'default';
            acts[i] = { r.title, kind };
        end
        env.nat.alert('world_' .. name .. '_' .. tostring(inst), 'alert', title, msg, acts, function (i)
            if (W.inst ~= inst or not W.live(name)) then   -- (r17g) its window is gone or another: nothing chosen
                if (env.flog) then env.flog(('world: a choice on %s #%s came after its window went: dropped'):format(name, tostring(inst))); end
                return;
            end
            local r = i and btns[i];
            if (r == nil or r.item == 'escape') then env.press('escape'); else env.pick(r.item, r.title); end
        end);
        return { family = 'alert', rows = #btns, tappable = #btns, native = true, question = msg, buttons = btns };
    end
    local cw = math.min(env.w, 320);
    local cx = env.x + (env.w - cw) * 0.5;
    local mlines = K.wrap(msg, 14, cw - 40);
    local bh = 44;
    local stacked = #btns > 2 or (#btns == 2 and (K.tw(btns[1].title, 16) > cw * 0.42 - 16 or K.tw(btns[2].title, 16) > cw * 0.42 - 16));
    local bodyh = 20 + 24 + #mlines * 18 + 14;
    local ch = bodyh + (stacked and (#btns * (bh + 8)) or (bh + 8)) + 12;
    local cy = math.max(env.top, env.bottom - ch);   -- (a short gap, turned with the drawer up: from the top, over the strip)
    env.hit(cx, cy, cw, ch);
    W.panel(env, dl, cx, cy, cw, ch, 22, 248);
    local z = K.zone('##fu_world_alert', cx, cy, cw, ch);
    K.text_c(dl, cx, cy + 20, cw, 17, C.label, K.fit(title, 17, cw - 32, 'semibold'), 'semibold');
    for i, l in ipairs(mlines) do K.text_c(dl, cx, cy + 44 + (i - 1) * 18, cw, 14, C.label2, l); end
    local by = cy + bodyh;
    W.btn_rects = {};
    for i, r in ipairs(btns) do
        local bx, bw, byy;
        if (stacked) then bx, bw, byy = cx + 16, cw - 32, by + (i - 1) * (bh + 8);
        else bw = (cw - 32 - 8 * (#btns - 1)) / #btns; bx, byy = cx + 16 + (i - 1) * (bw + 8), by; end
        local style = (i == 1 and r.item ~= 'escape') and 'filled' or 'gray';
        if (K.button(dl, z, bx, byy, bw, bh, r.title, style, 16)) then
            if (r.item == 'escape') then env.press('escape'); else env.pick(r.item, r.title); end
        end
        W.btn_rects[i] = { bx, byy, bw, bh, r.item };
    end
    return { family = 'alert', rows = #btns, tappable = #btns, rect = { cx, cy, cw, ch }, question = msg, buttons = btns };
end

-- bags: the storage window's bags, with their fill; Find: every item in them
function W.bag_info()
    local out = {};
    for _, b in ipairs(G.bags()) do out[b.id] = b; end
    return out;
end
function W.draw_bags(dl, env, t, rows, name)
    local C = K.C;
    local list = {};
    for _, r in ipairs(rows) do if (not r.close) then list[#list + 1] = r; end end
    local info = W.bag_info();
    local tab = W.tab[name] or 1;
    local rh = K.compact and 36 or 40;
    local SEG = 40;
    local body = SEG + math.max(#list, 6) * rh + 16;
    local x, y, w, h, HEAD, FOOT = sheet_rect(env, body);
    env.hit(x, y, w, h);
    W.panel(env, dl, x, y, w, h, K.R.sheet, 248);
    local z = wzone(x, y, w, h);
    local sub = (tostring(t.question or '') ~= '') and t.question or (W.SUB[name] or 'Choose a bag');
    head(dl, x, y, w, W.TITLE[name] or 'Storage', sub);
    local seg = W.segmented(dl, z, x + 16, y + HEAD, w - 32, 30, { 'Bags', 'Find an item' }, tab);
    if (seg and seg ~= tab) then W.tab[name] = seg; tab = seg; K.haptic('light'); end
    local ly, lh = y + HEAD + SEG, h - HEAD - FOOT - SEG;
    local tappable, shown = 0, 0;
    local secs = { { rows = {} } };
    if (tab == 1) then
        for _, r in ipairs(list) do
            local b = info[W.BAG[r.cap] or -1];
            local value, frac = nil, nil;
            if (b) then value = ('%d / %d'):format(b.count, b.max); frac = (b.max > 0) and (b.count / b.max) or 0; end
            local look = W.LOOK[r.cap] or { 'chest', 'archivebox.fill', 'orange' };
            secs[1].rows[#secs[1].rows + 1] = { key = tostring(r.item), title = r.title, h = rh, icon = look[1], icon_bg = C[look[3]] or C.orange,
                value = value or (b == nil and r.known and W.BAG[r.cap] and 'locked' or nil), value_col = (frac and frac >= 1) and C.red or nil,
                title_col = r.known and nil or C.label2, sub = frac and ((frac >= 1) and 'Full' or nil) or nil, frac = frac, chevron = true };
        end
    else
        -- every item of this window's bags, A to Z, with the bag it is in (a tap: that bag)
        local all = {};
        for _, r in ipairs(list) do
            local id = W.BAG[r.cap];
            if (id and info[id]) then
                for _, it in ipairs(G.bag_items(id)) do all[#all + 1] = { it = it, row = r }; end
            end
        end
        local q = tostring(W.find or ''):lower();
        table.sort(all, function (a, b) return tostring(a.it.name) < tostring(b.it.name); end);
        for _, e in ipairs(all) do
            if (q == '' or tostring(e.it.name):lower():find(q, 1, true)) then
                secs[1].rows[#secs[1].rows + 1] = { key = tostring(e.row.item), title = e.it.name, sub = e.row.title, h = rh + 6,
                    value = (e.it.count or 1) > 1 and ('x' .. e.it.count) or nil, it = e.it,
                    icon = G.item_icon(e.it.id) and { image = G.item_icon(e.it.id) } or 'bag', icon_bg = (not G.item_icon(e.it.id)) and C.fill or nil };
            end
        end
        if (#secs[1].rows == 0) then secs[1].rows[1] = { title = (q ~= '') and 'Nothing by that name' or 'These bags are empty', title_col = C.label2, h = rh }; end
    end
    shown = #secs[1].rows;
    if (env.nat) then
        local nsec = { { key = 'w', title = '', rows = {} } };
        local sig = { name, tostring(tab), W.find or '' };
        for _, r in ipairs(secs[1].rows) do
            local img = r.it and env.nat.item_image and env.nat.item_image(r.it.id) or ('sf:' .. ((W.LOOK[r.title] or {})[2] or 'archivebox.fill'));
            nsec[1].rows[#nsec[1].rows + 1] = { key = r.key or '', title = r.title, sub = r.sub, trailing = r.value, image = img, flags = r.key and '' or 'x' };
            sig[#sig + 1] = (r.key or '') .. r.title .. (r.value or '');
        end
        if (tab == 2 and env.nat.use and env.nat.use('search')) then
            env.nat.search('world_find', x + 16, ly, w - 32, 36, 'Item name', W.find, false);
            for _, ev in ipairs(env.nat.take('world_find')) do if (ev.kind == 'text' or ev.kind == 'change') then W.find = ev[1] or ''; end end
            ly, lh = ly + 42, lh - 42;
        end
        env.nat.list('world', x, ly, w, lh, 'rows', env.nat.row_h(K.compact), false, table.concat(sig, '|'), nsec);
        for _, ev in ipairs(env.nat.take('world')) do
            if (ev.kind == 'select') then for _, r in ipairs(list) do if (tostring(r.item) == ev[1]) then pick_row(env, name, r); end end end
        end
        local L = env.nat.layouts and env.nat.layouts.world;
        tappable = L and L.geo and #L.geo.cells or 0;
    else
        -- the fill bar under each bag's name (drawn rows)
        for _, r in ipairs(secs[1].rows) do
            if (r.frac) then
                local frac = r.frac;
                r.draw = function (dl2, tx, cy, tw, rh2, row)
                    local vs = row.value or '';
                    local vw = K.tw(vs, K.T.body) + 10;
                    K.text(dl2, tx, cy + 7, K.T.body, row.title_col or C.label, K.fit(row.title, K.T.body, tw - vw));
                    K.text_r(dl2, tx + tw, cy + 7, K.T.body, row.value_col or C.label2, vs);
                    K.bar(dl2, tx, cy + rh2 - 11, tw, 4, frac, (frac >= 1) and C.red or (frac >= 0.85) and C.orange or C.green, C.fill);
                end;
            end
        end
        local tapped = K.list(dl, z, K.scroll('fu_world_' .. name .. tab), x, ly, w, lh, secs, { top = -6 });
        if (tapped) then for _, r in ipairs(list) do if (tostring(r.item) == tapped.key) then pick_row(env, name, r); end end end
        for _, r in ipairs(secs[1].rows) do if (r.key) then tappable = tappable + 1; end end
        W.drawn = { x = x, y = ly, w = w, h = lh, row = rh, keys = list, secs = secs };
    end
    foot(dl, z, env, x, y + h - FOOT + 8, w, rows);
    W.seg_rect = { x + 16, y + HEAD, w - 32, 30 };
    return { family = 'bags', rows = (tab == 1) and #list or shown, tappable = tappable, rect = { x, y, w, h }, question = sub, tab = tab, list = list };
end

-- config: each row of the window a segmented control; a slider row - / +
function W.draw_config(dl, env, t, rows, name)
    local C = K.C;
    local gs = W.groups(rows);
    local RH = 52;
    for _, g in ipairs(gs) do if (g.help) then RH = 72; end end   -- (a help line over each row: taller rows)
    local x, y, w, h, HEAD, FOOT = sheet_rect(env, #gs * RH + 12);
    env.hit(x, y, w, h);
    W.panel(env, dl, x, y, w, h, K.R.sheet, 248);
    local z = wzone(x, y, w, h);
    local sub = (tostring(t.question or '') ~= '') and t.question or 'Tap a value to set it.';
    head(dl, x, y, w, W.TITLE[name] or 'Config', sub);
    local ly, lh = y + HEAD, h - HEAD - FOOT;
    local s = K.scroll('fu_world_cfg_' .. name);
    local total = #gs * RH + 12;
    local off = K.scroll_apply(s, z, 'y', total - lh);
    K.clip(dl, x, ly, w, lh);
    local gx, gw = x + 16, w - 32;
    K.rect(dl, gx, ly - off, gw, #gs * RH, C.grouped or C.fill, 12);
    W.cells = {};
    local tappable = 0;
    for gi, g in ipairs(gs) do
        local ry = ly - off + (gi - 1) * RH;
        if (ry + RH > ly and ry < ly + lh) then   -- (a row out of view: nothing drawn, nothing to tap)
        local label = g.label or ('Setting ' .. gi);
        local lw = g.label and math.min(K.tw(label, 13) + 12, gw * 0.36) or 0;
        if (g.label) then K.text(dl, gx + 12, K.vc(ry, RH, 13), 13, C.label, K.fit(label, 13, lw - 12)); end
        local hy = 0;   -- (the help line: over the control, the control lower in the row)
        if (g.help) then K.text(dl, gx + 12, ry + 7, 12, C.label2, K.fit(g.help, 12, gw - 24)); hy = 14; end
        ry = ry + hy;
        local sx, sw = gx + 10 + lw, gw - 20 - lw;
        if (g.slider and (ry + 8 < ly or ry + 44 > ly + lh)) then
            K.text(dl, sx + 2, K.vc(ry, RH, 13), 13, C.label2, 'Adjust');
        elseif (g.slider) then
            local it = g.items[1];
            K.text(dl, sx + 2, K.vc(ry, RH, 13), 13, C.label2, 'Adjust');
            local bw = 56;
            if (K.button(dl, z, sx + sw - 2 * bw - 8, ry + 8, bw, 36, '-', 'gray', 18)) then env.pick(it.item, 'slider'); env.press('left'); end
            if (K.button(dl, z, sx + sw - bw, ry + 8, bw, 36, '+', 'gray', 18)) then env.pick(it.item, 'slider'); env.press('right'); end
            W.cells[#W.cells + 1] = { sx + sw - 2 * bw - 8, ry + 8, bw, 36, it.item, '-' };
            W.cells[#W.cells + 1] = { sx + sw - bw, ry + 8, bw, 36, it.item, '+' };
            tappable = tappable + 1;
        else
            local labs, sel = {}, 0;
            for i, it in ipairs(g.items) do labs[i] = it.title; if (it.on) then sel = i; end end
            local seg = (ry + 10 >= ly and ry + 42 <= ly + lh) and W.segmented(dl, z, sx, ry + 10, sw, 32, labs, sel) or W.segmented(dl, nil, sx, ry + 10, sw, 32, labs, sel);
            if (seg) then local it = g.items[seg]; env.pick(it.item, it.title); K.haptic('light'); end
            local cw = (sw - 4) / #labs;
            for i, it in ipairs(g.items) do W.cells[#W.cells + 1] = { sx + 2 + (i - 1) * cw, ry + 10, cw, 32, it.item, it.title }; end
            tappable = tappable + #g.items;
        end
        if (gi < #gs) then K.hairline(dl, gx + 12, ry - hy + RH - 0.5, gx + gw); end
        end
    end
    K.unclip(dl);
    K.scrollbar(dl, x + w - 4, ly, lh, off, total);
    W.drawn = { x = x, y = ly, w = w, h = lh, off = off };
    -- the foot: the window's own OK (filled) and Cancel when it has them, else Close; Show original always
    local acts = {};
    for _, r in ipairs(rows) do if (W.ACTION[r.cap:lower()]) then acts[#acts + 1] = r; end end
    table.sort(acts, function (a, b) return a.cap:lower() == 'cancel' and b.cap:lower() == 'ok'; end);
    local na = W.action_foot(dl, z, env, x, y + h - FOOT + 8, w, acts);
    if (na > 0) then tappable = tappable + na; else foot(dl, z, env, x, y + h - FOOT + 8, w, rows); end
    local items = 0;
    for _, g in ipairs(gs) do items = items + #g.items; end
    return { family = 'config', rows = items, groups = #gs, tappable = tappable, rect = { x, y, w, h }, question = sub };
end

-- the foot of a window with its own buttons: Show original, then the window's OK (filled), Cancel and the rest, each
-- picked in the game's window; returns how many it drew (0: none, the caller draws the Close foot)
local function action_foot(dl, z, env, x, fy, w, acts)
    if (#acts == 0) then return 0; end
    local n = #acts + 1;
    local bw = (w - 32 - 8 * (n - 1)) / n;
    if (env.show_original_on and K.button(dl, z, x + 16, fy, bw, 44, 'Show original', 'gray', 15)) then env.show_original(); end   -- (r17f1) Show original gone (Onzozo: "it kind of wrecks the game")
    W.original_rect = env.show_original_on and { x + 16, fy, bw, 44 } or nil;
    W.cells = W.cells or {};
    for i, r in ipairs(acts) do
        local bx = x + 16 + i * (bw + 8);
        if (K.button(dl, z, bx, fy, bw, 44, r.cap, (r.cap:lower() == 'ok') and 'filled' or 'gray', 15)) then env.pick(r.item, r.cap); end
        W.cells[#W.cells + 1] = { bx, fy, bw, 44, r.item, r.cap, foot = true };
    end
    W.close_rect = nil;
    return #acts;
end
W.action_foot = action_foot;

-- entry: a typing window (search by name, a level range, Monstrosity's numbers). Each field a row: its name, a pencil,
-- a tap hands it to the compose bar (env.text_entry: the game's field picked, its input line under iOS's keyboard,
-- Send is the game's Enter). OK / Cancel (and Unsort) are the window's own, in the foot
function W.draw_entry(dl, env, t, rows, name)
    local C = K.C;
    local fields, acts = {}, {};
    for _, r in ipairs(rows) do if (r.known) then acts[#acts + 1] = r; else fields[#fields + 1] = r; end end
    W.by_layout(fields);
    table.sort(acts, function (a, b)
        local ra = (a.cap:lower() == 'ok') and 1 or (a.cap:lower() == 'cancel') and 3 or 2;
        local rb = (b.cap:lower() == 'ok') and 1 or (b.cap:lower() == 'cancel') and 3 or 2;
        if (ra ~= rb) then return ra > rb; end
        return a.item < b.item;
    end);
    local RH = 52;
    local x, y, w, h, HEAD, FOOT = sheet_rect(env, #fields * RH + 12);
    env.hit(x, y, w, h);
    W.panel(env, dl, x, y, w, h, K.R.sheet, 248);
    local z = wzone(x, y, w, h);
    local sub = (tostring(t.question or '') ~= '') and t.question or (W.SUB[name] or 'Tap a field to type');
    head(dl, x, y, w, W.TITLE[name] or 'Search', sub);
    local ly, lh = y + HEAD, h - HEAD - FOOT;
    local gx, gw = x + 16, w - 32;
    K.clip(dl, x, ly, w, lh);
    K.rect(dl, gx, ly, gw, #fields * RH, C.grouped or C.fill, 12);
    W.cells = {};
    local tappable = 0;
    local names = W.ENTRY[name] or {};
    for i, f in ipairs(fields) do
        local ry = ly + (i - 1) * RH;
        if (ry + RH <= ly + lh) then
            local nm = names[i] or {};
            local label = f.label or (f.help and tostring(f.help) ~= '' and tostring(f.help)) or nm[1] or ('Field ' .. i);
            local ph = nm[2] or 'Type, then Send';
            local lw = math.min(K.tw(label, 15) + 16, gw * 0.45);
            K.text(dl, gx + 14, K.vc(ry, RH, 15), 15, C.label, K.fit(label, 15, lw - 16));
            K.text(dl, gx + 14 + lw, K.vc(ry, RH, 15), 15, C.label3 or C.label2, K.fit(ph, 15, gw - lw - 56));
            K.glyph(dl, 'pencil', gx + gw - 24, ry + RH * 0.5, 16, C.tint or C.label2);
            if (i < #fields) then K.hairline(dl, gx + 14, ry + RH - 0.5, gx + gw); end
            if (K.hit(z, 'tap', gx, ry, gw, RH)) then
                if (env.text_entry) then env.text_entry(f.item, { label = label, placeholder = ph, window = name });
                else env.pick(f.item, label); end
                K.haptic('light');
            end
            W.cells[#W.cells + 1] = { gx, ry, gw, RH, f.item, label, field = true };
            tappable = tappable + 1;
        end
    end
    K.unclip(dl);
    W.drawn = { x = x, y = ly, w = w, h = lh, off = 0 };
    if (action_foot(dl, z, env, x, y + h - FOOT + 8, w, acts) > 0) then tappable = tappable + #acts;
    else foot(dl, z, env, x, y + h - FOOT + 8, w, rows); end
    return { family = 'entry', rows = #fields, tappable = tappable, rect = { x, y, w, h }, question = sub, fields = #fields };
end

--[[ draw: env = { x, w, bottom, top, material, hit, flog, nat, press, pick, show_original, name } - as Gen.draw's.
     Returns W.last. --]]
function W.draw(dl, env)
    local name = W.short(env.name);
    local fam = W.FAMILY[name];
    if (fam == nil) then return nil; end
    local t = W.items(name);
    local rows = W.rows(t);
    if (W.armed and W.armed.name ~= name) then W.armed = nil; end   -- (another window: nothing stays armed)
    -- (r17g) one window instance: a new name, or the same name after 0.3 s not drawn, is a new instance (an alert's
    -- choice is bound to the instance it was made on)
    local now = G.now();
    if (W.seen ~= name or now - (W.drawn_at or -10) > 0.3) then W.inst = (W.inst or 0) + 1; end
    W.drawn_at, W.drawn_name = now, name;
    if (W.seen ~= name) then W.seen = name; env.flog(('world: %s (%s, %d items)'):format(name, fam, #rows)); end
    local DEF = { menu = 'Choose', jobs = 'Job', bags = 'Storage', entry = 'Search', config = 'Config' };
    W.cur_title, W.pg = W.TITLE[name] or DEF[fam] or 'Choose', nil;
    W.framing = fam ~= 'alert';   -- (the alert is a card of its own)
    local r;
    if (fam == 'menu') then r = W.draw_menu(dl, env, t, rows, name);
    elseif (fam == 'alert') then r = W.draw_alert(dl, env, t, rows, name);
    elseif (fam == 'bags') then r = W.draw_bags(dl, env, t, rows, name);
    elseif (fam == 'jobs') then r = W.draw_jobs(dl, env, t, rows, name);
    elseif (fam == 'entry') then r = W.draw_entry(dl, env, t, rows, name);
    else r = W.draw_config(dl, env, t, rows, name); end
    if (W.pg) then   -- (router) the frame's Close: the window's own way out, as the foot's
        local pg = W.pg; W.pg = nil;
        env.page.finish(dl, pg);
        if (pg.close) then
            local cl = close_of(rows);
            if (cl) then env.pick(cl.item, cl.title); else env.press('escape'); end
        end
        r.framed = true;
    end
    r.name = name;
    r.original = W.original_rect ~= nil or r.native;
    W.last = r;
    return r;
end
function W.clear() W.armed = nil; W.seen, W.last, W.drawn, W.btn_rects, W.cells, W.original_rect, W.close_rect = nil, nil, nil, nil, nil, nil, nil; end

return W;
