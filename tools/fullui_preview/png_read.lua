-- png_read.lua (fi2): an 8-bit RGBA non-interlaced PNG read with the system's zlib (ffi). Preview tooling only.
--   local read = dofile(HERE .. '/png_read.lua'); local w, h, px = read(path)   px(x, y) -> r, g, b, a (0..255)
local ffi = require('ffi');
local z = ffi.load('z');
ffi.cdef [[ int uncompress(uint8_t *dest, unsigned long *destLen, const uint8_t *source, unsigned long sourceLen); ]]

local function be32(s, o) local a, b, c, d = s:byte(o, o + 3); return ((a * 256 + b) * 256 + c) * 256 + d; end

local function png_rgba(path)
    local f = io.open(path, 'rb');
    if (f == nil) then return nil, 'missing'; end
    local s = f:read('*a'); f:close();
    if (s:sub(1, 8) ~= '\137PNG\r\n\26\n') then return nil, 'not a PNG'; end
    local o, w, h, ct, depth, inter = 9, 0, 0, 0, 0, 0;
    local idat = {};
    while (o < #s) do
        local len, typ = be32(s, o), s:sub(o + 4, o + 7);
        local d = s:sub(o + 8, o + 7 + len);
        if (typ == 'IHDR') then w, h, depth, ct, inter = be32(d, 1), be32(d, 5), d:byte(9), d:byte(10), d:byte(13);
        elseif (typ == 'IDAT') then idat[#idat + 1] = d;
        elseif (typ == 'IEND') then break; end
        o = o + 12 + len;
    end
    if (depth ~= 8 or ct ~= 6 or inter ~= 0) then return nil, ('not 8-bit RGBA (depth %d, type %d, interlace %d)'):format(depth, ct, inter); end
    local src = table.concat(idat);
    local stride = w * 4;
    local n = (stride + 1) * h;
    local out = ffi.new('uint8_t[?]', n);
    local ol = ffi.new('unsigned long[1]', n);
    if (z.uncompress(out, ol, src, #src) ~= 0 or ol[0] ~= n) then return nil, 'inflate failed'; end
    local px = ffi.new('uint8_t[?]', stride * h);
    for y = 0, h - 1 do
        local ft, row, prev = out[y * (stride + 1)], y * stride, (y - 1) * stride;
        for x = 0, stride - 1 do
            local raw = out[y * (stride + 1) + 1 + x];
            local a = (x >= 4) and px[row + x - 4] or 0;
            local b = (y > 0) and px[prev + x] or 0;
            local c = (x >= 4 and y > 0) and px[prev + x - 4] or 0;
            local v;
            if (ft == 0) then v = raw;
            elseif (ft == 1) then v = raw + a;
            elseif (ft == 2) then v = raw + b;
            elseif (ft == 3) then v = raw + math.floor((a + b) / 2);
            else
                local p = a + b - c;
                local pa, pb, pc = math.abs(p - a), math.abs(p - b), math.abs(p - c);
                v = raw + ((pa <= pb and pa <= pc) and a or (pb <= pc) and b or c);
            end
            px[row + x] = v % 256;
        end
    end
    return w, h, function (x, y) local o = y * stride + x * 4; return px[o], px[o + 1], px[o + 2], px[o + 3]; end;
end
return png_rgba;

