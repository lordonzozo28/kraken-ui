"""render_v20_petbar.py: r17f lane 7's pet bar (preview/v20/petbar): the pet's commands on the band for BST, SMN, PUP,
DRG and GEO (the pet out, a popover open, the call button), a pet job as the subjob, Controls on the left, FFXI blue and
Light glass, on the four geometries over a bright and a dark backdrop, a storyboard per geometry.
Usage: FULLUI_S=2 python3 render_v20_petbar.py <rec_dir> <out_dir> (the recordings in <rec_dir>/v20/petbar_*.json)"""
import sys
import render_v17 as R

R.R10.ROUND = 'round 17f'
R.STATES = [('petbar_bst_out', 'BST: Fight, Heel, Stay, Leave, Ready'),
            ('petbar_bst_ready', 'BST: Ready moves and charges'),
            ('petbar_bst_call', 'BST, no pet: Bestial Loyalty, Jugs'),
            ('petbar_bst_jugs', 'BST: the jug choice'),
            ('petbar_smn_out', 'SMN: Assault .. Blood Pacts (timer)'),
            ('petbar_smn_rage', 'SMN: Ifrit\'s Ward pacts'),
            ('petbar_smn_call', 'SMN, no avatar: the picker'),
            ('petbar_pup_out', 'PUP: Deploy .. Maneuvers'),
            ('petbar_pup_man', 'PUP: the maneuvers, heat'),
            ('petbar_pup_overload', 'PUP overloaded: Cooldown'),
            ('petbar_pup_call', 'PUP, no automaton: Activate'),
            ('petbar_drg_out', 'DRG: the wyvern\'s'),
            ('petbar_drg_call', 'DRG: Call Wyvern'),
            ('petbar_geo_out', 'GEO: the luopan\'s'),
            ('petbar_sub_bst', 'WAR/BST at 49'),
            ('petbar_sub_smn', 'RDM/SMN: Carbuncle\'s wards to 49'),
            ('petbar_bst_left', 'Controls on the left'),
            ('petbar_bst_ffxi', 'FFXI blue'),
            ('petbar_smn_light', 'Light glass'),
            ('petbar_bst_labels', 'Names under actions on'),
            ('petbar_blm', 'BLM (no pet): as before')]
R.TITLE = 'Full UI round 17f - the pet bar'

if __name__ == '__main__':
    while len(sys.argv) < 4:
        sys.argv.append('v20')
    R.main()
