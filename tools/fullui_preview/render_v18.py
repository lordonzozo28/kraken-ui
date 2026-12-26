"""render_v18.py: round 17 step 2's previews (preview/v18): iOS's own controls over the game (host/ios_native.m), drawn
as stand-ins from the spec the layer sent (native_ui.py), on the four geometries over a bright and a dark backdrop,
a storyboard per geometry. Usage: PADRENDER=... FULLUI_S=2 python3 render_v18.py <rec_dir> <out_dir>"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('band_search', 'Band search: UISearchTextField'),
            ('band_edit', 'Band Edit: UICollectionView, drag to reorder'),
            ('items', 'Bags: inset list, panel chrome'),
            ('items_filter', 'Bags filter: UIMenu'),
            ('items_record', 'An item tapped: its record (a sheet)'),
            ('items_select', 'Select: UIToolbar at the foot'),
            ('equip', 'Equipment drawer: panel chrome'),
            ('menu_search', 'Menu search: UISearchTextField'),
            ('logout_alert', 'Log out: UIAlertController'),
            ('hud_menu', 'Element held: UIMenu'),
            ('layout', 'Layout: the iOS controls switches')]
R.TITLE = 'Full UI round 17f - iOS\'s own controls, compact (stand-ins drawn from the spec and N.layout)'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v18')
    R.main()
