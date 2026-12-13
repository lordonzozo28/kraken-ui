"""render_v16.py: round 17's previews (preview/v16): typing with iOS's own compose bar (a real text field on a bar
riding the system keyboard, ios_compose.m) and the picture whole under the keyboard, on the four geometries, over a
bright and a dark backdrop, a storyboard per geometry. The keyboard and the bar are stand-ins for iOS's own drawing
(translucent materials over the picture). Usage: FULLUI_S=2 python3 render_v16.py <rec_dir> <out_dir>."""
import os, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10
R10.ROUND = 'round 17'

SCREENS = R10.SCREENS
LOOKS = [('bright', 'godrays.jpg'), ('dark', 'lighting2.jpg:dark')]
STATES = ['type_empty', 'type_reply', 'type_party', 'type_drawer']
CAPS = {'type_empty': 'Type: the bar on the keys, the picture whole',
        'type_reply': 'Answering a tell (the chat stack above the bar)',
        'type_party': 'A fight: the stacks stay in view',
        'type_drawer': 'The drawer was open: tucked away'}


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    S = render.S
    shots = {}
    for look, spec in LOOKS:
        render.set_backdrop(spec)
        for stem in STATES:
            got = {}
            for scr in SCREENS:
                src = os.path.join(rec, 'v16', '%s_%s.json' % (stem, scr))
                if not os.path.exists(src):
                    continue
                img, _, _ = render.render(src, os.path.join(out, '%s_%s_%s.png' % (stem, look, scr)))
                got[scr] = img
            if got:
                R10.sheet_of('%s (%s)' % (stem, look), got, S).save(os.path.join(out, 'sheet_%s_%s.png' % (stem, look)))
                shots[(stem, look)] = got
    for scr in SCREENS:
        steps = [('%s\n(%s)' % (CAPS[stem], look), shots[(stem, look)][scr]) for look, _ in LOOKS for stem in STATES
                 if (stem, look) in shots and scr in shots[(stem, look)]]
        tw = 300 if 'land' not in scr else 380
        cols = 4
        rows = [steps[k:k + cols] for k in range(0, len(steps), cols)]
        rh = [max(int(im.height * tw / im.width) for _, im in r) for r in rows]
        sheet = Image.new('RGB', (16 + cols * (tw + 14), 70 + sum(h + 54 for h in rh)), (18, 18, 21))
        d = ImageDraw.Draw(sheet)
        d.text((16, 22), 'Full UI round 17 - typing over the picture with iOS\'s keyboard, %s (%s)' % (scr, 'turned' if 'land' in scr else 'upright'),
               font=render.font(13, 'bold'), fill=(240, 240, 245))
        y = 60
        for r, h in zip(rows, rh):
            for k, (cap, im) in enumerate(r):
                x = 16 + k * (tw + 14)
                for j, ln in enumerate(cap.split('\n')):   # (round 17b) two short lines, never into the next column
                    d.text((x, y + 2 + j * 16), ln, font=render.font(8, 'semibold'), fill=(215, 215, 222))
                sheet.paste(im.resize((tw, int(im.height * tw / im.width)), Image.LANCZOS), (x, y + 36))
            y += h + 54
        sheet.save(os.path.join(out, 'storyboard_%s.png' % scr))


if __name__ == '__main__':
    main()
