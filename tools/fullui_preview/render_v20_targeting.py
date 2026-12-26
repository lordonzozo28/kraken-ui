"""render_v20_targeting.py: r17f's targeting lane (preview/v20/targeting): the monsters near as chips on the thumb's
wall, the target's chip with Attack / Check / X, the band and the drawer open, left-handed, the round fan (nothing
targeted, a monster, an NPC, a player), fighting, tap targets over the monsters, the capsule in FFXI blue and Light
glass, on the four geometries over a bright and a dark backdrop.
Usage: FULLUI_S=2 python3 render_v20_targeting.py <rec_dir> <out_dir>  (the recordings: <rec_dir>/v20/tg_*.json)"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('tg_idle', 'Idle: three monsters near, on the wall'),
            ('tg_selected', 'Targeted: Attack / Check / X beside it'),
            ('tg_band', 'The band up: the chips over it'),
            ('tg_drawer', 'The pad\'s drawer open'),
            ('tg_left', 'Controls on the left: mirrored'),
            ('tg_fan_none', 'Tap on the picture: the fan'),
            ('tg_fan_mob', 'The game\'s menu on a monster: the fan'),
            ('tg_fan_npc', 'An NPC: Talk / Check / X'),
            ('tg_fan_player', 'A player: Tell / Check / Invite / X'),
            ('tg_fan_left', 'The fan, left-handed'),
            ('tg_engaged', 'Fighting: Check / X (Disengage on the plate)'),
            ('tg_follow', 'Tap targets over the monsters, the marker'),
            ('tg_follow_max', 'Seven near: five tap targets'),
            ('tg_selected_ffxi', 'FFXI blue'),
            ('tg_selected_light', 'Light glass'),
            ('tg_fan_mob_light', 'The fan in Light glass')]
R.TITLE = 'Full UI round 17f - targeting: chips at the thumb, the capsule, the fan, the X, tap targets'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v20')
    R.main()
