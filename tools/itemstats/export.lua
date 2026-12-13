-- export.lua: every equippable item's record (names, description in UTF-8 as res_lua gives them, level, jobs, slots)
-- and the augments string table, through the host's res.c. Run by resx.c (see there). Output for coverage.lua and
-- check_compare.lua; the client data itself is never copied into the repo.
local out = ...
local ids = res.item_ids()
local f = io.open(out .. '/items.lua', 'wb')
f:write('return {\n')
local n = 0
for _, id in ipairs(ids) do
  local r = res.item(id)
  if r and (r.slots or 0) > 0 and (r.type == 4 or r.type == 5) then
    n = n + 1
    f:write(('[%d]={n=%q,nj=%q,d=%q,dj=%q,lv=%d,jobs=%d,slots=%d,type=%d,flags=%d,il=%d,sl=%d},\n'):format(id, r.name_utf8.en, r.name_utf8.ja, r.description_utf8.en, r.description_utf8.ja,
      r.level or 0, r.jobs or 0, r.slots or 0, r.type or 0, r.flags or 0, r.item_level or 0, r.superior_level or 0))
  end
end
f:write('}\n'); f:close()
print('gear items', n, 'of', #ids)
local g = io.open(out .. '/augments.lua', 'wb')
g:write('return {\n')
local c = res.string_count('augments', 0)
print('augments count', c)
for i = 0, c - 1 do
  local s = res.string('augments', i, 0)
  local j = res.string('augments', i, 1)
  if s then g:write(('[%d]={%q,%q},\n'):format(i, s, j or '')) end
end
g:write('}\n'); g:close()
