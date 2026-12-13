/* fu_mapdat.h (fullui-map): the game's own area maps, for Full UI's Map page. Pure functions (no guest, no GPU): the
 * map table's entries as the client keeps them, the game's arrow formula, and a map DAT's picture decoded to RGBA.
 * tests/fullui_mapdat_test.c runs them headless.
 *
 * The map table (FFXiMain.dll 2026-09-03, 0x103832b8; 829 entries, ended by the first whose scale byte is 0), 14 bytes:
 *   +0 s16 zone   +2 s8 sub-map (floor)   +3 u8 flags   +4 u8 group (its high nibble: the key item's base)
 *   +5 s8 scale n   +6 s8 key item index   +0xa s16 offx   +0xc s16 offy
 * The arrow (0x101f8b80): k = n * 0.2; px = trunc(x * k + 0.5) - offx; py = -trunc(y * k + 0.5) - offy, on the 512 x 512
 * picture, x and y the ground plane (Ashita's X and Y; the entity's +4 and +0xc).
 *
 * A map DAT: one image chunk (type 0x20) at 0x20; its payload at 0x30: a flag byte (0xb1 8-bit with a palette,
 * 0xa1 DXT3), 8 bytes of category ("menumap ", "ex_data "...), 8 bytes "m_ZZZ_SS", a BITMAPINFOHEADER (0x28) at 0x41.
 * 0xb1: 256 BGRA at 0x69, then 512 x 512 indices bottom-up. 0xa1: "3TXD", u32 size, u32, then the DXT3 blocks at 0x75.
 * The game's alpha is 0..128 (128 opaque): doubled here. */
#ifndef FU_MAPDAT_H
#define FU_MAPDAT_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define FU_MAP_ENTRY 14
#define FU_MAP_MAX 1024
#define FU_MAP_PX 512

typedef struct FuMapEntry {
	int zone, sub, flags, group, n, ki, offx, offy;
} FuMapEntry;

static inline int fu_s16(const uint8_t *p)
{
	return (int16_t)(p[0] | p[1] << 8);
}

/* one entry from its 14 bytes; 0 when it ends the table (scale 0) or cannot be one */
static inline int fu_map_entry(const uint8_t *p, FuMapEntry *e)
{
	e->zone = fu_s16(p), e->sub = (int8_t)p[2], e->flags = p[3],
	e->group = p[4], e->n = (int8_t)p[5], e->ki = (int8_t)p[6];
	e->offx = fu_s16(p + 10), e->offy = fu_s16(p + 12);
	return e->n > 0 && e->n <= 16 && e->zone > -1024 && e->zone < 1024 &&
	       e->sub >= 0 &&
	       e->sub < 100; /* (zones below 0: the game's own placeholders) */
}

/* the entry for (zone, sub) among n parsed entries, as the game looks it up: -1 when there is none */
static inline int fu_map_find(const FuMapEntry *t, int n, int zone, int sub)
{
	for (int i = 0; i < n; ++i)
		if (t[i].zone == zone && t[i].sub == sub)
			return i;
	return -1;
}
/* how many entries (floors) a zone has */
static inline int fu_map_floors(const FuMapEntry *t, int n, int zone)
{
	int c = 0;
	for (int i = 0; i < n; ++i)
		c += t[i].zone == zone;
	return c;
}

/* the game's arrow: a ground point (x, y) on the 512 picture */
static inline void fu_map_point(const FuMapEntry *e, float x, float y, int *px,
				int *py)
{
	float k = (float)e->n * 0.2f;
	*px = (int)(x * k + 0.5f) - e->offx;
	*py = -(int)(y * k + 0.5f) - e->offy;
}
/* the same as xi.ui.map_image's linear calibration: pixel = (ox + x * sx, oy + y * sy) (the truncation's half pixel
 * aside) */
static inline void fu_map_calib(const FuMapEntry *e, float *ox, float *oy,
				float *sx, float *sy)
{
	float k = (float)e->n * 0.2f;
	*sx = k, *sy = -k, *ox = 0.5f - (float)e->offx,
	*oy = -0.5f - (float)e->offy;
}

static inline uint8_t fu_a2(unsigned a)
{
	return (uint8_t)(a >= 128 ? 255 : a * 2);
}

