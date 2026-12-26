"""render_econ_auc.py: the Auction House previews (preview/econ/auc): Full UI's own sheet for the AH's first
window (Bid, Sell, Sales Status and your sales; drawn and iOS's own rows, three themes) on the four geometries over a bright and a dark
backdrop, a storyboard per geometry. Usage: PADRENDER=... FULLUI_S=2 python3 render_econ_auc.py <rec_dir> <out_dir>
(recordings in <rec_dir>/econ)."""
import sys
import render_v17 as R

R.R10.ROUND = 'economy'
R.STATES = [('auc_home', 'Auction House: the game\'s three choices'),
            ('auc_home_sales', 'With your sales (drawn)'),
            ('auc_home_native', 'iOS\'s own rows'),
            ('auc_home_sales_native', 'With your sales, iOS\'s rows'),
            ('auc_home_sales_ffxi', 'FFXI blue'), ('auc_home_sales_light', 'Light glass')]
R.TITLE = 'Full UI economy - the Auction House\'s first window as its own sheet'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('econ')
    R.main()
