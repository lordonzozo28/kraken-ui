"""render_v20_prompts.py: r17f lane prompts (preview/v20/prompts): the cards a game question becomes - a yes / no
with its question (the alert), a cutscene's 3 choices (the talk card, the Controls pill beside it), the same with no
captions yet, a long list, an unknown window, a number's entry (with and without the game's value), and the FFXI blue
and Light glass examples - on the four geometries over a bright and a dark backdrop.
Usage: FULLUI_S=2 python3 render_v20_prompts.py <rec_dir> <out_dir>   (the recordings: <rec_dir>/v20)"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('prompts_yesno', 'Yes / no: the question as the title'),
            ('prompts_yesno_talk', 'Yes / no: the NPC\'s line as the question'),
            ('prompts_talk_event', 'Cutscene: 3 choices, the talk card'),
            ('prompts_talk_nocap', 'The same, no captions yet: Choice N'),
            ('prompts_long_list', 'A long list: the sheet, the question'),
            ('prompts_unknown', 'Unknown window: never a confirm'),
            ('prompts_number', 'Number: the game\'s value'),
            ('prompts_number_blind', 'Number: no value from the host'),
            ('prompts_talk_event_ffxi', 'FFXI blue: the talk card'),
            ('prompts_yesno_light', 'Light glass: the alert')]
R.TITLE = 'Full UI round 17f - prompts: every question shown, never all-or-nothing'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('v20')
    R.main()
