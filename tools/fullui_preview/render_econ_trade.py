"""render_econ_trade.py: the trade window's previews (preview/econ/trade): Full UI's own trade sheet (both sides,
the OK capsules, the question, drawn and iOS's own rows, three themes) on the four geometries over a bright and a dark
backdrop, a storyboard per geometry. Usage: PADRENDER=... FULLUI_S=2 python3 render_econ_trade.py <rec_dir> <out_dir>
(recordings in <rec_dir>/econ)."""
import sys
import render_v17 as R

R.R10.ROUND = 'economy'
R.STATES = [('trade_empty', 'Trade just opened'),
            ('trade_items', 'Both sides (drawn rows)'),
            ('trade_items_native', 'Both sides, iOS\'s own rows'),
            ('trade_they_ok', 'They pressed OK'),
            ('trade_me_ok', 'Both OK'),
            ('trade_confirm', 'OK asks first, the trade in words'),
            ('trade_items_ffxi', 'FFXI blue'), ('trade_confirm_ffxi', 'FFXI blue: the question'),
            ('trade_items_light', 'Light glass'), ('trade_confirm_light', 'Light glass: the question')]
R.TITLE = 'Full UI economy - the trade window as its own sheet'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('econ')
    R.main()
