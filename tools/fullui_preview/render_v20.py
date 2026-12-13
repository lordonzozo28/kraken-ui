"""render_v20.py: the world-windows thread's previews (preview/v20): xi_ui_world - the Mog House menus, storage bag
lists (Bags and Find), Config pages, the map's menus, region info, chat mode and the system prompts as Full UI's own
sheets, on the four geometries over a bright and a dark backdrop, a storyboard per family and geometry; the three
themes for the representative four. Usage: FULLUI_S=2 python3 render_v20.py <rec_dir> <out_dir>"""
import os, sys
from PIL import Image, ImageDraw
import render
import render_v10 as R10

SCREENS = R10.SCREENS
LOOKS = [('bright', 'godrays.jpg'), ('dark', 'lighting2.jpg:dark')]
FAMILIES = [
    ('mog', 'Mog House, layout, gardening', ['myroom', 'mogext', 'muse', 'rmlo1', 'rmlo2', 'rmlo3', 'rmlo4',
                                             'plnt1', 'plnt2', 'plnt3', 'plnt4', 'plnt5', 'plnt6']),
    ('bags', 'Storage: bags and Find', ['mogcont', 'mogcont_find', 'storage', 'storage2', 'mnstorag', 'itmstora', 'bankmenu']),
    ('config', 'Config', ['configwi', 'conf11l', 'conf11m', 'conf5m', 'conftxtc', 'conf12wi', 'conf13wi', 'conf1us',
                          'conf2win', 'conf3win', 'conf4', 'conf5win', 'conf6win', 'conf7']),
    ('map', 'Map menus, region, chat mode', ['map0', 'mapv1', 'mapv2', 'mapscan', 'region', 'chatctrl']),
    ('prompts', 'System prompts', ['dead', 'resynus', 'confyn', 'textcol3', 'warnings', 'conf5w1', 'conf5w2']),
    ('themes', 'Dark glass / FFXI blue / Light glass', ['myroom', 'myroom_ffxi', 'myroom_light', 'mogcont', 'mogcont_ffxi',
                                                       'mogcont_light', 'conf3win', 'conf3win_ffxi', 'conf3win_light',
                                                       'dead', 'dead_ffxi', 'dead_light']),
    ('native', 'iOS\'s own rows and alert', ['myroom_native', 'mogcont_native', 'dead_native']),
    ('party', 'Party and alliance', ['prty1', 'prty2', 'prty3', 'prty4', 'prty5us', 'prty6', 'prty7', 'prty8']),
    ('search', 'Search', ['scsibori', 'searchma', 'searchjo', 'chscjob', 'searchle', 'searchna', 'searchra', 'scoption',
                          'sccomite', 'sccomls', 'sccompar', 'chscnati', 'chscrace', 'charlnk']),
    ('more', 'Chocobo, fellow, merits, missions, alarm', ['chocobat', 'choconor', 'chocopc', 'fellow', 'fe_main', 'merit1',
                                                         'merit2', 'merit3', 'missionm', 'alarm']),
    ('macmon', 'Macros, Monstrosity, sort, account', ['mcrmenu', 'mcresmn', 'mcrselop', 'mcrbedit', 'mcrledit', 'mcrmogc',
                                                     'mp_pmode', 'mp_mnabi', 'mp_abisc', 'mp_mncst', 'mp_mnnm', 'mp_mntp2',
                                                     'mp_stwin', 'mp_dead', 'emosortw', 'acoption']),
    ('typing', 'Typing windows (the compose bar) and Config help lines (host D)', ['scname', 'scmlev', 'scchar', 'scindex',
                                                                                 'mp_kncst', 'conf3win_help', 'conf6win_help']),
    ('mappage', 'Map page: Auto, 10, 100 yalms, a stand-in zone map', ['map_auto', 'map_zoom10', 'map_zoom100', 'map_zonemap']),
]
TITLE = 'Full UI world windows (v20)'


def sheet(steps, scr, title, path):
    tw = 230 if 'land' not in scr else 360
    cols = 7 if 'land' not in scr else 4
    rows = [steps[k:k + cols] for k in range(0, len(steps), cols)]
    rh = [max(int(im.height * tw / im.width) for _, im in r) for r in rows]
    out = Image.new('RGB', (16 + cols * (tw + 14), 70 + sum(h + 40 for h in rh)), (18, 18, 21))
    d = ImageDraw.Draw(out)
    d.text((16, 22), title, font=render.font(13, 'bold'), fill=(240, 240, 245))
    y = 60
    for r, h in zip(rows, rh):
        for k, (cap, im) in enumerate(r):
            x = 16 + k * (tw + 14)
            d.text((x, y + 4), cap, font=render.font(9, 'semibold'), fill=(215, 215, 222))
            out.paste(im.resize((tw, int(im.height * tw / im.width))), (x, y + 22))
        y += h + 40
    out.save(path)


def main():
    rec, out = sys.argv[1], sys.argv[2]
    os.makedirs(out, exist_ok=True)
    for look, spec in LOOKS:
        render.set_backdrop(spec)
        for key, ftitle, stems in FAMILIES:
            for scr in SCREENS:
                steps = []
                for stem in stems:
                    base = stem if stem.startswith('map_') else 'world_' + stem
                    src = os.path.join(rec, 'v20', '%s_%s.json' % (base, scr))
                    if not os.path.exists(src):
                        continue
                    img, _, _ = render.render(src, os.path.join(out, '%s_%s_%s.png' % (base, look, scr)))
                    steps.append((stem, img))
                if steps:
                    sheet(steps, scr, '%s - %s, %s (%s)' % (TITLE, ftitle, scr, look), os.path.join(out, 'contact_%s_%s_%s.png' % (key, look, scr)))


if __name__ == '__main__':
    main()
