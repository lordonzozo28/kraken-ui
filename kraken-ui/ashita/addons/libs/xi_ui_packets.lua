--[[ xi_ui_packets.lua (packets lane): the one entry point fullui.lua calls for warps, the Auction House and merits.
Each packet the game receives or sends goes to the readers that keep the live state those actions are checked against
(xi_warp, xi_auc_send, xi_merits); the switch /fullui packets on | off (Float.cfg.no_packets) is applied here to the one
sender (xi_ui_send).

  P.packet(dir, e, ctx)   every packet_in ('in') / packet_out ('out') event: { id, data, injected }
  P.set_off(b)            the switch
  P.warps_sync()          (r17n) /fullui warps on | off (off by default): the warp lane and xi_warp's W.OFF follow it
--]]
local S = require('xi_ui_send');
local function opt(name) local ok, m = pcall(require, name); if (ok and type(m) == 'table') then return m; end return nil; end
local W = opt('xi_warp');
local A = opt('xi_auc_send');
local M = opt('xi_merits');

local P = { W = W, A = A, M = M, S = S };

local function flog(s) if (xi and xi.log) then pcall(xi.log, '[fullui packets] ' .. s); end end
S.flog = flog;
if (W) then W.flog = flog; end
if (A) then A.flog = flog; end
if (M) then M.flog = flog; end

function P.set_off(b) S.off = (b == true); end
-- (r17n, Onzozo: "let's not worry about the teleports... survival guides and home points") the one-tap warps are off unless
-- /fullui warps on (Float.cfg.warps == true, saved): the warp lane refuses every send and the Travel page is not raised
-- over the game's menu; Home Points and Survival Guides are the game's own menu with the docked cluster
function P.warps_on() local ok, F = pcall(require, 'xi_ui_float'); return ok and type(F) == 'table' and F.cfg ~= nil and F.cfg.warps == true; end
function P.warps_sync()
    local on = P.warps_on();
    S.lanes_off = S.lanes_off or {};
    S.lanes_off.warp = not on;
    if (W) then W.OFF = not on; if (not on) then W.OFF_WHY = 'Warps are off (/fullui warps on)'; end end
end

local function cfg_off()
    local ok, F = pcall(require, 'xi_ui_float');
    if (ok and type(F) == 'table' and F.cfg) then S.off = F.cfg.no_packets == true; end
    P.warps_sync();
end

function P.packet(dir, e, ctx)
    if (e == nil or e.id == nil) then return; end
    cfg_off();
    local data = e.data or '';
    local inj = e.injected == true;
    if (W) then W.on_packet(dir, e.id, data, inj); end
    if (A) then A.on_packet(dir, e.id, data, inj); end
    if (M) then M.on_packet(dir, e.id, data, inj); end
    -- (r17n travel) a warp menu the game just opened is never covered by our Travel page, warps on or off (Home Points
    -- and Survival Guides are the game's own menu with the docked cluster); with warps on its destinations wait on the
    -- Travel page for the player to open it (xi_warp logs the menu it read)
end

return P;
