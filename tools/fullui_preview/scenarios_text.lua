-- scenarios_text.lua (r17m, Onzozo: "Japanese text is ?? ?"): Japanese in Full UI, fed as the game sends it (Shift-JIS
-- with its codes) through the real paths, dark theme, every shape (preview/r17m):
--   r17m/chat        the Chat panel: a tell, party (half-width kana), a linkshell line with an auto-translate phrase,
--                    a shout (full-width Latin and digits), all through Chat.add -> xi_text
--   r17m/drop        the combined log in a fight: two drop lines with Japanese item names (the loot text too)
--   r17m/chip        a monster with a Japanese name targeted: its chip and capsule
--   r17m/npcmenu     an NPC's menu whose rows the game drew in Japanese (the host's window read, converted)
-- The previews have no host: xi.sjis_to_utf8 is stood in by the pairs below (generated from Python's cp932; the real
-- table is res.c's, tests/sjis_test.c), so what is drawn is what the phone's converter gives.
-- (generated: Python cp932) the scenario strings as the game sends them, and the pairs a stand-in converter needs
local SJ = {
    tell = '4b656e6a693e3e2082b182f182c982bf82cd814988ea8f8f82c98349815b838183938d7382ab82dc82b982f182a98148',   -- Kenji>> こんにちは！一緒にオーメン行きませんか？
    party = '2848616e616b6f292097b989f082c582b78141d8ddb8928d88d3',   -- (Hanako) 了解です、ﾘﾝｸ注意
    ls = '3c59756b693e208da196e982cd89c9814820ef2748656c6c6f21ef282082e682eb82b582ad',   -- <Yuki> 今夜は暇？ {Hello!} よろしく
    shout = '5461726f203a20826b8265826c2083418393836f83588350815b83682082518fcd2082c682c482e082de82b882a982b582a2209492968293b98e6d95e58f579286',   -- Taro : ＬＦＭ アンバスケード ２章 とてもむずかしい 白魔道士募集中 (another's shout: mode 10)
    drop = '45786176206f627461696e73206120837c815b8356838783932e',   -- Rinna obtains a ポーション.
    find = '596f752066696e642061208f62906c82cc8be089dd206f6e20746865204170657820546f61642e',   -- You find a 獣人の金貨 on the Apex Toad.
    mob = '83538375838a839382cc926296e889ae',   -- ゴブリンの鍛冶屋
    npc = '96608caf8ed2834183568358835e83938367',   -- 冒険者アシスタント
    q = '82c782b182d68d7382ab82dc82b782a98148',   -- どこへ行きますか？
    o1 = '83578385836d82d6',   -- ジュノへ
    o2 = '835483938368838a834182d6',   -- サンドリアへ
    o3 = '82e282df82e9',   -- やめる
    say = '82e682a482b182bb814196608caf8ed282b382f181428da193fa82cd82c782bf82e782d68148',   -- ようこそ、冒険者さん。今日はどちらへ？
};
local PAIRS = {
    ['8141'] = '、',
    ['8142'] = '。',
    ['8148'] = '？',
    ['8149'] = '！',
    ['815b'] = 'ー',
    ['8251'] = '２',
    ['8265'] = 'Ｆ',
    ['826b'] = 'Ｌ',
    ['826c'] = 'Ｍ',
    ['82a2'] = 'い',
    ['82a4'] = 'う',
    ['82a9'] = 'か',
    ['82ab'] = 'き',
    ['82ad'] = 'く',
    ['82b1'] = 'こ',
    ['82b3'] = 'さ',
    ['82b5'] = 'し',
    ['82b7'] = 'す',
    ['82b8'] = 'ず',
    ['82b9'] = 'せ',
    ['82bb'] = 'そ',
    ['82bf'] = 'ち',
    ['82c4'] = 'て',
    ['82c5'] = 'で',
    ['82c6'] = 'と',
    ['82c7'] = 'ど',
    ['82c9'] = 'に',
    ['82cc'] = 'の',
    ['82cd'] = 'は',
    ['82d6'] = 'へ',
    ['82dc'] = 'ま',
    ['82de'] = 'む',
    ['82df'] = 'め',
    ['82e0'] = 'も',
    ['82e2'] = 'や',
    ['82e6'] = 'よ',
    ['82e7'] = 'ら',
    ['82e9'] = 'る',
    ['82eb'] = 'ろ',
    ['82f1'] = 'ん',
    ['8341'] = 'ア',
    ['8349'] = 'オ',
    ['8350'] = 'ケ',
    ['8353'] = 'ゴ',
    ['8354'] = 'サ',
    ['8356'] = 'シ',
    ['8357'] = 'ジ',
    ['8358'] = 'ス',
    ['835e'] = 'タ',
    ['8367'] = 'ト',
    ['8368'] = 'ド',
    ['836d'] = 'ノ',
    ['836f'] = 'バ',
    ['8375'] = 'ブ',
    ['837c'] = 'ポ',
    ['8381'] = 'メ',
    ['8385'] = 'ュ',
    ['8387'] = 'ョ',
    ['838a'] = 'リ',
    ['8393'] = 'ン',
    ['88d3'] = '意',
    ['88ea'] = '一',
    ['89ae'] = '屋',
    ['89c9'] = '暇',
    ['89dd'] = '貨',
    ['89f0'] = '解',
    ['8be0'] = '金',
    ['8caf'] = '険',
    ['8d73'] = '行',
    ['8da1'] = '今',
    ['8e6d'] = '士',
    ['8ed2'] = '者',
    ['8f57'] = '集',
    ['8f62'] = '獣',
    ['8f8f'] = '緒',
    ['8fcd'] = '章',
    ['906c'] = '人',
    ['9262'] = '鍛',
    ['9286'] = '中',
    ['928d'] = '注',
    ['93b9'] = '道',
    ['93fa'] = '日',
    ['9492'] = '白',
    ['95e5'] = '募',
    ['9660'] = '冒',
    ['9682'] = '魔',
    ['96e8'] = '冶',
    ['96e9'] = '夜',
    ['97b9'] = '了',
};
local function unhex(h) return (h:gsub('..', function (x) return string.char(tonumber(x, 16)); end)); end
local function stand_in(s, flags)
    local out, i, n = {}, 1, #s;
    while (i <= n) do
        local c = s:byte(i);
        if (c == 0x1E or c == 0x1F or c == 0x7F) then i = i + 2;
        elseif (c == 0xEF and (s:byte(i + 1) == 0x27 or s:byte(i + 1) == 0x28)) then out[#out + 1] = (s:byte(i + 1) == 0x27) and '{' or '}'; i = i + 2;
        elseif (c >= 0xA1 and c <= 0xDF) then
            local cp = 0xFF61 + (c - 0xA1);
            out[#out + 1] = string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64); i = i + 1;
        elseif (c >= 0x80 and i < n) then
            out[#out + 1] = PAIRS[('%02x%02x'):format(c, s:byte(i + 1))] or '\239\191\189'; i = i + 2;
        else out[#out + 1] = string.char(c); i = i + 1; end
    end
    return table.concat(out);
end
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local Fl = require('xi_ui_float');
    local Chat = require('xi_ui_chat');
    local G = {};
    for k, v in pairs(SJ) do G[k] = unhex(v); end
    local function host_on() xi.sjis_to_utf8 = stand_in; end
    local function host_off() xi.sjis_to_utf8 = nil; end
    local function find(file, name)
        local ok, v = pcall(dofile, here .. '/' .. file);
        if (not ok) then error(v); end
        for _, sc in ipairs(v(MOCK, F, REG, K, STAGE)) do if (sc.name == name) then return sc; end end
        error('scenarios_text: no ' .. name .. ' in ' .. file);
    end
    local list = {};
    local function add(name, base, setup, extra)
        local sc = {};
        for k, v in pairs(base) do sc[k] = v; end
        sc.name = 'r17m/' .. name;
        local bs, bt = base.setup, base.teardown;
        sc.setup = function (scr) host_on(); if (bs) then bs(scr); end Fl.cfg.theme = 'dark'; setup(scr); end
        sc.teardown = function (...) if (bt) then bt(...); end host_off(); end
        for k, v in pairs(extra or {}) do sc[k] = v; end
        list[#list + 1] = sc;
    end
    local ME = 'Rinna';
    -- 1. the Chat panel
    local panel = find('scenarios_logchat.lua', 'v20/logchat_panel_typing_ios');
    add('chat', panel, function ()
        Chat.clear();
        Chat.add(12, G.tell, ME);
        Chat.add(13, G.party, ME);
        Chat.add(14, G.ls, ME);
        Chat.add(10, G.shout, ME);
        Chat.add(13, '(Torvin) ok, heading there', ME);
        REG.chat_text = '/p ' .. 'よろしく';
    end);
    -- 2. drop lines in the combined log (and the loot text beside the player)
    local busy = find('scenarios_logchat.lua', 'v20/logchat_busy');
    add('drop', busy, function ()
        for _, l in ipairs({ G.drop, G.find }) do
            local e = Chat.add(121, l, ME);
            if (e) then Fl.add_line(e, ME); if (Fl.LootFloat and Fl.LootFloat.text) then pcall(Fl.LootFloat.text, e.text, ME); end end
        end
    end);
    -- 3. a monster's chip and capsule
    local chip = find('scenarios_targeting.lua', 'v20/tg_selected');
    add('chip', chip, function () MOCK.mobs[214].name = G.mob; end, { teardown = function (...) if (chip.teardown) then chip.teardown(...); end host_off(); MOCK.mobs[214].name = 'Apex Bat'; end });
    -- 4. an NPC menu, its rows the game's own (Japanese) read from the window
    local yesno = find('scenarios_choices.lua', 'choices/yesno');
    local Gen = require('xi_ui_generic');
    local Ch = require('xi_ui_choices');
    add('npcmenu', yesno, function ()
        -- (the host reads the rows from the game's window and converts them: fu_choices -> fu_game_utf8, so UTF-8 here)
        local cap = { stand_in(G.o1), stand_in(G.o2), stand_in(G.o3) };
        local t = { name = 'menu    query', kind = 1, pager = false };
        for i, c in ipairs(cap) do t[i] = { item = i - 1, cap = c, cursor = i == 1, x0 = 16, y0 = 742 + (i - 1) * 22, x1 = 382, y1 = 760 + (i - 1) * 22 }; end
        Gen.sim = t;
        local m = { title = G.q, entry = 0, first = 1, title_row = false, cursor = 1, options = {} };
        for i, c in ipairs(cap) do m.options[i] = { text = c, known = true }; end
        Ch.sim = m;
        REG.talk_who, REG.talk_say = G.npc, G.say;
    end, { choices = { shape = 'talk', n = 3 } });
    return list;
end
