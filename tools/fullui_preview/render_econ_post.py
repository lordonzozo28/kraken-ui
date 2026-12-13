"""render_econ_post.py: the delivery box previews (preview/econ/post): Full UI's own delivery box sheet (the
receive and send boxes, drawn and iOS's own rows, three themes) on the four geometries over a bright and a dark
backdrop, a storyboard per geometry. Usage: PADRENDER=... FULLUI_S=2 python3 render_econ_post.py <rec_dir> <out_dir>
(recordings in <rec_dir>/econ)."""
import sys
import render_v17 as R

R.R10.ROUND = 'economy'
R.STATES = [('post_recv', 'Delivery box: received (drawn)'),
            ('post_recv_native', 'Received, iOS\'s own rows'),
            ('post_recv_empty', 'Nothing has come'),
            ('post_send', 'Send box (drawn)'),
            ('post_send_native', 'Send box, iOS\'s own rows'),
            ('post_recv_ffxi', 'FFXI blue: received'), ('post_send_ffxi', 'FFXI blue: send'),
            ('post_recv_light', 'Light glass: received'), ('post_send_light', 'Light glass: send')]
R.TITLE = 'Full UI economy - the delivery box as its own sheet'

if __name__ == '__main__':
    if len(sys.argv) < 4:
        sys.argv.append('econ')
    R.main()
