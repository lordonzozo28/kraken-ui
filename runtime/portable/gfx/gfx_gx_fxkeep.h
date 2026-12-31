/*
 * The state of an effect's draw, kept. A crowd's spells are up to a thousand
 * small draws a frame. Their meshes are GX's own lists (gfx_gx_mesh.h), but
 * each draw had its whole Direct3D state worked out again, 45 us. Four in five
 * have the state of one of the last hundred. The PS2 calls such a mesh with a
 * matrix and a colour. So here: a state seen once is sent as it was made, with
 * the draw's own place, texture factor, fog and list. A mesh the game writes at
 * each draw, as a cloud of sparks, has its vertices sent in place of the list.
 *
 * d3d8.c names a state by a key. Unlit draws alone, with no texture transform
 * (wl_d3d8_zgx_make refuses the rest, and the refusal is kept too).
 *
 * FFXI_GX_FXKEEP=0 off, 2 the check: the kept state is sent, then the draw is
 * made the general way, which must find nothing left to send. Included by
 * gfx_gx.c.
 */
#pragma once
#include "gx_native.h"
#include "zgx_own.h"

/* gfx_gx_mesh.h's */
static struct ZgxOwn *mesh_find(const uint8_t *base, const struct GfxBuf *b,
				uint32_t shape, uint32_t stride, uint32_t now,
				uint64_t *key);

/* where a vertex has its parts */
struct MeshFrom {
	uint32_t position, normal, color, texcoord;
	uint8_t has_normal, has_color, has_texcoord;
};
struct MeshHead;
static const uint32_t *mesh_words(const struct MeshFrom *f, int lit,
				  const uint8_t *base, uint32_t stride,
				  uint32_t n, struct MeshHead *h);
static void mesh_arrays(WlD3d8External *a, const uint32_t *w);
static struct MeshFrom mesh_from(const GfxDraw *d);

enum { FXK_SETS = 128, FXK_WAYS = 2, FXK_WHY = 12, FXK_SEND = 256 };

struct FxKept {
	uint64_t key; /* 0: none */
	uint32_t used;
	uint8_t ok, fog_type, normals;
	uint32_t tag, zbias;
	struct GxnRecipe gxn;
	WlD3d8FxBinds binds;
	struct MeshFrom from;
};

static struct {
	struct FxKept *k;
	int mode, asked;
	uint64_t checking; /* the key of the draw to check, 0 none */
	uint32_t epoch, clock;
	uint64_t sent[WL_GX_FIFO_KINDS];
	WlD3d8ZgxClass place; /* and where it was, and its fog */
	WlGxDirectFog fog;
	uint32_t draws, sent_now, made, refused, unseen, unlisted, lost;
	uint32_t checked, wrong;
	uint32_t why[FXK_WHY];
} g_fxk;

static int fxk_ready(void)
{
	if (!g_fxk.asked) {
		const char *e = getenv("FFXI_GX_FXKEEP");

		g_fxk.asked = 1;
		g_fxk.mode = e && *e ? atoi(e) : 1;
		if (g_fxk.mode > 0)
			g_fxk.k = calloc(FXK_SETS * FXK_WAYS, sizeof(*g_fxk.k));
	}
	return g_fxk.k != NULL;
}

/* the key's place, or the one to use for it */
static struct FxKept *fxk_at(uint64_t key)
{
	struct FxKept *set =
		&g_fxk.k[(uint32_t)(key >> 40) % FXK_SETS * FXK_WAYS];
	struct FxKept *old = set;

	for (int i = 0; i < FXK_WAYS; ++i) {
		if (set[i].key == key)
			return &set[i];
		if (set[i].used < old->used)
			old = &set[i];
	}
	return old;
}

