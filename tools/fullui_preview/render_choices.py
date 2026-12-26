"""render_choices.py: fullui-choices (preview/choices): an NPC's event menu as a native list, named from the zone's
dialog file - a yes / no (the alert), four options (the talk card, all four), nine (the list), home points with options
the event fills (the rows the game shows only) and one not read (the game's own window), Light glass - on the four
geometries over a bright and a dark backdrop.
Usage: FULLUI_S=2 python3 render_choices.py <rec_dir> <out_dir>   (the recordings: <rec_dir>/choices)"""
import sys
import render_v17 as R

R.R10.ROUND = 'fullui-choices'
R.STATES = [('yesno', 'Brave the wilds? (Yes. / No.)'),
            ('four', 'Rasdinice: all four options'),
            ('nine', 'Nine categories: the list'),
            ('homepoint', 'Home points: the rows on screen'),
            ('homepoint_unread', 'A row not read: the game\'s window'),
            ('four_light', 'Light glass')]
R.TITLE = 'Full UI - NPC menus from the dialog file: every option, a tap'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('choices')
    R.main()
