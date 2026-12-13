-- scenarios_prompts.lua (r17f, lane prompts): the cards a game question becomes (xi_ui_prompts, reached from the
-- safety net xi_ui_generic). Onzozo: "It doesn't tell me what I'm saying yes or no to" and "I feel like it's all or
-- nothing". Every state names its card's shape; run.lua's "prompts check (r17f)" block checks each one (sc.prompt):
-- the question never empty in all three themes, every choice a pick:<item>, X / Back the game's Escape, a Cancel or
-- Back always on screen, Show original only a plain secondary button and never asked about, the number card's keys.
-- States (preview/v20/prompts):
--   v20/prompts_yesno        a yes / no with its question (the window's own words, xi.ui.items' question): the alert
--   v20/prompts_yesno_talk   a yes / no whose question is the NPC's last line (xi.ui.fullui_talk): the alert
--   v20/prompts_talk_event   a cutscene's 3 choices, captions from the host (request B: the event's option text,
--                            mocked through xi.ui.items itself, REG.items): the talk card, the Controls pill beside it
--   v20/prompts_talk_nocap   the same choices with no captions yet: "Choice 1..3", the question still there
--   v20/prompts_long_list    12 items: the list sheet, the question wrapped in its head
--   v20/prompts_unknown      an unknown 4-item window with no question at all: the list sheet, never a confirm
--   v20/prompts_number       a number's entry with the game's value (t.value): big number, -10 - + +10, OK, Back
--   v20/prompts_number_blind the same with no value from the host: the count of the presses
--   v20/prompts_talk_event_ffxi, v20/prompts_yesno_light   the theme examples (FFXI blue, Light glass)
return function (MOCK, F, REG, K, STAGE)
    local here = debug.getinfo(1, 'S').source:match('^@(.*)/') or '.';
    local ok7, v7 = pcall(dofile, here .. '/scenarios7.lua');
    if (not ok7) then error(v7); end
    local base_sc;
    for _, sc in ipairs(v7(MOCK, F, REG, K, STAGE)) do if (sc.name == 'v7/idle_buffs') then base_sc = sc; end end
    local Fl = require('xi_ui_float');
    local Gen = require('xi_ui_generic');
    local P = require('xi_ui_prompts');
    local list = {};
    local function items(name, kind, caps, extra)
        local t = { name = name, kind = kind, pager = false };
        for i, c in ipairs(caps) do t[i] = { item = i - 1, cap = c, cursor = i == 1 }; end   -- (the host's items from 0)
        for k, v in pairs(extra or {}) do t[k] = v; end
        return t;
    end
    local function add(name, t, o)
        list[#list + 1] = { name = 'v20/prompts_' .. name, float = true, frames = 3, lifted = o.lifted, event = o.status == 4,
            prompt = o.prompt, gitems = t, generic = o.generic,   -- (generic: the safety net's own row checks too)
            setup = function (scr)
                base_sc.setup(scr);
                MOCK.my_status = o.status or 0;
                REG.front = t and t.name or nil;
                REG.classic = o.lifted ~= nil;
                if (o.host) then Gen.sim = nil; REG.items = t; else Gen.sim = t; end   -- (host: through the mock xi.ui.items)
                REG.talk_who, REG.talk_say = o.who, o.say;
                Gen.said = {}; Gen.clear(); Gen.GRACE = 0;
                P.num.key = nil;
                Fl.event_show = nil;
                -- (lane prompts) a fresh start: no Show original still in force from the state before (the tap test's
                -- last press lifts in the next state's first frame), its drawer closed again
                if (Fl.save_ctx) then Fl.save_ctx.classic_pass = nil; end
                if (Fl.drawer_for_original) then Fl.drawer_for_original = nil; Fl.cfg.drawer_open = false; end
                if (o.theme) then Fl.cfg.theme = o.theme; if (Fl.Theme) then Fl.Theme.apply(o.theme); end end
            end,
            teardown = function ()
                REG.front, REG.classic, REG.items, REG.talk_who, REG.talk_say = nil, nil, nil, nil, nil;
                Gen.sim = nil; Gen.clear(); Gen.GRACE = 0.25; Gen.drawn = nil;
                MOCK.my_status = 0; Fl.event_show = nil;
                if (o.theme) then Fl.cfg.theme = 'dark'; if (Fl.Theme) then Fl.Theme.apply('dark'); end end
            end };
    end
    local YESNO = items('yesno', 1, { 'Yes', 'No' }, { question = 'Return to your home point? Experience points will be lost.' });
    local YESNO_T = items('confyn', 1, { 'Yes', 'No' });
    local CHOICE3 = items('query', 1, { 'I will help you.', 'Tell me more about the Shadow Lord.', 'Not right now.' });
    local CHOICE3_NC = items('query', 1, { '', '', '' });
    local caps = {};
    for i = 1, 12 do caps[i] = (i % 3 == 0) and '' or ('Option ' .. i); end
    local LONG = items('mcrlist', 1, caps, { question = 'Which macro book do you want to edit? Books 1 to 12 hold ten sets each.' });
    local UNKNOWN = items('zzwin01', 1, { '', '', '', '' });
    local NUMBER = items('numinput', 3, {}, { question = 'How many Distilled Water will you buy? 12 gil each.', value = 12 });
    local NUMBER_B = items('numinput', 3, {}, { question = 'How many will you put in the delivery box?' });
    local SAY = 'Ah, adventurer! The Shadow Lord stirs again. Will you lend us your blade?';
    add('yesno', YESNO, { lifted = { kind = 1, items = { 'Yes', 'No' } }, prompt = { shape = 'alert', rows = 2 } });
    add('yesno_talk', YESNO_T, { lifted = { kind = 1, items = { 'Yes', 'No' } }, who = 'Rainemard', say = 'Shall I teleport you to the Mog House?',
        prompt = { shape = 'alert', rows = 2, question = 'Shall I teleport you to the Mog House?' } });
    add('talk_event', CHOICE3, { status = 4, host = true, who = 'Cid', say = SAY, prompt = { shape = 'talk', rows = 3, question = SAY, caps = true, event = true } });
    add('talk_nocap', CHOICE3_NC, { status = 4, who = 'Cid', say = SAY, prompt = { shape = 'talk', rows = 3, question = SAY, event = true } });
    add('long_list', LONG, { lifted = { kind = 1, items = caps }, prompt = { shape = 'list', rows = 12 }, generic = 12 });
    add('unknown', UNKNOWN, { lifted = { kind = 1, items = { '', '', '', '' } }, prompt = { shape = 'list', rows = 4 }, generic = 4 });
    add('number', NUMBER, { lifted = { kind = 3 }, prompt = { shape = 'number', rows = 0 } });
    add('number_blind', NUMBER_B, { lifted = { kind = 3 }, prompt = { shape = 'number', rows = 0 } });
    add('talk_event_ffxi', CHOICE3, { status = 4, host = true, who = 'Cid', say = SAY, theme = 'ffxi', prompt = { shape = 'talk', rows = 3, question = SAY, caps = true, event = true } });
    add('yesno_light', YESNO, { lifted = { kind = 1, items = { 'Yes', 'No' } }, theme = 'light', prompt = { shape = 'alert', rows = 2 } });
    return list;
end
