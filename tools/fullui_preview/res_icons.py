"""res_icons.py: the resdump BMPs (the game's status and item icons, dumped by resdump/resdump.lua through
the addon harness) as PNGs for the preview, keyed as the app keys them (xi_skin: D3DX colour key
0xFF000000, opaque black see-through). Usage: python3 res_icons.py <resdump out dir> <res dir>.
Preview tooling only; the PNGs stay in res/ (not committed, not shipped)."""
import glob, os, shutil, sys
from PIL import Image
src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
for p in glob.glob(os.path.join(src, '*.bmp')):
    im = Image.open(p).convert('RGBA')
    px = im.load()
    for y in range(im.height):
        for x in range(im.width):
            r, g, b, a = px[x, y]
            if r == 0 and g == 0 and b == 0:
                px[x, y] = (0, 0, 0, 0)
    im.save(os.path.join(dst, os.path.basename(p)[:-4] + '.png'))
shutil.copy(os.path.join(src, 'realres.lua'), os.path.join(dst, 'realres.lua'))
