--[[ xi_ui_market.lua: the trade and economy windows' one entry point for Full UI (so the float layer and fullui.lua
each need two or three lines): the packets the game receives and sends, read only (xi_ui_econ), the vendor price
table (xi_sellprice, sellband's, an external dependency), which window is ours, and its sheet. Full UI never sends a
packet: buying and selling are chat commands to sellband (/sell shopbuy, /sell slots), whose code the phone has used
since 6 Dec.

  M.packet(dir, e)                  every packet_in ('in') / packet_out ('out') event: { id, data }
  M.claims(front, now)              the sheet's name when one of ours stands in for the game's window in front
  M.draw(dl, env)                   that sheet; env as xi_ui_generic's plus cmd (a chat command)
--]]
local E = require('xi_ui_econ');
local okG, G = pcall(require, 'xi_ui_game');
if (okG) then E.G = G; else G = nil; end
local okS, Shop = pcall(require, 'xi_ui_shop');
if (not okS) then Shop = nil; end
local okT, Trade = pcall(require, 'xi_ui_trade');
if (not okT) then Trade = nil; end
local okP, Post = pcall(require, 'xi_ui_post');
if (not okP) then Post = nil; end
local okA, Auc = pcall(require, 'xi_ui_auction');
if (not okA) then Auc = nil; end
local okX, AucFlow = pcall(require, 'xi_ui_aucflow');
if (not okX) then AucFlow = nil; end
-- sellband's price table (the phone's own copy, not staged here)
local okD, DB = pcall(require, 'xi_sellprice');
if (not okD or type(DB) ~= 'table') then DB = nil; end

local M = { E = E, DB = DB, Shop = Shop, Trade = Trade, Post = Post, Auc = Auc, AucFlow = AucFlow };

function M.packet(dir, e)
    if (e == nil or e.id == nil) then return; end
    local now = (G and G.now()) or os.clock();
    if (E.handles(dir, e.id)) then E.on_packet(dir, e.id, e.data or '', now); end
end

function M.claims(front, now)
    local okP, P = pcall(require, 'xi_ui_parts');   -- (curate) Customize: Other game windows, the game's own
    if (okP and type(P) == 'table' and P.windows_game and P.windows_game()) then return nil; end
    -- (hot-fuback, Onzozo 12 Dec: "Game window.") a shop is an NPC's: the game's own window unless NPC choices as cards
    local okF, Fl = pcall(require, 'xi_ui_float');
    local cards = okF and type(Fl) == 'table' and Fl.cfg ~= nil and Fl.cfg.menus == 'auto';
    if (Shop and cards and Shop.claims(front, E, now)) then return 'shop'; end
    if (Trade and Trade.claims(front, E)) then return 'trade'; end
    if (Post and Post.claims(front, E)) then return 'post'; end
    if (Auc and Auc.claims(front, E)) then return 'auction'; end
    if (AucFlow) then local w = AucFlow.claims(front, E, now); if (w) then return w; end end
    return nil;
end

-- (review) one rule for every sheet here: a question never outlives its window. A sheet that was not drawn for
-- M.AWAY seconds (its window closed, another window came in front, a zone) starts clean: its open record, its
-- question, its armed button are dropped before it draws again (each sheet's own reset()).
M.AWAY = 0.6;
M.seen = {};
local function family(which)
    if (which == 'aucyn' or tostring(which):sub(1, 4) == 'auc_') then return 'aucflow', AucFlow; end
    if (which == 'shop') then return 'shop', Shop; end
    if (which == 'trade') then return 'trade', Trade; end
    if (which == 'post') then return 'post', Post; end
    if (which == 'auction') then return 'auction', Auc; end
    return nil, nil;
end
function M.fresh(which, now)
    local key, mod = family(which);
    if (key == nil) then return; end
    local was = M.seen[key];
    M.seen[key] = now;
    if (was ~= nil and now - was <= M.AWAY) then return; end
    if (key ~= 'aucflow' and mod and mod.reset) then pcall(mod.reset, E, now); end   -- (the auction's flow spans its windows: X.claims ends it)
end

function M.draw(dl, env, which)
    env.E, env.DB, env.G = E, DB, G;
    env.now = env.now or ((G and G.now()) or os.clock());
    M.fresh(which, env.now);
    env.cmd = env.cmd or function (c) if (G and G.cmd) then G.cmd(c); end end;
    if (which == 'shop' and Shop) then return Shop.draw(dl, env); end
    if (which == 'trade' and Trade) then return Trade.draw(dl, env); end
    if (which == 'post' and Post) then return Post.draw(dl, env); end
    if (which == 'auction' and Auc) then return Auc.draw(dl, env); end
    if (AucFlow and (which == 'aucyn' or tostring(which):sub(1, 4) == 'auc_')) then return AucFlow.draw(dl, env, which); end
    return nil;
end

return M;
