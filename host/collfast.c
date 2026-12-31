/*
 * The collision ray against a model actor (coll_ray) tests every triangle of
 * the model, and builds each triangle's normal before it finds that the ray is
 * nowhere near. A model of tens of thousands of triangles costs milliseconds
 * a frame that way.
 *
 * Here the triangles whose box does not touch the ray's box are left out. The
 * game's own function then runs over a copy of the model that holds the rest,
 * in the same order and winding, so the game still picks and computes the hit.
 */
#include "collfast.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "build.h"
#include "gwin.h"
#include "runtime.h"

#if defined(FFXI_WRAP_COLL_RAY) && defined(FFXI_WRAP_COLL_PLACE)

/* Added around the ray's box, in yalms. */
#define MARGIN 0.05f
/* Bytes of a vertex. The position is the first 12. */
#define STRIDE 36u
/*
 * One kept triangle in the copy, as a part of its own: a 0x14 byte header,
 * three vertices, the index count and up to four indices.
 */
#define RECORD (0x14u + 3 * STRIDE + 4 + 8)
#define KEPT_MAX 4096u
#define COPY_SIZE (0x100u + KEPT_MAX * RECORD)

/* Guest memory for the copy: the model, its block, then its one group. */
static uint32_t g_copy;

/* Not fminf and fmaxf: some compilers call the C library for those. */
static inline float minf(float a, float b)
{
	return a < b ? a : b;
}

static inline float maxf(float a, float b)
{
	return a > b ? a : b;
}

/* 1 when a ray inside the box lo..hi cannot hit the triangle. */
static int far_triangle(float v[3][3], const float *lo, const float *hi)
{
	float a[3], b[3], longest = 0, gap = 0;
	float x, y, z, cross2, l2;
	int k;

	for (k = 0; k < 3; ++k) {
		float mn = minf(v[0][k], minf(v[1][k], v[2][k]));
		float mx = maxf(v[0][k], maxf(v[1][k], v[2][k]));

		gap = maxf(maxf(lo[k] - mx, mn - hi[k]), gap);
	}
	if (!(gap > 0))
		return 0;
	for (k = 0; k < 3; ++k) {
		a[k] = v[1][k] - v[0][k];
		b[k] = v[2][k] - v[0][k];
		longest = maxf(longest, maxf(fabsf(a[k]), fabsf(b[k])));
		longest = maxf(longest, fabsf(v[2][k] - v[1][k]));
	}
	x = a[1] * b[2] - a[2] * b[1];
	y = a[2] * b[0] - a[0] * b[2];
	z = a[0] * b[1] - a[1] * b[0];
	cross2 = x * x + y * y + z * z;
	l2 = longest * longest;
	/* Huge, or a normal made of rounding alone: the game decides. */
	if (!(longest < 1000.0f && cross2 > 1e-10f * l2 * l2 && cross2 > 0))
		return 0;
	/*
	 * The game's edge test forgives 0.0001, so a hit can lie this far past
	 * the corners. The thinner or smaller the triangle, the farther.
	 */
	return gap > 2e-3f * longest / sqrtf(cross2);
}

/*
 * Two corners in one place. At single precision, as the game runs, such a
 * triangle has no normal and is never hit.
 */
static int empty_triangle(uint32_t p, uint32_t q, uint32_t r)
{
	return !memcmp(GUEST_PTR(p), GUEST_PTR(q), 12) ||
	       !memcmp(GUEST_PTR(p), GUEST_PTR(r), 12) ||
	       !memcmp(GUEST_PTR(q), GUEST_PTR(r), 12);
}

/* The box of the ray in the model's space, placed as the game places it. */
static void local_box(Guest *g, uint32_t esp, float *lo, float *hi)
{
	Guest keep = *g;
	uint32_t pos = rd32(esp + 12), rot = rd32(esp + 16);
	uint32_t from = rd32(esp + 20), to = rd32(esp + 24);
	uint32_t m = (esp - 0x100) & ~15u; /* the matrix, below the stack */
	uint32_t sp = m - 0x20;
	int k;

	wr32(sp, 0);
	wr32(sp + 4, m);
	wr32(sp + 8, rot);
	wr32(sp + 12, pos);
	g->esp = sp;
	rt_orig_coll_place(g);
	*g = keep;

	for (k = 0; k < 3; ++k) {
		float m0 = rdf32(m + 4 * k), m1 = rdf32(m + 16 + 4 * k);
		float m2 = rdf32(m + 32 + 4 * k), m3 = rdf32(m + 48 + 4 * k);
		float s = rdf32(from) * m0 + rdf32(from + 4) * m1 +
			  rdf32(from + 8) * m2 + m3;
		float e = rdf32(to) * m0 + rdf32(to + 4) * m1 +
			  rdf32(to + 8) * m2 + m3;

		lo[k] = minf(s, e) - MARGIN;
		hi[k] = maxf(s, e) + MARGIN;
	}
}

/*
 * Writes one triangle of the copy at `out` and returns its end. A strip winds
 * every other triangle the other way, so an odd one gets an empty one first.
 */
