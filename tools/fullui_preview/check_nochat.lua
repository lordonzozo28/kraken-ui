-- check_nochat: (12-11e, Onzozo saw "names: entity 185 ..." in the game's log) Full UI's own libraries never write a
-- diagnostic to the game's chat: no print() in xi_ui_* / xi_pg_* / xi_strip / xi_buff_names (they log to fullui.log
-- through xi.log). Chat replies belong to fullui.lua's commands only.
local dir = 'kraken-ui/ashita/addons/libs/';
local p = io.popen('ls ' .. dir);
local bad, n = 0, 0;
for f in p:lines() do
    if (f:match('^xi_ui_.*%.lua$') or f:match('^xi_pg_.*%.lua$') or f == 'xi_strip.lua' or f == 'xi_buff_names.lua') then
        n = n + 1;
        local ln = 0;
        for line in io.lines(dir .. f) do
            ln = ln + 1;
            local code = line:gsub('%-%-.*$', '');
            if (code:find('%f[%w_]print%s*%(') ) then
                io.stdout:write(('FAIL %s:%d writes to the chat: %s\n'):format(f, ln, line:gsub('^%s+', '')));
                bad = bad + 1;
            end
        end
    end
end
p:close();
io.stdout:write(bad == 0 and ('check_nochat: ok (' .. n .. ' files)\n') or ('check_nochat: ' .. bad .. ' failed\n'));
os.exit(bad == 0 and 0 or 1);
