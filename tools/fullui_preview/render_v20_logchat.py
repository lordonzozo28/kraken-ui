"""render_v20_logchat.py: r17f's log and chat lane (preview/v20/logchat): the combined log on the left (chat bubbles,
merged combat rows, grey system rows) in a busy fight, with the pad's drawer open, in FFXI blue and Light glass; the
same while chatting; pulled out into columns (Communication | Combat | System; two on the cover); the Chat panel while
typing, above the keyboard (the drawn bar and iOS's). Four geometries over a bright and a dark backdrop.
Usage: FULLUI_S=2 python3 render_v20_logchat.py <rec_dir> <out_dir>"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('logchat_busy', 'Busy fight: one stack, repeats merged'),
            ('logchat_busy_drawer', 'The same, the pad\'s drawer open'),
            ('logchat_busy_ffxi', 'FFXI blue'),
            ('logchat_busy_light', 'Light glass'),
            ('logchat_chatting', 'Chatting in a fight'),
            ('logchat_split', 'Pulled out: the columns'),
            ('logchat_split_chatting', 'Pulled out while chatting'),
            ('logchat_panel_typing', 'Chat panel above the keyboard'),
            ('logchat_panel_typing_ios', 'The same, iOS\'s keyboard bar'),
            ('logchat_search_split', 'Search on the columns: "apex" in every column'),
            ('logchat_search_split_light', 'The same, light glass'),
            ('logchat_search_page', 'Search on the Chat page while typing: "TOAD"'),
            ('logchat_search_page_native', 'The same with iOS\'s search field'),
            ('logchat_search_jump', 'A hit tapped: its line scrolled to and lit')]
R.TITLE = 'Full UI round 17f - the combined log, its columns, typing from the chat'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v20')
    R.main()
