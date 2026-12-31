-- The test addon of tests/addons/ipc_test.sh: a Windower addon that sends
-- and prints ipc messages. Bytes that are not printable show as \ddd.
_addon.name = 'ipctest'
_addon.version = '1.0'
_addon.author = 'tests'
_addon.commands = { 'ipctest' }

local function show(s)
    return (s:gsub('[^ -~]', function(c) return ('\\%03d'):format(c:byte()) end))
end

windower.register_event('ipc message', function(msg)
    windower.add_to_chat(1, 'ipc: ' .. show(msg))
end)

windower.register_event('addon command', function(what)
    if what == 'bytes' then
        windower.send_ipc_message('a\0b\255\n')
    elseif what == 'empty' then
        windower.send_ipc_message('')
    elseif what == 'number' then
        windower.send_ipc_message(42)
    end
end)
