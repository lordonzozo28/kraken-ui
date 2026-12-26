-- scenarios_compare.lua (r17o, Onzozo on his level 75 BST: "Need to know the equipment stats and need to be able to compare
-- equipment"): the Equipment picker's rows with their stat lines, the compare card (the candidate's whole text beside
-- what is worn, what changes), an augmented item, a Japanese-named item, an item the job cannot wear, the Items record's
-- augments and Compare, and Gear Builder's picker. The items are the game's own records (name, level, jobs, flags and
-- description as the client's item DATs hold them, read through host/addons/res.c: tools/itemstats/export.lua); the
-- augment bytes are made up for the preview (their decoding is xi_item_info's, the same on the phone).
-- run.lua's "compare check (r17o)" block reads sc.compare: the card's text inside its card, Equip / Close on the screen.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local G = require('xi_ui_game');
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local by = {};
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do local stem = sc.name:match('^v14/(.*)$'); if (stem) then by[stem] = sc; end end

    -- the client's records (tools/itemstats/export.lua; Shift-JIS bytes as the host's shim hands them over)
    local REC = {
        [15523] = { "Chivalrous Chain", 5, 0, 512, lv = 60, jobs = 0x7FFFFE, flags = 0x804, d = "DEF:4 STR+3 Accuracy+5\n\"Store TP\"+1" },
        [11578] = { "Tiercel Necklace", 5, 0, 512, lv = 74, jobs = 0x4F2A44, flags = 0x9804, d = "Haste+1% \"Subtle Blow\"+5" },
        [13056] = { "Peacock Charm", 5, 0, 512, lv = 33, jobs = 0x7FFFFE, flags = 0x8804, d = "\239&-10 Accuracy+10 \nRanged Accuracy+10" },
        [16297] = { "Shepherd's Chain", 5, 0, 512, lv = 60, jobs = 0x4E6A64, flags = 0xF854, d = "Pet: Damage taken-2%" },
        [13143] = { "Opo-opo Necklace", 5, 0, 512, lv = 61, jobs = 0x7FFFFE, flags = 0x804, d = "DEX+1 \239#+3 \nWhile asleep: \"Regain\"+25" },
        [27508] = { "Unmoving Collar", 5, 0, 512, lv = 99, jobs = 0x7FFFFE, flags = 0xF854, d = "DEF:10 VIT+8 CHR+8 \"Resist Charm\"+8\nEnmity+9\nUnity Ranking: Accuracy+1\129`5" },
        [15506] = { "Parade Gorget", 5, 0, 512, lv = 50, jobs = 0x180, flags = 0xE854, d = "DEF:5 MP+10\nLatent effect: Adds \"Refresh\" effect" },
        [16271] = { "Lieut. Gorget", 5, 0, 512, lv = 65, jobs = 0x7FFFFE, flags = 0xF850, d = "Accuracy+4 Magic Accuracy+2 Enmity-1" },
        [13646] = { "Amemet Mantle +1", 5, 0, 32768, lv = 61, jobs = 0x4B7FE6, flags = 0x820, d = "DEF:8 STR+2 Attack+15 \nRanged Attack+15" },
        [13591] = { "Behemoth Mantle", 5, 0, 32768, lv = 60, jobs = 0x4B7FE6, flags = 0x824, d = "DEF:12 HP+20 Attack+5" },
        -- (Japanese) Tiercel Necklace as a Japanese client holds it: its name and text in Shift-JIS (the item's own ja
        -- record), here under an id of its own (G.item caches by id)
        [65001] = { "\131^\129[\131Z\131\139\131l\131b\131N\131\140\131X", 5, 0, 512, lv = 74, jobs = 0x4F2A44, flags = 0x9804,
            d = "\131w\131C\131X\131g+1% \131\130\131N\131V\131\131+5" },
    };
    -- augments: STR+3, "Store TP"+3, Pet: Accuracy+5 Rng. Acc.+5, Pet: Attack+4 Rng. Atk.+4 (system 1: id low byte,
    -- then id high bits | value << 3)
    local AUG = string.char(2, 0, 0x00, 0x02 + 2 * 8, 0x8E, 2 * 8, 0x60, 4 * 8, 0x61, 3 * 8, 0, 0);

    local saved;
    local function stage_bst(o)
        saved = { items0 = MOCK.items[0], items8 = MOCK.items[8], items10 = MOCK.items[10], equipped = MOCK.equipped, extra = MOCK.extra,
            more = MOCK.more_items, job = MOCK.main_job, lvl = MOCK.main_lvl };
        MOCK.more_items = setmetatable({}, { __index = function (_, id) return REC[id] or (saved.more and saved.more[id]); end });
        MOCK.main_job, MOCK.main_lvl = 9, 75;
        MOCK.members[0].job = 9;
        local inv = {};
        for _, e in ipairs(saved.items0) do inv[#inv + 1] = e; end
        inv[#inv + 1] = { 13646, 1 };   -- the augmented mantle, in Inventory
        inv[#inv + 1] = { 27508, 1 };
        MOCK.items[0] = inv;
        MOCK.items[8] = { { 15523, 1, 5 }, { 11578, 1 }, { 13056, 1 }, { 16297, 1 }, { 13143, 1 }, { 16271, 1 }, { 15506, 1 }, { 13591, 1, 5 } };
        MOCK.items[10] = o and o.ja and { { 65001, 1 } } or {};
        local eq = {};
        for k, v in pairs(saved.equipped or {}) do eq[k] = v; end
        eq[9] = 8 * 256 + 0;    -- the neck: Chivalrous Chain (Wardrobe, slot 0)
        eq[15] = 8 * 256 + 7;   -- the back: Behemoth Mantle
        MOCK.equipped = eq;
        local ex = {};
        for k, v in pairs(saved.extra or {}) do ex[k] = v; end
        ex[13646] = AUG;
        MOCK.extra = ex;
        G.bags_invalidate();
    end
    local function unstage()
        if (saved == nil) then return; end
        MOCK.items[0], MOCK.items[8], MOCK.items[10] = saved.items0, saved.items8, saved.items10;
        MOCK.equipped, MOCK.extra, MOCK.more_items = saved.equipped, saved.extra, saved.more;
        MOCK.main_job, MOCK.main_lvl = saved.job, saved.lvl;
        MOCK.members[0].job = saved.job or 4;
        saved = nil;
        G.bags_invalidate();
    end
    local function Eq() return F.ctx.pages and F.ctx.pages.Equipment or require('xi_ui_equip'); end
    local function card_for(slot, name)
        local list, worn = G.gear_for(slot, true);
        for _, g in ipairs(list) do if (g.name == name) then Eq().open_card(slot, g, worn); return; end end
        error('scenarios_compare: no ' .. name .. ' for slot ' .. slot);
    end

    local list = {};
    local THEMES = { { '', nil }, { '_ffxi', 'ffxi' }, { '_light', 'light' } };
    local function add(name, from, o)
        local sc0 = by[from];
        if (sc0 == nil) then error('scenarios_compare: no v14/' .. from); end
        for _, th in ipairs(o.themes or { THEMES[1] }) do
            list[#list + 1] = { name = 'r17o/' .. name .. th[1], float = true, frames = 3, drawer_model = true, theme = th[2] or 'dark',
                real_band = sc0.real_band, compare = o.compare,
                setup = function (scr)
                    sc0.setup(scr);
                    Fl.cfg.theme = th[2];
                    stage_bst(o);
                    K.scroll_reset('fu_cmp'); K.scroll_reset('fu_equip_pick');
                    if (o.extra) then o.extra(scr); end
                end,
                teardown = function (scr)
                    local E = Eq();
                    E.card, E.slot, E.sel = nil, nil, nil;
                    local Bg = package.loaded['xi_ui_bags'];
                    if (Bg) then Bg.detail, Bg.compare = nil, nil; end
                    unstage();
                    Fl.cfg.theme = nil;
                    if (sc0.teardown) then sc0.teardown(scr); end
                end };
        end
    end
    -- 1. the Neck picker: the stat line under each name, what BST 75 cannot wear after, marked and why
    add('pick_neck', 'equip_change', { themes = THEMES, compare = { pick = true },
        extra = function () Eq().sel = nil; Eq().slot = 9; Eq().card = nil; end });
    -- 2. the card: Tiercel Necklace beside the Chivalrous Chain worn
    add('card_neck', 'equip_change', { themes = THEMES, compare = { card = true },
        extra = function () Eq().slot = 9; card_for(9, 'Tiercel Necklace'); end });
    -- 3. an augmented item (its bytes decoded) beside the mantle worn
    add('card_aug', 'equip_change', { themes = THEMES, compare = { card = true, aug = true },
        extra = function () Eq().slot = 15; card_for(15, 'Amemet Mantle +1'); end });
    -- 4. a Japanese-named item (Shift-JIS through xi_text), its row and its card
    add('pick_ja', 'equip_change', { ja = true, compare = { pick = true },
        extra = function () Eq().slot = 9; Eq().card = nil; end });
    add('card_ja', 'equip_change', { ja = true, compare = { card = true },
        extra = function () Eq().slot = 9; card_for(9, require('xi_text').game(REC[65001][1])); end });
    -- 5. what BST 75 cannot wear: level 99, and not for BST
    add('card_unwearable', 'equip_change', { themes = THEMES, compare = { card = true, off = true },
        extra = function () Eq().slot = 9; card_for(9, 'Unmoving Collar'); end });
    add('card_notjob', 'equip_change', { compare = { card = true, off = true },
        extra = function () Eq().slot = 9; card_for(9, 'Parade Gorget'); end });
    -- 6. Items: the augmented mantle's record (its augments, Compare), and its card
    local function items_detail(cmp)
        return function ()
            local Bg = require('xi_ui_bags');
            Fl.open('Bags', F.ctx);
            Bg.sel, Bg.filter, Bg.selecting = 0, 1, false;
            for _, e in ipairs(G.bag_items(0)) do if (e.name == 'Amemet Mantle +1') then Bg.detail = e; end end
            if (Bg.detail == nil) then error('scenarios_compare: no mantle in Inventory'); end
            Bg.detail_at = -100;
            if (cmp) then Bg.compare = Bg.detail.bag .. ':' .. Bg.detail.slot; end
        end
    end
    add('items_record', 'items', { themes = THEMES, compare = { items = true }, extra = items_detail(false) });
    add('items_card', 'items', { compare = { card = true, aug = true }, extra = items_detail(true) });
    return list;
end
