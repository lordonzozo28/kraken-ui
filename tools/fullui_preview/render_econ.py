"""render_econ.py: the economy sheets' previews (preview/econ): the NPC shop as Full UI's own sheet (Buy, Sell, an
item's record and its question; drawn and iOS's own rows) on the four geometries over a bright and a dark backdrop,
a storyboard per geometry. Usage: PADRENDER=... FULLUI_S=2 python3 render_econ.py <rec_dir> <out_dir> (recordings in
<rec_dir>/econ)."""
import sys
import render_v17 as R

R.R10.ROUND = 'economy'
R.STATES = [('shop_buy', 'Shop: Buy (drawn rows)'),
            ('shop_buy_native', 'Shop: Buy, iOS\'s own rows'),
            ('shop_buy_record', 'A tap: the amounts (drawn)'),
            ('shop_buy_confirm', 'Buy 1 asks first'),
            ('shop_buy_record_native', 'The amounts as iOS\'s record'),
            ('shop_buy_poor', 'Too dear: why, no button'),
            ('shop_sell', 'Shop: Sell (drawn rows)'),
            ('shop_sell_native', 'Shop: Sell, iOS\'s own rows'),
            ('shop_sell_record', 'Sell all / Check the price'),
            ('shop_sell_confirm', 'Sell all asks first'),
            ('shop_sell_record_native', 'Sell as iOS\'s record'),
            ('shop_buy_ffxi', 'FFXI blue: Buy'), ('shop_buy_confirm_ffxi', 'FFXI blue: the question'), ('shop_sell_ffxi', 'FFXI blue: Sell'),
            ('shop_buy_light', 'Light glass: Buy'), ('shop_buy_confirm_light', 'Light glass: the question'), ('shop_sell_light', 'Light glass: Sell')]
R.TITLE = 'Full UI economy - the NPC shop as its own sheet'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('econ')
    R.main()