static uint32_t keep_triangle(uint32_t out, const uint32_t *vert, int odd)
{
	uint32_t ib = out + 0x14 + 3 * STRIDE;
	int n;

	memset(GUEST_PTR(out), 0, RECORD);
	wr32(out + 0x10, 3);
	for (n = 0; n < 3; ++n)
		memcpy(GUEST_PTR(out + 0x14 + STRIDE * n), GUEST_PTR(vert[n]),
		       12);
	wr32(ib, odd ? 4 : 3);
	wr16(ib + 4, 0);
	wr16(ib + 6, odd ? 0 : 1);
	wr16(ib + 8, odd ? 1 : 2);
	wr16(ib + 10, 2);
	return ib + 12;
}

/*
 * Writes the triangles of `model` near the box as a model of one group at
 * g_copy. Returns their number, or -1 when the game should have the whole
 * model: a layout not seen here, or more triangles than the copy holds.
 */
static int build_copy(uint32_t model, const float *lo, const float *hi,
		      int single)
{
	uint32_t block = rd32(model + 4);
	uint32_t group = g_copy + 0x80, out = group + 0x20;
	int groups = (int)rd32(model + 0x44);
	unsigned int kept = 0, seen = 0;
	int i, part, t, n, k;

	if (rd32(model + 0x28) != STRIDE || groups > 4096)
		return -1;
	for (i = 0; i < groups; ++i) {
		uint32_t off = rd32(block + 0x3c + 4 * i);
		uint32_t next = block + off + 0x20;
		int parts;

		if (!off)
			continue;
		parts = (int)rd32(block + off);
		if (parts > 4096)
			return -1;
		for (part = 0; part < parts; ++part) {
			uint32_t nv = rd32(next + 0x10) & 0x0fffffffu;
			uint32_t vb = next + 0x14;
			uint32_t ib = vb + STRIDE * nv;
			int ni = (int)rd32(ib);
			uint32_t idx[3];

			next = ib + 4 + (((uint32_t)ni + 1) & ~1u) * 2;
			if (!nv)
				continue;
			if (nv > 0x10000 || ni > 0x10000)
				return -1;
			if (ni <= 2)
				continue;
			idx[1] = rd16(ib + 4);
			idx[2] = rd16(ib + 6);
			for (t = 0; t < ni - 2; ++t) {
				uint32_t vert[3];
				float v[3][3];

				idx[0] = idx[1];
				idx[1] = idx[2];
				idx[2] = rd16(ib + 8 + 2 * t);
				if (++seen > 200000)
					return -1;
				for (n = 0; n < 3; ++n)
					vert[n] = vb + STRIDE * idx[n];
				if (single &&
				    empty_triangle(vert[0], vert[1], vert[2]))
					continue;
				for (n = 0; n < 3; ++n)
					for (k = 0; k < 3; ++k)
						v[n][k] =
							rdf32(vert[n] + 4 * k);
				if (far_triangle(v, lo, hi))
					continue;
				if (kept == KEPT_MAX)
					return -1;
				out = keep_triangle(out, vert, t & 1);
				kept++;
			}
		}
	}
	wr32(g_copy + 4, g_copy + 0x40); /* the model's block */
	wr32(g_copy + 0x28, STRIDE);
	wr32(g_copy + 0x44, 1); /* one group */
	wr32(g_copy + 0x40 + 0x3c, group - (g_copy + 0x40));
	wr32(group, kept);
	return (int)kept;
}

/*
 * coll_ray: stdcall, seven arguments. The second is the model, the third and
 * fourth its position and rotation, the fifth and sixth the ray's ends. al is
 * 1 on a hit.
 */
static void coll_ray_fast(Guest *g)
{
	uint32_t esp = g->esp, model = rd32(esp + 8);
	float lo[3], hi[3];
	int kept;

	if (!g_copy)
		g_copy = gwin_alloc(COPY_SIZE);
	if (!g_copy) {
		RT_NEXT(coll_ray, coll_ray_fast, g);
		return;
	}
	local_box(g, esp, lo, hi);
	/* (bits 8 and 9 of the x87 control word: 0 is single precision) */
	kept = build_copy(model, lo, hi, !((g->fcw >> 8) & 3));
	if (kept < 0) {
		RT_NEXT(coll_ray, coll_ray_fast, g);
		return;
	}
	if (!kept) {
		rt_return(g, g->eax & 0xffffff00u, 7 * 4);
		return;
	}
	wr32(esp + 8, g_copy);
	RT_NEXT(coll_ray, coll_ray_fast, g);
	wr32(esp + 8, model); /* the caller's slot, as it was */
}

void collfast_setup(void)
{
	const char *on = getenv("FFXI_COLLISION");

	if (on && !strcmp(on, "0"))
		return;
	RT_WRAP(coll_ray, RT_ORDER_NORMAL, coll_ray_fast);
	fprintf(stderr,
		"[collision] fast ray test on (FFXI_COLLISION=0 turns it off)\n");
}

#else

void collfast_setup(void)
{
}

#endif
