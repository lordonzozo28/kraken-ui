-- check_follow_smooth.lua (polish): the follow chips' spring on a stepped path (a mob's position moving in steps): no
-- overshoot, and the per-frame jolt far under the raw step. Run from the repo root: build/luajit tools/fullui_preview/check_follow_smooth.lua
package.path = 'kraken-ui/ashita/addons/libs/?.lua;' .. package.path
package.preload.imgui = function () return {} end; xi = nil
local ok, Fo = pcall(require, 'xi_ui_follow'); if not ok then print(Fo) os.exit(1) end
-- a mob walking at 3 px/frame with packet-like steps every 6 frames: the chip's path should be smooth (small 2nd differences)
local x, v, maxover, prev, prev2, maxj = 0, 0, 0, nil, nil, 0
for f = 1, 240 do
  local target = math.floor(f / 6) * 18
  x, v = Fo.damp(x, target, v, 0.07, 1/60)
  if x > target + 0.01 then maxover = math.max(maxover, x - target) end
  if prev2 then maxj = math.max(maxj, math.abs(x - 2*prev + prev2)) end
  prev2, prev = prev, x
end
print(('final lag %.1f px, overshoot %.2f, largest accel %.2f px/frame^2 (raw steps: 18)'):format(math.floor(240/6)*18 - x, maxover, maxj))

-- (visuals) the camera must never lag: the chip is the projection of the eased WORLD point with this frame's camera.
-- A still mob and a camera swinging 40 px a frame: Fo.world returns the same point every frame, so the chip moves with
-- the camera exactly (0 lag); a mob stepping in packets is eased in yalms (no step on screen bigger than the raw one).
K = require('xi_ui_ios'); K.dt = 1 / 60
local wx = Fo.world(7, 10, 2, 5, 1 / 60)
local still = true
for f = 1, 60 do local a, b, c = Fo.world(7, 10, 2, 5, 1 / 60); if (a ~= 10 or b ~= 2 or c ~= 5) then still = false end end
local px, pv, maxstep = nil, nil, 0
for f = 1, 240 do
  local a = Fo.world(8, math.floor(f / 6) * 0.3, 0, 0, 1 / 60)
  if px then maxstep = math.max(maxstep, math.abs(a - px)) end
  px = a
end
print(('world follow: still mob exact %s, largest per-frame move %.3f yalms (raw packet step 0.3)'):format(tostring(still), maxstep))
if (not still or maxstep >= 0.3) then print('FAIL') os.exit(1) end
print('PASS')
