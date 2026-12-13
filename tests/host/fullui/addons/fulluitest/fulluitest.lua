-- Full UI, phase 0 (tests/fullui_test.sh): xi.ui's Full UI calls in the harness, where the game's
-- menus never open - so no windows, nothing to tap - with FFXI_FULLUI unset and set.
xi.events.on('command', function(e)
    if e.data ~= '//fu' then return end
    e.blocked = true
    local n = 0
    for _ in ipairs(xi.ui.windows()) do n = n + 1 end
    print(('fullui=%d windows=%d tap=%d party_hidden=%s'):format(xi.ui.fullui(), n, xi.ui.tap(10, 10),
        tostring(xi.ui.hide_party())))
end)
-- the talk window's line (tests/fullui_talk.txt): who | what they say
xi.events.on('command', function(e)
    if e.data ~= '//talk' then return end
    e.blocked = true
    local who, say = xi.ui.fullui_talk()
    print(('talk=%s|%s'):format(tostring(who), tostring(say)))
end)
