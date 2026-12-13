--[[ xi_ui_rowtap.lua - (r17g, Onzozo: "The choice menus is a little awkward as I have to pull up the dpad") a direct tap on a
row of a game window handed back as it is (the router's 'original': the game draws it, Full UI's Back over it).

  RT.rows(t, mm, W, H) -> { { item, x, y, w, h, cursor }... }: the window's rows (xi.ui.items: the array part, rects in the
      menus' layer pixels) on the screen, through xi.ui.menu_map (where that layer lands on the picture; the picture is
      the screen's W x H, as xi_ui_follow's u * W). {} when the map or the rows are not there.
  RT.tap(st, name, row, now) -> cursor_only: the first tap on a row moves the game's cursor there; a second tap on it
      (within 4 s), or a tap on the row the game already highlights, chooses it. st: the caller's memory ({}).

The host binds every row tap to the window in front (modern_fullui_row_tap: its name now, its instance when carried
out; only one of its own items), so a tap meant for a window that has gone does nothing. ]]
local RT = {};

function RT.rows(t, mm, W, H)
    local out = {};
    if (type(t) ~= 'table' or type(mm) ~= 'table') then return out; end
    local mw, mh = tonumber(mm.mw) or 0, tonumber(mm.mh) or 0;
    local du, dv = (mm.u1 or 1) - (mm.u0 or 0), (mm.v1 or 1) - (mm.v0 or 0);
    if (mw <= 0 or mh <= 0 or du <= 0 or dv <= 0) then return out; end
    local function sx(px) return ((mm.x0 or 0) + (px / mw - (mm.u0 or 0)) / du * ((mm.x1 or 1) - (mm.x0 or 0))) * W; end
    local function sy(py) return ((mm.y0 or 0) + (py / mh - (mm.v0 or 0)) / dv * ((mm.y1 or 1) - (mm.y0 or 0))) * H; end
    for _, r in ipairs(t) do
        if (type(r) == 'table' and tonumber(r.item) and r.x1 and r.x0 and r.y1 and r.y0 and r.x1 > r.x0 and r.y1 > r.y0) then
            local x, y = sx(r.x0), sy(r.y0);
            local w, h = sx(r.x1) - x, sy(r.y1) - y;
            if (w > 2 and h > 2) then out[#out + 1] = { item = r.item, x = x, y = y, w = w, h = h, cursor = r.cursor == true }; end
        end
    end
    return out;
end

function RT.tap(st, name, row, now)
    local again = st.name == name and st.item == row.item and st.t and (now - st.t) < 4;
    local choose = row.cursor or again;
    st.name, st.item, st.t = name, row.item, (not choose) and now or nil;
    return not choose;
end

return RT;
