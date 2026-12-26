"""render_v20_items.py: the Items page's parity previews (scenarios_items.lua): the list with its header (fill, gil,
Sort) and flag icons, another bag, an item's record with its actions, the Drop question and Trade, on the four geometries.
Usage: PADRENDER=... FULLUI_S=2 python3 render_v20_items.py <rec_dir> <out_dir>   (recordings: <rec_dir>/v20)"""
import sys
import render_v17 as R

R.R10.ROUND = 'items parity'
R.STATES = [('items_list', 'Items: fill, gil, Sort; Rare / Ex / Augmented as icons'),
            ('items_list_ffxi', 'Items (FFXI blue)'),
            ('items_list_light', 'Items (Light glass)'),
            ('items_satchel', 'Another bag: its fill, the gil still there'),
            ('items_temporary', 'The Temporary bag'),
            ('items_record_use', 'A usable item: Use; Drop greyed until the host holds the game\'s window'),
            ('items_record_use_light', 'A usable item (Light glass)'),
            ('items_record_gear', 'Gear: flags with words, level, jobs, charges, recast'),
            ('items_record_drop', 'With the game\'s window held: Drop is live'),
            ('items_record_confirm', 'Drop asks first'),
            ('items_trade', 'Trade: only with a trade target')]
R.TITLE = 'Full UI - Items page parity with the game\'s Items window'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v20')
    R.main()