/* the state of the draw just made from the list tag, on the device still */
static void fxk_make(const GfxDraw *d, uint64_t key, uint32_t tag,
		     WlD3d8External *e)
{
	struct FxKept *k;
	WlD3d8External x;
	WlD3d8ZgxMat m;
	unsigned int why;
	uint32_t fog_color;
	float fog[3];

	if (!key || !fxk_ready())
		return;
	k = fxk_at(key);
	if (k->key == key && !k->ok)
		return;
	memset(k, 0, sizeof(*k));
	k->key = key;
	k->used = ++g_fxk.clock;
	g_fxk.made++;
	x = *e;
	x.kept = true;
	why = wl_d3d8_zgx_make(g_dev, &x, &m, false);
	if (why != WL_D3D8_ZGX_OK || m.lit || m.ortho || m.tag != tag ||
	    !wl_d3d8_fxkeep_binds(g_dev, &m, &k->binds)) {
		g_fxk.refused++;
		g_fxk.why[why && why < FXK_WHY ? why : 0]++;
		return;
	}
	k->gxn.tev = m.tev;
	k->gxn.px = (struct GxnPixel){
		.ztest = m.r.ztest,
		.zfunc = m.r.zfunc,
		.zwrite = m.r.zwrite,
		.zearly = m.r.zearly,
		.acomp = m.r.acomp,
		.aref = m.r.aref,
		.bmode = m.r.bmode,
		.bsrc = m.r.bsrc,
		.bdst = m.r.bdst,
		.blogic = m.r.blogic,
		.cupd = m.r.cupd,
		.aupd = m.r.aupd,
		.cull = m.r.cull,
		.dither = m.r.dither,
	};
	k->gxn.layout = m.layout;
	k->tag = m.tag;
	k->fog_type = m.fog_type;
	k->normals = d->vs.el[GFX_R_NORMAL].used != 0;
	k->from = mesh_from(d);
	wl_d3d8_fxkeep_state(g_dev, fog, &fog_color, &k->zbias);
	k->ok = 1;
}

/* GX as another left it: the target taken, the view sent */
static int fxk_enter(int fresh)
{
	float vp[4];
	uint32_t sc[4];

	if (!fresh && g_fxk.epoch == wl_gx_shadow_epoch())
		return 1;
	if (!wl_d3d8_zgx_view(g_dev, vp, sc))
		return 0;
	gxn_unknown();
	wl_gx_direct_viewport(vp[0], vp[1], vp[2], vp[3]);
	wl_gx_direct_scissor(sc[0], sc[1], sc[2], sc[3]);
	return 1;
}

static void fxk_factor(struct FxKept *k, uint32_t argb)
{
	const uint32_t f = argb << 8 | argb >> 24;
	WlTevProgram *t = &k->gxn.tev;

	if (!(t->preload_mask & 1u << WL_TEV_REG2) ||
	    t->preload[WL_TEV_REG2] == f)
		return;
	t->preload[WL_TEV_REG2] = f;
	if (g_gxn.recipe == &k->gxn)
		g_gxn.recipe = NULL;
}

static void fxk_log(void)
{
	static uint64_t since;
	static int on = -1;
	const uint64_t now = rt_monotonic_ns();

	if (on < 0)
		on = env_on("FFXI_GX_SLOWLOG");
	if ((!on && g_fxk.mode < 2) || now - since < 5000000000ull)
		return;
	if (since)
		rt_log("[fxkeep] %u draws with a kept state, %u of them with no list; not: %u state not seen, %u no list, %u lost; %u states made, %u of them refused (state %u, colours %u, coordinates %u, texture %u, other %u); checked %u, %u wrong\n",
		       g_fxk.draws, g_fxk.sent_now, g_fxk.unseen,
		       g_fxk.unlisted, g_fxk.lost, g_fxk.made, g_fxk.refused,
		       g_fxk.why[WL_D3D8_ZGX_STATE],
		       g_fxk.why[WL_D3D8_ZGX_COLORS],
		       g_fxk.why[WL_D3D8_ZGX_COORDS],
		       g_fxk.why[WL_D3D8_ZGX_TEXTURE], g_fxk.why[0],
		       g_fxk.checked, g_fxk.wrong);
	since = now;
	g_fxk.draws = g_fxk.sent_now = g_fxk.unseen = g_fxk.unlisted =
		g_fxk.lost = 0;
	g_fxk.made = g_fxk.refused = 0;
	memset(g_fxk.why, 0, sizeof(g_fxk.why));
}

