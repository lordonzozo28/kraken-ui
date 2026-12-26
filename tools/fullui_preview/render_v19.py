"""render_v19.py: r17f's safety net (preview/v19): a game window Full UI has no page for as a generic list (drawn and
iOS's own rows), a yes / no, a number's entry, a cutscene (the HUD waiting, one pill) and a cutscene's choice, on the
four geometries over a bright and a dark backdrop. Usage: PADRENDER=... FULLUI_S=2 python3 render_v19.py <rec_dir> <out_dir>"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('generic_choice', 'Unknown window: its items as a list'),
            ('generic_choice_native', 'The same, iOS\'s own rows'),
            ('generic_yesno', 'A yes / no'),
            ('generic_number', 'A number\'s entry: - + -10 +10, OK'),
            ('event_cutscene', 'Cutscene: the HUD waits, one pill'),
            ('event_choice', 'Cutscene choice the host does not lift')]
R.TITLE = 'Full UI round 17f - the safety net: never stuck in a game window'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v19')
    R.main()
