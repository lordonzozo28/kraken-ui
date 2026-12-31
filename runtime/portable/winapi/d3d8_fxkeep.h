/*
 * An effect's draw by a name for its state (gfx_kept_draw, gfx_gx_fxkeep.h).
 * The name covers what the draw reads of the device but its world matrix, its
 * texture factor, its fog and its vertices. A lit piece of the town, as a door
 * or a lantern, has one too when its list holds its light. Included by d3d8.c.
 */
#pragma once

#pragma weak gfx_kept_draw
#pragma weak gfx_kept_own
#pragma weak d3d8_own_light

enum { RS_LIGHTING = 137, RS_FACTOR = 60, RS_STENCIL = 52 };

/*
 * The render states an unlit draw with no stencil reads. Clipping is left out
 * as GX always clips. Each draw brings its own texture factor and fog: the fog
 * moves a little with the time of day.
 */
static const uint8_t g_kept_states[] = {
	7,   8,	  9,   14,  15,	 16,  17,  19,	20,  22,  23,  24,
	25,  26,  27,  28,  29,	 30,  35,  40,	47,  48,  128, 129,
	130, 131, 140, 151, 152, 154, 155, 156, 157, 158, 162, 163,
	164, 165, 166, 167, 168, 170, 171, 172, 173,
};

struct KeptHash {
	uint32_t a, b;
};

static inline void kept_mix(struct KeptHash *h, uint32_t v)
{
	h->a = (h->a ^ v) * 0x9e3779b1u;
	h->b = (h->b << 13 | h->b >> 19) ^ h->a ^ v;
}

/* lit, and as the town's buffers are */
static inline int kept_town(const State *s)
{
	return s->rs[RS_LIGHTING] && s->vs == 0x152u && s->stride[0] == 36 &&
	       !s->rs[29] && gfx_kept_own && g_zone_fn && !g_merge.on;
}

/* 0: a state no name is given to */
static uint64_t kept_key(const State *s)
{
	struct KeptHash h = { 0x811c9dc5u, 0x2545f491u };
	const Obj *rt = cur_rt(), *of = rt ? rt->container_obj : NULL;

	if ((s->rs[RS_LIGHTING] && !kept_town(s)) || s->rs[RS_STENCIL] ||
	    (s->vs & 1u) || (s->vs & 0xeu) != 2u || s->ps || (of && of->shrunk))
		return 0;
	for (unsigned int i = 0; i < sizeof(g_kept_states); ++i)
		kept_mix(&h, s->rs[g_kept_states[i]]);
	for (int i = 0; i < 8 && s->tss[i][1] != 1; ++i) {
		Obj *t = obj(s->tex[i]);

		if (t && (t->dirty || t->repl || t->kind != O_TEXTURE ||
			  (t->usage & USAGE_RENDERTARGET)))
			return 0;
		for (int k = 1; k < 28; ++k)
			kept_mix(&h, s->tss[i][k]);
		kept_mix(&h, s->tex[i]);
		kept_mix(&h, t ? t->gen : 0);
		if (s->tss[i][24])
			return 0;
	}
	kept_mix(&h, s->vs);
	kept_mix(&h, s->rs[RS_LIGHTING] != 0);
	kept_mix(&h, s->stride[0]);
	kept_mix(&h, g_dev.rt);
	kept_mix(&h, g_dev.ds);
	h.a ^= h.a >> 15;
	return (uint64_t)h.b << 32 | h.a | 1u;
}

/* the piece of the town the draw is, as draw_packet_now finds it */
static int kept_town_draw(struct GfxKept *q, Obj *vb, uint32_t start)
{
	const struct GfxNative *x;
	struct D3d8OwnLight in;
	int zero = 1;

	for (int k = 0; k < 16 && zero; ++k)
		zero = q->wv[k] == 0.0f;
	if (zero || (vb->usage & USAGE_DYNAMIC))
		return 0;
	x = g_zone_fn(vb->guest, vb->mem, vb->size, start, q->prim, q->count);
	if (!x || !x->zone || !d3d8_own_light(&in, x->box))
		return 0;
	/* How bright its colours can be sets how the device makes them. */
	if (x->crange) {
		uint32_t w[6];

		memcpy(w, x->crange, sizeof(w));
		for (int k = 0; k < 6; ++k)
			q->key = (q->key ^ w[k]) * 0x9e3779b97f4a7c15ull;
		q->key = (q->key ^ q->key >> 32) | 1u;
	}
	g_kept_own = q->key;
	return gfx_kept_own(q, x, &in);
}

/* 1 drawn; 0: draw it as any other, g_kept_key its state's name */
static int kept_draw(uint32_t prim, uint32_t count, uint32_t start)
{
	static uint32_t gen, stride, rt, ds, frame;
	static uint64_t key, serial;
	const State *s = &g_dev.cur;
	const int town = kept_town(s);
	struct GfxKept q;
	float wv[16];
	Obj *vb;

	g_kept_key = g_kept_own = 0;
	if (!(town || g_effect_draw) || !gfx_kept_draw || g_cap || g_gpu_skip ||
	    gpu_sites() || wr_target())
		return 0;
	if (rt != g_dev.rt || ds != g_dev.ds || frame != g_presents) {
		frame = g_presents;
		serial = 0;
	}
	if (gen != g_pb_sgen - g_kept_same || stride != s->stride[0] ||
	    rt != g_dev.rt || ds != g_dev.ds) {
		gen = g_pb_sgen - g_kept_same;
		stride = s->stride[0];
		rt = g_dev.rt;
		ds = g_dev.ds;
		key = kept_key(s);
	}
	vb = cur_stream(0);
	if (!key || !vb || vb->kind != O_VB || !vb->mem || vb->water)
		return 0;
	if (!town)
		g_kept_key = key;
	q.buf = town ? NULL : static_buffer(vb);
	q.data = NULL;
	if (!q.buf && !town) {
		if ((uint64_t)(start + prim_vertices(prim, count)) * stride >
		    vb->size)
			return 0;
		q.data = (const uint8_t *)GUEST_PTR(vb->mem) + start * stride;
	}
	apply_targets();
	mat_mul(wv, s->xf[24], s->xf[2]);
	q.key = key;
	q.wv = wv;
	q.proj = s->xf[3];
	q.vp = s->vp;
	q.at = start * stride;
	q.stride = stride;
	q.prim = prim;
	q.count = count;
	q.factor = s->rs[RS_FACTOR];
	q.fog[0] = s->rs[36];
	q.fog[1] = s->rs[37];
	q.fog[2] = s->rs[38];
	q.fog[3] = s->rs[34];
	q.fresh = serial != g_z3c_serial;
	if (!(town ? kept_town_draw(&q, vb, start) : gfx_kept_draw(&q)))
		return 0;
	vb->drawn = g_ws.frame;
	for (int i = 0; i < 8 && s->tss[i][1] != 1; ++i) {
		Obj *t = obj(s->tex[i]);

		if (t)
			t->drawn = g_ws.frame;
	}
	g_count_draws++;
	g_count_verts += prim_vertices(prim, count);
	serial = ++g_z3c_serial;
	return 1;
}
