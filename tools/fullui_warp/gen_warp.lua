-- loads Superwarp's map tables with stubs and prints the destination data Full UI needs (data only, no code)
local dir = arg[1]
T = function(t) return t end; S = function(t) return t end
local op = setmetatable({}, { __sub = function() return function() end end, __add = function() return function() end end, __call = function() end }); string.startswith = op; string.endswith = op
table.get = op
local fake = setmetatable({}, { __index = function() return function() return { map = function() return {} end } end end })
package.preload['resources'] = function() return { zones = { en = function() return { map = function() return {} end } end } } end
local function q(s) return string.format('%q', s) end
local out = {}
local function emit(s) out[#out+1] = s end
local KEYS = { 'npc', 'index', 'offset', 'invoffset', 'zone', 'expac', 'op_z', 'op_i' }
for _, kind in ipairs({ 'homepoints', 'survivalguides', 'waypoints' }) do
  local m = dofile(dir .. '/map/' .. kind .. '.lua')
  local names = {}
  for z in pairs(m.warpdata) do names[#names+1] = z end
  table.sort(names)
  emit(('D.%s = {'):format(kind))
  for _, z in ipairs(names) do
    local zd = m.warpdata[z]
    local function one(label, d)
      if d.shortcut or d.index == nil then return end
      local f = { 'name = ' .. q(label) }
      for _, k in ipairs(KEYS) do if d[k] ~= nil then f[#f+1] = k .. ' = ' .. tostring(d[k]) end end
      emit('    { ' .. table.concat(f, ', ') .. ' },')
    end
    local zn = z:gsub('\\%[', '['):gsub('\\%]', ']')
    if zd.index ~= nil then one(zn, zd)
    else
      local subs = {}
      for s in pairs(zd) do subs[#subs+1] = s end
      table.sort(subs, function(a, b) local na, nb = tonumber(a), tonumber(b); if na and nb then return na < nb end; if na then return true end; if nb then return false end; return a < b end)
      for _, s in ipairs(subs) do one(zn .. ' #' .. s, zd[s]) end
    end
  end
  emit('}')
end
print(table.concat(out, '\n'))
