/*
 * A map model goes with its file. Included by ps2limits.inc.
 *
 * A prop such as a market stall can have its glow in a map model (an Mmb).
 * An effect finds the model by name among all those of the zone. Several
 * stalls use the same names, so one stall's lamps can show another's model.
 * The game keeps the models until the zone changes, even when the file they
 * came from is freed, and their pictures with it. A lamp that shows such a
 * model is a white square. The PC rarely frees a file, but FFXI_PS2_RESFREE
 * does so each time a prop leaves.
 *
 * So an effect gets the model of its own file. When a file is freed, its
 * models lose their names at once. At a later frame, when no effect uses
 * them, they are removed with the game's own function. FFXI_MODEL_DROP=0 is
 * the game's way.
 */
#if defined(HAVE_RES_WALK) && defined(FFXI_WRAP_RES_FREE) && \
	defined(FFXI_WRAP_MODEL_OWN) && FFXI_WRAP_RES_FREE == 0x10073930u
#define HAVE_MODEL_DROP 1
extern GuestFn rt_wrap_res_free, rt_wrap_model_own;
extern const GuestFn rt_orig_res_free, rt_orig_model_own;

enum {
	MD_MAP = 0x105fd17c, /* the map's renderer */
	MD_REMOVE = 0x10177a70, /* its removal of one model */
	MD_GENERATORS = 0x1047add0 + 4 * 5, /* the first one's handle */
	MD_FILE = 0x01, /* resource types */
	MD_MODEL = 0x2e,
	MD_QUEUE = 256,
	MD_AGAIN_MS = 250,
};

static struct {
	uint32_t at[MD_QUEUE], n;
	uint64_t next;
	uint32_t dropped, kept, full;
} g_md;

/* The models of the zone in use, the first; 0 when there are none. */
static uint32_t model_list(void)
{
	uint32_t map = rd32(MD_MAP);

	if (!res_ok(map))
		return 0;
	if (rd32(map + 0x54u))
		map += 0x78u * rd32(map + 0x38u);
	return rd32(map + 0xa8u);
}

static int model_listed(uint32_t model)
{
	uint32_t m = model_list();

	for (uint32_t n = 0; m && m != model && n < 65536u; ++n)
		m = rd32(m);
	return m == model;
}

/*
 * (the bytes of an Mmb the effect's own file has) returns the model of that
 * name. Once the Mmb is open, its first word is the model made from it.
 */
static void model_own_first(Guest *g)
{
	const uint32_t model = rd32(rt_arg(g, 0));

	if (res_ok(model) && model_listed(model))
		rt_return(g, model, 4);
	else
		RT_NEXT(model_own, model_own_first, g);
}

/* A generator names its model in what it makes elements of (+0xe4). */
static int model_used(uint32_t model)
{
	uint32_t link = rd32(MD_GENERATORS);

	for (uint32_t n = 0; link && n < 65536u; ++n) {
		const uint32_t gen = rd32(link);
		uint32_t what;

		if (!res_ok(gen))
			break;
		what = rd32(gen + 0xe4u);
		if (res_ok(what) && rd32(what + 8u) == model)
			return 1;
		link = rd32(gen + 0x10u);
	}
	return 0;
}

/* (handle) frees a file nothing refers to, or a single resource. */
static void res_free_models(Guest *g)
{
	static uint32_t found[64];
	const uint32_t h = rt_arg(g, 0), res = h ? rd32(h) : 0;
	uint32_t link, n = 0;

	if (!res_ok(res) || (rd32(res + 0x24u) & 0x7fu) != MD_FILE ||
	    rd16(res + 0x18u) & 0x7fffu) {
		RT_NEXT(res_free, res_free_models, g);
		return;
	}
	link = rd32(res + 8u);
	for (uint32_t i = 0; link && i < 65536u && n < 64u; ++i) {
		const uint32_t r = rd32(link);

		if (!res_ok(r))
			break;
		if ((rd32(r + 0x24u) & 0x7fu) == MD_MODEL && rd32(r + 0x30u))
			found[n++] = rd32(r + 0x30u);
		link = rd32(r + 8u);
	}
	RT_NEXT(res_free, res_free_models, g);
	if (rd32(h) == res)
		return;
	while (n--) {
		if (!model_listed(found[n]))
			continue;
		wr8(found[n] + 8u, 0);
		if (g_md.n < MD_QUEUE)
			g_md.at[g_md.n++] = found[n];
		else
			g_md.full++;
	}
}

static void model_drop_frame(void)
{
	const uint64_t now = rt_monotonic_ns() / 1000000ull;
	uint32_t keep = 0;

	if (!g_md.n || now < g_md.next)
		return;
	g_md.next = now + MD_AGAIN_MS;
	for (uint32_t i = 0; i < g_md.n; ++i) {
		uint32_t m = g_md.at[i];

		/* Gone with a zone change, and its place used again. */
		if (!model_listed(m) || rd8(m + 8u))
			continue;
		if (model_used(m)) {
			g_md.at[keep++] = m;
			g_md.kept++;
			continue;
		}
		guest_thiscall(MD_REMOVE, rd32(MD_MAP), 1, &m);
		g_md.dropped++;
	}
	g_md.n = keep;
}

static void model_drop_setup(void)
{
	const char *e = getenv("FFXI_MODEL_DROP");

	if (e && e[0] == '0')
		return;
	RT_WRAP(model_own, RT_ORDER_NORMAL, model_own_first);
	RT_WRAP(res_free, RT_ORDER_NORMAL, res_free_models);
}

/* The [heap] line's part. */
static void model_drop_log(char *out, size_t cap)
{
	out[0] = 0;
	if (g_md.dropped || g_md.n)
		snprintf(
			out, cap,
			" map models removed with their file %u, waiting %u (looks %u, no room %u);",
			g_md.dropped, g_md.n, g_md.kept, g_md.full);
}
#else
static inline void model_drop_frame(void)
{
}
static inline void model_drop_setup(void)
{
}
static inline void model_drop_log(char *out, size_t cap)
{
	(void)cap;
	out[0] = 0;
}
#endif
