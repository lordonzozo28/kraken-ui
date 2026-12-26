"""render_econ_aucflow.py: the Auction House flow previews (preview/econ/aucflow): the listings, an item's price
history and Bid, the price sheet and the yes / no (the host's contract stubbed; three themes) on the four geometries over a bright and a dark
backdrop, a storyboard per geometry. Usage: PADRENDER=... FULLUI_S=2 python3 render_econ_aucflow.py <rec_dir> <out_dir>
(recordings in <rec_dir>/econ)."""
import sys
import render_v17 as R

R.R10.ROUND = 'economy'
R.STATES = [('aucf_results', 'Listings (drawn)'), ('aucf_results_native', 'Listings, iOS\'s rows and search'),
            ('aucf_results_search', 'A search'), ('aucf_item', 'One item: history, Bid'),
            ('aucf_price_bid', 'The bid\'s price'), ('aucf_price_nohost', 'No number host call yet'),
            ('aucf_price_sell', 'The asking price'), ('aucf_yesno_sell', 'Yes / no: the sale and its fee'),
            ('aucf_yesno_bid', 'Yes / no: the bid'),
            ('aucf_results_ffxi', 'FFXI blue: listings'), ('aucf_item_ffxi', 'FFXI blue: item'), ('aucf_yesno_sell_ffxi', 'FFXI blue: yes / no'),
            ('aucf_results_light', 'Light glass: listings'), ('aucf_item_light', 'Light glass: item'), ('aucf_yesno_sell_light', 'Light glass: yes / no')]
R.TITLE = 'Full UI economy - the Auction House: listings, an item, the price, yes / no (host contract stubbed)'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('econ')
    R.main()