static void fxk_state(struct FxKept *k, const WlD3d8ZgxClass *c)
{
	gxn_apply(&k->gxn);
	wl_gx_direct_position_matrix((const float (*)[4])c->pos);
	wl_gx_direct_projection((const float (*)[4])c->proj, false);
}

/*
 * The check of a town's piece: the general way tries it with its lights first,
 * which may set another TEV program, so the kept state is sent once more.
 * A fog that has just changed is sent again by the device in any case, and
 * counts as wrong here once.
 */
static void fxk_check_own(const GfxDraw *d)
{
	struct FxKept *k;

	if (!g_fxk.checking || g_fxk.checking != d->kept_own)
		return;
	k = fxk_at(d->kept_own);
	gxn_unknown();
	fxk_state(k, &g_fxk.place);
	wl_d3d8_zgx_fog_set(k->fog_type ? &g_fxk.fog : NULL);
	wl_gx_shadow_fifo_counts(g_fxk.sent);
	wl_d3d8_zgx_leave(g_dev, false);
}

/* the check: what the general way sent after the kept state */
static void fxk_check(const GfxDraw *d)
{
	uint64_t now[WL_GX_FIFO_KINDS];
	const uint64_t key = g_fxk.checking;
	int bad = 0;

	g_fxk.checking = 0;
	if (!key || (key != d->kept && key != d->kept_own))
		return;
	g_fxk.checked++;
	wl_gx_shadow_fifo_counts(now);
	for (int i = 0; i < WL_GX_FIFO_KINDS; ++i)
		bad |= i != WL_GX_FIFO_VERTEX && now[i] != g_fxk.sent[i];
	if (!bad || g_fxk.wrong++ >= 8)
		return;
	rt_log("[fxkeep] wrong: the general way still sent state %u, TEV %u, texture %u, matrix %u, layout %u bytes (fog %u, blend %u, stages %u)\n",
	       (uint32_t)(now[WL_GX_FIFO_STATE] - g_fxk.sent[WL_GX_FIFO_STATE]),
	       (uint32_t)(now[WL_GX_FIFO_TEV] - g_fxk.sent[WL_GX_FIFO_TEV]),
	       (uint32_t)(now[WL_GX_FIFO_TEXTURE] -
			  g_fxk.sent[WL_GX_FIFO_TEXTURE]),
	       (uint32_t)(now[WL_GX_FIFO_MATRIX] -
			  g_fxk.sent[WL_GX_FIFO_MATRIX]),
	       (uint32_t)(now[WL_GX_FIFO_LAYOUT] -
			  g_fxk.sent[WL_GX_FIFO_LAYOUT]),
	       d->fs.fog, d->pipe.blend, d->fs.nstages);
}

/* the vertices of a mesh with no list, under the kept state on GX */
static int fxk_send(const struct FxKept *k, const struct GfxKept *q, uint32_t n)
{
	const uint32_t *w =
		mesh_words(&k->from, 0, q->data, q->stride, n, NULL);
	WlD3d8External a = { 0 };

	mesh_arrays(&a, w);
	g_fxk.sent_now++;
	return wl_d3d8_fxkeep_send(g_dev, k->tag, &a, xb_prim(q->prim), n);
}

