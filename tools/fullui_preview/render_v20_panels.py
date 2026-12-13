"""render_v20_panels.py: r17f lane panels' previews (preview/v20/panels): the Mog House job change as our own panel
(Main, Sub, the job list with Back; Dark glass, FFXI blue, Light glass), the compact Bags list with its Rare / Ex / Aug
pills, the item's record (drawn and iOS's sheet), Select's bar, the Equipment drawer and a slot's bubble, the band's
Edit grid, on the four geometries over a bright and a dark backdrop, a storyboard per geometry.
Usage: PADRENDER=... FULLUI_S=2 python3 render_v20_panels.py <rec_dir> <out_dir>   (recordings: <rec_dir>/v20)"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('panels_jobs_main', 'Job change: Main (Dark glass)'),
            ('panels_jobs_main_ffxi', 'Job change: Main (FFXI blue)'),
            ('panels_jobs_main_light', 'Job change: Main (Light glass)'),
            ('panels_jobs_sub', 'Job change: Sub'),
            ('panels_jobs_list', 'The game\'s job list up: Back'),
            ('panels_jobs_pending', 'A job tapped, waiting for the list'),
            ('panels_items_gear', 'Items: 36 pt rows, Rare / Ex / Aug pills'),
            ('panels_items_gear_ffxi', 'Items (FFXI blue)'),
            ('panels_items_gear_light', 'Items (Light glass)'),
            ('panels_items_record', 'An item\'s record (drawn)'),
            ('panels_items_record_native', 'An item\'s record (iOS sheet)'),
            ('panels_items_select', 'Select: two picked, the bar'),
            ('panels_equip', 'Equipment drawer'),
            ('panels_equip_slot', 'A slot\'s bubble'),
            ('panels_equip_slot_light', 'A slot\'s bubble (Light glass)'),
            ('panels_band_edit_native', 'Band Edit: sections one under another')]
R.TITLE = 'Full UI round 17f - panels: job change, items, record, equipment, Edit'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v20')
    R.main()
