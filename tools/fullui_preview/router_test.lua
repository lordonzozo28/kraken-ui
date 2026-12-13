package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path
local R = require('xi_ui_router')
local function chk(c, m) if not c then error(m) end end
xi = { ui = { model = function() return { { name='menu    evtsel01', items = { {item=0,x0=0,y0=0,x1=50,y1=10,text='Ask about the war',cursor=true}, {item=1,x0=0,y0=12,x1=50,y1=22,text='Tell me \239\191\189'} }, texts = { {s='What do you want?'}, {s='\239\191\189\239\191\189'} } } } end } }
local m = R.model(); local r = R.route(m[1])
chk(r.how=='original' and r.known==1 and #m[1].texts==1, 'ffd rule')
m[1].items[2].text='Nothing'; r = R.route(m[1]); chk(r.how=='page' and r.arch=='list','page')
local t = R.to_items(m[1]); chk(t[2].cap=='Nothing' and t.question=='What do you want?','to_items')
local g = { name='x', items={} } for i=1,8 do g.items[i]={item=i,x0=(i%2)*60,y0=i*5,text='a'..i} end
chk(R.classify(g)=='grid','grid'); chk(R.classify({items={{text='Yes'},{text='No'}}})=='confirm','confirm')
chk(R.classify({short='numinput',items={}})=='number','number')
R.register('x',{names={'evtsel01'}, ok=function() return false end}); chk(R.route(m[1]).how=='page','override falls through')
R.register('x',{names={'evtsel01'}}); chk(R.route(m[1]).how=='override','override')
print('router unit: ok')