/* the kept state k with the draw's own place, and its list or vertices */
static int fxk_run(struct FxKept *k, const struct GfxKept *q,
		   const struct ZgxOwn *own, uint32_t n)
{
	WlD3d8ZgxClass c;
	WlD3d8ZgxMat fm;
	WlGxDirectFog f = { 0 };

	g_fxk.checking = 0;
	if (!use_target() || !fxk_enter(q->fresh))
		return g_fxk.lost++, 0;
	if (memcmp(L.proj, q->proj, sizeof(L.proj))) {
		wl_d3d8_set_transform(g_dev, 1, q->proj);
		memcpy(L.proj, q->proj, sizeof(L.proj));
	}
	if (!wl_d3d8_fxkeep_place(g_dev, q->wv, k->zbias, &c))
		goto lost;
	memcpy(L.wv, q->wv, sizeof(L.wv));
	if (!wl_d3d8_fxkeep_bind(g_dev, &k->binds)) {
		/* (its texture was made again, or given back) */
		k->key = 0;
		goto lost;
	}
	fxk_factor(k, q->factor);
	fxk_state(k, &c);
	if (k->fog_type) {
		float fog[3];

		memcpy(fog, q->fog, sizeof(fog));
		fm.fog_type = k->fog_type;
		wl_d3d8_zgx_fog(&fm, &c, fog[0], fog[1], fog[2], q->fog[3], &f);
	}
	wl_d3d8_zgx_fog_set(k->fog_type ? &f : NULL);
	if (g_fxk.mode > 1) {
		g_fxk.place = c;
		g_fxk.fog = f;
		wl_gx_shadow_fifo_counts(g_fxk.sent);
		g_fxk.checking = k->key;
		goto left;
	}
	if (own ? !wl_gx_direct_list_call(&own->gl) : !fxk_send(k, q, n))
		goto lost;
	wl_d3d8_zgx_counts(g_dev, 1, own ? own->gl.vertices : n);
	wl_d3d8_zgx_leave(g_dev, false);
	g_fxk.epoch = wl_gx_shadow_epoch();
	g_fxk.draws++;
	g_st.draws++;
	g_st.verts += n;
	return 1;
lost:
	g_fxk.lost++;
left:
	wl_d3d8_zgx_leave(g_dev, false);
	return 0;
}

/* the list of a town's piece in this light, if there is one */
static struct ZgxOwn *own_find(const struct D3d8OwnLight *in,
			       const struct GfxNative *x, uint32_t prim,
			       uint32_t n, uint32_t now, uint64_t *place,
			       int *ours);

int gfx_kept_own(const struct GfxKept *q, const struct GfxNative *x,
		 const struct D3d8OwnLight *in)
{
	const uint32_t n = vertex_count(q->prim, q->count);
	struct FxKept *k;
	struct ZgxOwn *own;
	uint64_t place;
	int ours;

	if (!g_up || !L.valid || g_view_stale || !fxk_ready() ||
	    memcmp(L.vp, q->vp, sizeof(L.vp)))
		return 0;
	fxk_log();
	k = fxk_at(q->key);
	if (k->key != q->key || !k->ok)
		return g_fxk.unseen++, 0;
	k->used = ++g_fxk.clock;
	own = own_find(in, x, xb_prim(q->prim), n, wl_gx_frame_index(), &place,
		       &ours);
	if (!own || own->gl.tag != k->tag)
		return g_fxk.unlisted++, 0;
	if (!fxk_run(k, q, own, n))
		return 0;
	g_own_n.draws++;
	return 1;
}

int gfx_kept_draw(const struct GfxKept *q)
{
	const struct GfxBuf *b = q->buf;
	const uint32_t n = vertex_count(q->prim, q->count),
		       prim = xb_prim(q->prim), now = wl_gx_frame_index();
	struct FxKept *k;
	struct ZgxOwn *own = NULL;
	uint64_t list;

	if (!g_up || !L.valid || g_view_stale || !fxk_ready() ||
	    memcmp(L.vp, q->vp, sizeof(L.vp)))
		return 0;
	fxk_log();
	k = fxk_at(q->key);
	if (k->key != q->key || !k->ok) {
		g_fxk.unseen++;
		return 0;
	}
	k->used = ++g_fxk.clock;
	if (q->data) {
		if (!n || n > FXK_SEND || (prim != 5 && prim != 6))
			return g_fxk.unlisted++, 0;
	} else {
		if (!b || !b->data || !n || q->at >= b->size ||
		    (uint64_t)n * q->stride > b->size - q->at)
			return g_fxk.unlisted++, 0;
		own = mesh_find(b->data + q->at, b,
				(uint32_t)k->normals << 1 | prim << 2 | n << 8,
				q->stride, now, &list);
		if (!own || own->gl.tag != k->tag)
			return g_fxk.unlisted++, 0;
	}
	return fxk_run(k, q, own, n);
}
