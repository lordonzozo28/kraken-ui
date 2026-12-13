-- pkt028.lua (12-11e cpk): a synthetic action packet (0x028) built bit by bit in the game's layout, the one xi_action
-- reads (check_action's builder, shared): pkt(actor_id, category, param, targets) -> the packet's bytes
--   targets: { { id = server id, r = { { reaction, animation, effect, knockback, damage, message_id, info,
--              add_effect = { animation, effect, param, message_id }, spike = { animation, effect, param, message_id } } } } }
return function (actor, cat, param, targets, recast)
    local B = {};
    local function put(pos, n, v) v = v or 0; for k = 0, n - 1 do B[pos + k] = math.floor(v / 2 ^ k) % 2; end end
    put(0, 9, 0x028); put(40, 32, actor); put(72, 10, #targets); put(82, 4, cat); put(86, 16, param); put(118, 32, recast or 0);
    local pos = 150;
    for _, t in ipairs(targets) do
        put(pos, 32, t.id); put(pos + 32, 4, #t.r); pos = pos + 36;
        for _, a in ipairs(t.r) do
            put(pos, 5, a.reaction or 8); put(pos + 5, 12, a.animation); put(pos + 17, 7, a.effect); put(pos + 24, 3, a.knockback);
            put(pos + 27, 17, a.damage); put(pos + 44, 10, a.message_id); put(pos + 54, 31, a.info);
            pos = pos + 85;
            local ae = a.add_effect;
            if (ae) then put(pos, 1, 1); put(pos + 1, 6, ae.animation); put(pos + 7, 4, ae.effect); put(pos + 11, 17, ae.param); put(pos + 28, 10, ae.message_id); pos = pos + 38;
            else put(pos, 1, 0); pos = pos + 1; end
            local sp = a.spike;
            if (sp) then put(pos, 1, 1); put(pos + 1, 6, sp.animation); put(pos + 7, 4, sp.effect); put(pos + 11, 14, sp.param); put(pos + 25, 10, sp.message_id); pos = pos + 35;
            else put(pos, 1, 0); pos = pos + 1; end
        end
    end
    local out = {};
    for i = 0, math.floor((pos + 7) / 8) + 3 do local v = 0; for k = 0, 7 do if (B[i * 8 + k] == 1) then v = v + 2 ^ k; end end out[#out + 1] = string.char(v); end
    return table.concat(out);
end
