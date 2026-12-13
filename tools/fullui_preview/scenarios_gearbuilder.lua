-- scenarios_gearbuilder.lua (Gear Builder, phase 2; preview/v20/gb): the Gear Builder page in its drawer, over a copy
-- of the BLM rules file (tools/gearbuilder/out/BLM.rules.lua) and the engine in tools/gearbuilder, in the three themes:
-- the Sets list (and a tag), a set, a slot's picker, the Rules list, a rule's sheet, Add a condition, Add a set, the
-- three flows (and zoomed in), Try it (precast and midcast), a saved edit's bar, an empty folder, a broken file.
return function (MOCK, F, REG, K, STAGE)
    local Fl = require('xi_ui_float');
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok11, v11 = pcall(dofile, here .. '/scenarios11.lua');
    if (not ok11) then error(v11); end
    local by = {};
    for _, sc in ipairs(v11(MOCK, F, REG, K, STAGE)) do local stem = sc.name:match('^v14/(.*)$'); if (stem) then by[stem] = sc; end end
    local GBR = here .. '/../gearbuilder';
    -- (r17r3) one folder per run: the suite runs run.lua three times at once, and a shared gb_preview was emptied by one
    -- run under another (the "only under load" errors: a missing BST.rules, a layout fed half a file)
    local SIM = os.getenv('GB_SIM');
    if (SIM == nil) then local u = os.tmpname(); os.remove(u); SIM = u .. '_gb_preview'; end
    SIM = SIM .. '/';
    local function sh(s) os.execute(s .. ' >/dev/null 2>&1'); end
    -- three folders: the real file, none, a broken one
    local function folder(kind)
        local d = SIM .. kind .. '/';
        sh(("rm -rf '%s'; mkdir -p '%sbuilder'"):format(d, d));
        if (kind == 'blm' or kind == 'blm_prev') then sh(("cp '%s/out/BLM.rules.lua' '%sbuilder/BLM.rules.lua'"):format(GBR, d)); end
        if (kind == 'blm_prev') then sh(("cp '%s/out/BLM.rules.lua' '%sbuilder/BLM.rules.prev.lua'"):format(GBR, d)); end
        local job = kind:match('^job_(%u+)$');   -- (an imported job's rules, as the bundle ships them)
        if (job) then sh(("cp '%s/jobs/Rinna_100001/builder/%s.rules.lua' '%sbuilder/%s.rules.lua'"):format(GBR, job, d, job)); end
        if (kind == 'broken') then
            local f = io.open(d .. 'builder/BLM.rules.lua', 'w');
            f:write('return { format = 1, job = "BLM", sets = { Idle = { tags = { "idle" }, items = { Head = "Befouled Crown" } } },\n  rules = { { id = "r01", when = { "idle" } equip = { "Idle" } } } }\n');
            f:close();
        end
        return d;
    end
    local GEAR = {
        -- (r17o) the two the preview has the game's records for carry their ids: their rows show the stat line
        Head = { { name = 'Wicce Petasos +3', bag_name = 'Wardrobe', id = 23423 }, { name = 'Ea Hat +1', bag_name = 'Wardrobe 2' },
            { name = 'Agwu\'s Cap', bag_name = 'Wardrobe 3', id = 23759 }, { name = 'Befouled Crown', bag_name = 'Inventory' },
            { name = 'Pixie Hairpin +1', bag_name = 'Wardrobe' } },
    };
    local list = {};
    local THEMES = { { '', nil }, { '_ffxi', 'ffxi' }, { '_light', 'light' } };
    local function add(name, o)
        local sc0 = by[o.base or 'idle'];
        if (sc0 == nil) then error('scenarios_gearbuilder: no v14/' .. tostring(o.base or 'idle')); end
        for _, th in ipairs(o.themes or THEMES) do
            list[#list + 1] = { name = 'v20/gb_' .. name .. th[1], float = true, frames = 3, drawer_model = true,
                real_band = sc0.real_band, theme = th[2] or 'dark',
                setup = function (scr)
                    sc0.setup(scr);
                    Fl.cfg.theme = th[2];
                    local P = F.ctx.pages['Gear Builder'];
                    if (P == nil) then error('scenarios_gearbuilder: no Gear Builder page'); end
                    P.GB.cache = {};
                    P.sim = { job = o.job or 'BLM', dir = folder(o.folder or (o.job and ('job_' .. o.job)) or 'blm'), engine = GBR .. '/GearBuilder.lua', gear = GEAR };
                    P.tab, P.view, P.tag, P.flow, P.zoom, P.pan, P.msg, P.confirm = o.tab or 1, nil, 1, 1, nil, nil, nil, nil;
                    P.try.moment, P.try.spell = 2, 1;
                    for _, id in ipairs({ 'gb_sets', 'gb_set', 'gb_rules', 'gb_rule', 'gb_pick', 'gb_try' }) do K.scroll_reset(id); end
                    P.live_sim, P.names_sim, P.others_sim = o.live, o.names, o.others;
                    -- (easy) the Simple view is the first screen; the older states are the Advanced tabs
                    P.mode, P.tut, P.easy_all, P.pending_capture = o.mode or 'adv', o.tut or false, o.all or false, nil;
                    P.GB.easy_seen_mem = (o.tut == nil);
                    K.scroll_reset('gb_easy');
                    P.GB.dir = P.sim.dir;
                    if (o.extra) then o.extra(P); end
                    if (o.base == nil) then Fl.open('Gear Builder', F.ctx); end
                end,
                teardown = function (scr)
                    local P = F.ctx.pages['Gear Builder'];
                    if (P) then P.sim, P.view, P.tab, P.msg = nil, nil, 1, nil; P.live_sim, P.names_sim, P.others_sim = nil, nil, nil; P.mode, P.tut, P.pending_capture = 'easy', nil, nil; P.GB.easy_seen_mem = nil; end
                    Fl.cfg.theme = nil;
                    if (sc0.teardown) then sc0.teardown(scr); end
                end };
        end
    end
    local ONE = { THEMES[1] };
    add('sets', { tab = 1 });
    add('sets_tag', { tab = 1, themes = ONE, extra = function (P) P.tag = 3; end });
    add('set', { tab = 1, extra = function (P) P.view = { kind = 'set', name = 'Nuke' }; end });
    add('item', { tab = 1, themes = ONE, extra = function (P) P.view = { kind = 'item', name = 'Nuke', slot = 'Head', back = { kind = 'set', name = 'Nuke' } }; end });
    -- (r17o) the compare card from the picker's (i): Agwu's Cap beside the set's Wicce Petasos +3, "Use in set"
    add('item_compare', { tab = 1, extra = function (P)
        local Cmp = require('xi_ui_compare');
        local G = require('xi_ui_game');
        local item = { name = 'Wicce Petasos +3', bag_name = 'Wardrobe', id = 23423 };
        local back = { kind = 'item', name = 'Nuke', slot = 'Head', back = { kind = 'set', name = 'Nuke' } };
        P.view = { kind = 'compare', name = 'Nuke', slot = 'Head', item = item, back = back, title_b = 'Worn now',
            a = Cmp.entry(23423, G.item(23423), nil, { name = item.name, where = 'Wardrobe' }),
            b = Cmp.entry(23759, G.item(23759), nil, { name = 'Agwu\'s Cap' }) };
        K.scroll_reset('gb_cmp');
    end });
    add('rules', { tab = 2 });
    add('rule', { tab = 2, extra = function (P) P.view = { kind = 'rule', i = 23 }; end });
    add('rule_burst', { tab = 2, themes = ONE, extra = function (P) P.view = { kind = 'rule', i = 29 }; end });
    add('add_cond', { tab = 2, themes = ONE, extra = function (P) P.view = { kind = 'add_cond', i = 23, back = { kind = 'rule', i = 23 } }; end });
    add('add_set', { tab = 2, themes = ONE, extra = function (P) P.view = { kind = 'add_set', i = 23, back = { kind = 'rule', i = 23 } }; end });
    add('flow_spell', { tab = 3 });
    add('flow_idle', { tab = 3, themes = ONE, extra = function (P) P.flow = 2; end });
    add('flow_ja', { tab = 3, themes = ONE, extra = function (P) P.flow = 3; end });
    add('flow_zoom', { tab = 3, themes = ONE, extra = function (P) P.zoom = 1; end });
    add('try_mid', { tab = 4 });
    add('try_pre', { tab = 4, themes = ONE, extra = function (P) P.try.moment = 1; end });
    add('saved', { tab = 2, folder = 'blm_prev', themes = ONE, extra = function (P) P.msg = { text = 'Saved: moved up.', t = math.huge, kind = 'ok' }; end });
    add('empty', { tab = 1, folder = 'none', themes = ONE });
    add('equip_save', { base = 'equip' });
    add('broken', { tab = 1, folder = 'broken', themes = ONE });
    -- the imported jobs: the biggest lists, a rule with labelled composite conditions, a pet job's flow, Try it
    add('rules_rdm', { tab = 2, job = 'RDM', themes = ONE });
    add('rules_nin', { tab = 2, job = 'NIN', themes = ONE });
    add('rule_nin', { tab = 2, job = 'NIN', themes = ONE, extra = function (P) P.view = { kind = 'rule', i = 4 }; end });
    add('rules_bst', { tab = 2, job = 'BST', themes = ONE });
    add('rules_pup', { tab = 2, job = 'PUP', themes = ONE });
    add('sets_rdm', { tab = 1, job = 'RDM', themes = ONE });
    add('flow_pup', { tab = 3, job = 'PUP', themes = ONE, extra = function (P) P.flow = 2; end });
    add('flow_rdm', { tab = 3, job = 'RDM', themes = ONE });
    add('try_nin', { tab = 4, job = 'NIN', themes = ONE });
    -- (r17n) what runs, from LuAshitacast's own lines, and the one button; Match; Wear it when; a second character's start
    local LIVE_ON = { state = 'builder', col = 'green', act = 'off', act_label = 'Use BLM.lua', text = 'Active: Gear Builder runs BLM now (37 rules, 44 sets).' };
    add('live_on', { tab = 1, live = LIVE_ON });
    add('live_off', { tab = 1, themes = ONE, live = { state = 'job', col = 'gray', act = 'on', text = "Off: BLM's own profile runs (BLM.lua)." } });
    add('live_silent', { tab = 2, themes = ONE, live = { state = 'silent', col = 'red', act = 'load', act_label = 'Send again', text = 'LuAshitacast did not answer "/lac load GearBuilder". Is LuAshitacast loaded?' } });
    add('live_none_bst', { tab = 1, job = 'BST', themes = ONE, live = { state = 'none', col = 'orange', act = 'on', text = 'LuAshitacast found no profile (Chocobogirl_BST): nothing changes your gear.' } });
    add('live_fallback', { tab = 1, themes = ONE, live = { state = 'inside', col = 'red', act = 'load', act_label = 'Load it again', text = 'Gear Builder fell back to BLM.lua: rule 3 (Nuke): no set Nuke2' } });
    local BSTN = { ws = { 'Calamity', 'Decimation', 'Rampage', 'Ruinator', 'Primal Rend' }, ja = { 'Call Beast', 'Bestial Loyalty', 'Charm', 'Reward', 'Ready', 'Sic', 'Spur', 'Tame' }, pet = { 'Fight', 'Heel', 'Stay', 'Leave', 'Snarl' } };
    add('match_bst', { tab = 2, job = 'BST', names = BSTN, extra = function (P) P.view = { kind = 'match', i = 12, back = { kind = 'rule', i = 12 } }; end });
    add('match_ws', { tab = 2, job = 'BST', themes = ONE, names = BSTN, extra = function (P) local t = P.GB.load('BST'); local t2, i = P.GB.rule_for_set(t, 'Engaged', 'weaponskill'); P.GB.save('BST', t2, 'p'); P.view = { kind = 'match', i = i, back = { kind = 'rule', i = i } }; end });
    add('set_live', { tab = 1, live = LIVE_ON, extra = function (P) P.view = { kind = 'set', name = 'Nuke' }; P.GB.cache = {}; end });
    add('set_whenrow', { tab = 1, job = 'BST', themes = ONE, live = LIVE_ON, extra = function (P) P.view = { kind = 'set', name = 'Engaged' }; K.scroll('gb_set').y = 260; end });
    add('empty_copy', { tab = 1, folder = 'none', job = nil, themes = ONE, others = { { who = 'Rinna', path = '/nonexistent' } },
        live = { state = 'none', col = 'orange', act = 'on', text = 'LuAshitacast found no profile (Chocobogirl_BLM): nothing changes your gear.' } });

    -- (easy) the Simple view: Onzozo's BST alt with nothing yet (the walkthrough, then the cards), some saved, all saved and
    -- on, Onzozo's own BLM file (his rules already do most), More situations, a save in flight, a copy offer, Advanced
    local IDLE = { Main = 'Pangu', Sub = 'Adapa Shield', Head = 'Malignance Chapeau', Body = 'Malignance Tabard', Hands = 'Malignance Gloves',
        Legs = 'Malignance Tights', Feet = 'Malignance Boots', Neck = 'Loricate Torque +1', Ring1 = 'Shneddick Ring', Ring2 = 'Defending Ring',
        Back = 'Artio\'s Mantle', Waist = 'Flume Belt +1', Ear1 = 'Etiolation Earring', Ear2 = 'Odnowa Earring +1' };
    local FIGHT = { Main = 'Pangu', Sub = 'Adapa Shield', Head = 'Malignance Chapeau', Body = 'Gleti\'s Cuirass', Hands = 'Malignance Gloves',
        Legs = 'Gleti\'s Breeches', Feet = 'Gleti\'s Boots', Neck = 'Anu Torque', Ring1 = 'Epona\'s Ring', Ring2 = 'Moonlight Ring',
        Back = 'Artio\'s Mantle', Waist = 'Windbuffet Belt +1', Ear1 = 'Sherida Earring', Ear2 = 'Brutal Earring' };
    local OFF_BST = { state = 'job', col = 'gray', act = 'on', text = "Off: LuAshitacast runs BST.lua." };
    local ON_BST = { state = 'builder', col = 'green', act = 'off', act_label = 'Use BST.lua', text = 'Active: Gear Builder runs BST now (4 rules, 4 sets).' };
    local function bst_with(P, keys)
        local t;
        for _, k in ipairs(keys) do t = P.GB.easy_put(t, k, (k == 'idle') and IDLE or FIGHT, 'BST'); end
        local ok, e = P.GB.save('BST', t, 'preview');
        if (not ok) then error('easy preview save: ' .. tostring(e)); end
        P.GB.cache = {};
    end
    add('easy_tour1', { mode = 'easy', job = 'BST', folder = 'none', tut = 1, live = { state = 'none', col = 'orange', act = 'on', text = 'x' } });
    add('easy_tour2', { mode = 'easy', job = 'BST', folder = 'none', tut = 2, themes = ONE, live = OFF_BST });
    add('easy_tour3', { mode = 'easy', job = 'BST', folder = 'none', tut = 3, themes = ONE, live = OFF_BST });
    add('easy_tour4', { mode = 'easy', job = 'BST', folder = 'none', tut = 4, themes = ONE, live = OFF_BST });
    add('easy_bst_new', { mode = 'easy', job = 'BST', folder = 'none', live = OFF_BST });
    add('easy_bst_two', { mode = 'easy', job = 'BST', folder = 'none', live = OFF_BST, extra = function (P) bst_with(P, { 'idle', 'engaged' }); end });
    add('easy_bst_done', { mode = 'easy', job = 'BST', folder = 'none', live = ON_BST, extra = function (P) bst_with(P, { 'idle', 'engaged', 'ws', 'pet' }); P.msg = { text = 'Saved pet moves: 14 pieces.', t = math.huge, kind = 'ok' }; end });
    add('easy_bst_reading', { mode = 'easy', job = 'BST', folder = 'none', themes = ONE, live = OFF_BST, extra = function (P) bst_with(P, { 'idle' }); P.pending_capture = { at = math.huge, job = 'BST', easy = 'engaged', into = 'Fighting' }; end });
    add('easy_bst_more', { mode = 'easy', job = 'BST', folder = 'none', all = true, themes = ONE, live = OFF_BST, extra = function (P) bst_with(P, { 'idle', 'engaged' }); K.scroll('gb_easy').y = 300; end });
    add('easy_blm_lee', { mode = 'easy', job = 'BLM', folder = 'job_BLM', live = { state = 'builder', col = 'green', act = 'off', text = 'Active' } });
    add('easy_whm', { mode = 'easy', job = 'WHM', folder = 'none', themes = ONE, live = { state = 'job', col = 'gray', act = 'on', text = 'Off' } });
    add('easy_copy', { mode = 'easy', job = 'BST', folder = 'none', themes = ONE, others = { { who = 'Rinna', path = '/nonexistent' } }, live = OFF_BST });
    add('easy_silent', { mode = 'easy', job = 'BST', folder = 'none', themes = ONE, live = { state = 'silent', col = 'red', act = 'load', act_label = 'Send again', text = 'LuAshitacast did not answer. Is LuAshitacast loaded?' }, extra = function (P) bst_with(P, { 'idle', 'engaged' }); end });
    add('easy_set', { mode = 'easy', job = 'BST', folder = 'none', themes = ONE, live = ON_BST, extra = function (P) bst_with(P, { 'idle', 'engaged' }); P.view = { kind = 'set', name = 'Fighting' }; end });
    -- (r17o) the set editor as the Simple view opens it ("Saved: N pieces. Tap to see them."): the item picker's stat
    -- lines, and the compare card as its (i) opens it (beside the set's own piece when it is in the bags, else what is worn)
    local function easy_pick(P) bst_with(P, { 'idle', 'engaged' }); P.view = { kind = 'item', name = 'Fighting', slot = 'Head', back = { kind = 'set', name = 'Fighting' } }; end
    add('easy_item', { mode = 'easy', job = 'BST', folder = 'none', live = ON_BST, extra = easy_pick });
    add('easy_item_compare', { mode = 'easy', job = 'BST', folder = 'none', live = ON_BST, extra = function (P)
        easy_pick(P);
        local v = P.view;
        local cur = 'Wicce Petasos +3';   -- (as if the set held it: then the card puts "In the set" beside the candidate)
        P.open_compare(v, GEAR.Head[3], GEAR.Head, nil, cur);
        if (P.view.kind ~= 'compare') then error('easy_item_compare: the card did not open'); end
    end });
    add('adv_item_compare', { mode = 'adv', job = 'BST', folder = 'none', themes = ONE, live = ON_BST, extra = function (P)
        easy_pick(P);
        P.open_compare(P.view, GEAR.Head[1], GEAR.Head, nil, nil);   -- (nothing in the set's slot: beside what is worn)
        if (P.view.kind ~= 'compare') then error('adv_item_compare: the card did not open'); end
    end });
    add('easy_adv', { mode = 'adv', job = 'BST', folder = 'none', themes = ONE, live = ON_BST, extra = function (P) bst_with(P, { 'idle', 'engaged' }); end });
    -- (Gear Builder tiles) the tray editor: BLM's gear toggles and modes placed as tiles (Spaekona on, the Weapons
    -- cycle showing Kraken, its Kraken tile lit), the Gear modes section open under it
    do
        local Dk = require('xi_ui_dock');
        local okT, Tr = pcall(require, 'xi_pg_tray');
        local GB = require('xi_gb');
        for _, th in ipairs(THEMES) do
            list[#list + 1] = { name = 'v20/gb_tray' .. th[1], float = true, frames = 3, drawer_model = true,
                real_band = by.idle.real_band, theme = th[2] or 'dark',
                setup = function (scr)
                    by.idle.setup(scr);
                    Fl.cfg.theme = th[2];
                    local ctx = F.ctx;
                    GB.dir, GB.cache, GB.shadow = folder('job_BLM'), {}, {};
                    -- (the tiles show only while the builder runs the job: switch.lua turns it on for BLM)
                    local fs = io.open(GB.dir .. 'builder/switch.lua', 'w'); fs:write("return { BLM = 'builder' }\n"); fs:close();
                    local key = Dk.job_key(ctx);
                    Dk.books[key], Dk.favs[key], Dk.alias[key] = nil, nil, nil;
                    local sl = GB.gear_slots('BLM');
                    local want = { ['Spaekona'] = 1, ['Magic Burst'] = 2, ['Weapons: next'] = 3, ['Kraken'] = 4, ['Laevateinn'] = 5, ['Damage taken'] = 6 };
                    for _, s in ipairs(sl) do if (want[s.name]) then Dk.tray_put(ctx, { k = 'cmd', name = s.name, line = s.line }, want[s.name]); end end
                    GB.gear_ran('BLM', '/lac fwd spaekona', 0);
                    GB.gear_ran('BLM', '/lac fwd kraken', 0);
                    if (okT) then
                        Tr.sec = 1;
                        local okS, secs = pcall(Tr.sections, ctx);
                        for i, sc in ipairs(okS and secs or {}) do if (sc.name == 'Gear modes') then Tr.sec = i; end end
                        Tr.page = 1;
                    end
                    Fl.open('Tray', ctx);
                end,
                teardown = function (scr)
                    Fl.pop = nil;
                    local key = Dk.job_key(F.ctx);
                    Dk.books[key], Dk.favs[key], Dk.alias[key] = nil, nil, nil;
                    GB.dir, GB.cache, GB.shadow = nil, {}, {};
                    Fl.cfg.theme = nil;
                    if (by.idle.teardown) then by.idle.teardown(scr); end
                end };
        end
    end
    return list;
end
