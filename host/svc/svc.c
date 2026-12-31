/* The host services' setup (svc.h). */
#include "svc.h"

#include "chat.h"
#include "cmd.h"
#include "gameui.h"
#include "ipc.h"
#include "keys.h"
#include "life.h"
#include "packets.h"
#include "peers.h"
#include "res.h"
#include "xi.h"

void svc_init(const struct svc_setup *s)
{
	xi_paths_set(s->data_dir, s->game_dir);
	/* records the folders: the DATs load on first use */
	res_init(xi_game_dir(), s->dat_overlays, (int)s->ndat_overlays);
	xi_chat_init();
	xi_packets_init();
	xi_input_init();
	gameui_init();
	ipc_init(xi_data_dir());
	peers_init();
	/* before the menus and the addon host, in the order it ran them */
	life_add(LIFE_FRAME, LIFE_ORDER_UI - 1, "code watch", xi_patch_watch);
	life_add(LIFE_FRAME, LIFE_ORDER_UI - 1, "chat queue", xi_chat_frame);
	life_add(LIFE_FRAME, LIFE_ORDER_UI - 1, "scripts", xi_cmd_frame);
	life_add(LIFE_FRAME, LIFE_ORDER_UI - 1, "ipc", ipc_frame);
	life_add(LIFE_FRAME, LIFE_ORDER_UI - 1, "peers", peers_frame);
	life_add(LIFE_SHUTDOWN, LIFE_ORDER_LATE, "peers", peers_shutdown);
	life_add(LIFE_SHUTDOWN, LIFE_ORDER_LATE, "ipc", ipc_shutdown);
}