static inline void fu_rgb565(unsigned c, uint8_t out[3])
{
	unsigned r = (c >> 11) & 31, g = (c >> 5) & 63, b = c & 31;
	out[0] = (uint8_t)(r << 3 | r >> 2),
	out[1] = (uint8_t)(g << 2 | g >> 4),
	out[2] = (uint8_t)(b << 3 | b >> 2);
}

/* a map DAT's bytes to 512 x 512 RGBA (rgba: 512 * 512 * 4); 1 when it is the map of (zone, sub) and decoded, else
 * 0 (why, when given: a short word for the log) */
static inline int fu_mapdat_decode(const uint8_t *d, size_t n, int zone,
				   int sub, uint8_t *rgba, const char **why)
{
	const char *w = NULL;
	char want[9];
	snprintf(want, sizeof want, "m_%03d_%02d", zone, sub);
	if (!d || n < 0x75 + 0x40000)
		w = "short";
	else if ((d[0x24] & 0x7f) != 0x20)
		w = "not an image chunk";
	else if (memcmp(d + 0x39, want, 8))
		w = "another map's name";
	else if (d[0x41] != 0x28 || fu_s16(d + 0x45) != FU_MAP_PX ||
		 fu_s16(d + 0x49) != FU_MAP_PX)
		w = "not 512 x 512";
	if (!w && d[0x30] == 0xb1) {
		if (d[0x4f] != 8 || n < 0x469 + FU_MAP_PX * FU_MAP_PX)
			w = "8-bit picture cut";
		else {
			const uint8_t *pal = d + 0x69;
			const uint8_t *px = d + 0x469;
			for (int y = 0; y < FU_MAP_PX; ++y) {
				const uint8_t *s =
					px + (size_t)(FU_MAP_PX - 1 - y) *
						     FU_MAP_PX; /* bottom-up */
				uint8_t *o = rgba + (size_t)y * FU_MAP_PX * 4;
				for (int x = 0; x < FU_MAP_PX; ++x, o += 4) {
					const uint8_t *c = pal + s[x] * 4;
					o[0] = c[2], o[1] = c[1], o[2] = c[0],
					o[3] = fu_a2(c[3]);
				}
			}
		}
	} else if (!w && d[0x30] == 0xa1) {
		uint32_t size = (uint32_t)d[0x6d] | d[0x6e] << 8 |
				d[0x6f] << 16 | (uint32_t)d[0x70] << 24;
		if (memcmp(d + 0x69, "3TXD", 4) || size != 0x40000)
			w = "not DXT3";
		else {
			const uint8_t *b = d + 0x75;
			for (int by = 0; by < FU_MAP_PX / 4; ++by)
				for (int bx = 0; bx < FU_MAP_PX / 4;
				     ++bx, b += 16) {
					uint8_t col[4][4];
					unsigned c0 = b[8] | b[9] << 8,
						 c1 = b[10] | b[11] << 8;
					fu_rgb565(c0, col[0]),
						fu_rgb565(c1, col[1]);
					for (int k = 0; k < 3;
					     ++k) /* DXT3: always the four-colour block */
					{
						col[2][k] =
							(uint8_t)((2 * col[0][k] +
								   col[1][k]) /
								  3);
						col[3][k] =
							(uint8_t)((col[0][k] +
								   2 * col[1]
									  [k]) /
								  3);
					}
					uint32_t bits = (uint32_t)b[12] |
							b[13] << 8 |
							b[14] << 16 |
							(uint32_t)b[15] << 24;
					for (int j = 0; j < 4; ++j)
						for (int i = 0; i < 4; ++i) {
							int t = j * 4 + i;
							unsigned a4 =
								(b[t >> 1] >>
								 ((t & 1) *
								  4)) &
								15;
							const uint8_t *c =
								col[(bits >>
								     (2 * t)) &
								    3];
							uint8_t *o =
								rgba +
								((size_t)(by * 4 +
									  j) *
									 FU_MAP_PX +
								 (size_t)(bx * 4 +
									  i)) *
									4;
							o[0] = c[0],
							o[1] = c[1],
							o[2] = c[2],
							o[3] = fu_a2(a4 * 17);
						}
				}
		}
	} else if (!w)
		w = "unknown picture kind";
	if (why)
		*why = w;
	return w == NULL;
}

#endif
