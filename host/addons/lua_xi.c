/*
 * The native xi table: the primitives that every addon API (ours, Ashita's,
 * Windower's) is built on.
 *
 *   xi.memory   find, read_* / write_*, alloc / free, module. Addresses in
 *               and out are host addresses Lua can ffi.cast. A number
 *               below 2^32 is taken as a guest address.
 *   xi.chat     write (to the chat log), run (a line as if typed, next
 *               frame), input line, game_lines (whether text_in sees the
 *               game's own lines)
 *   xi.ui       text objects, primitives, textures, screen size, and
 *               Ashita's ImGui manager
 *   xi.packets  inject, last
 *   xi.input    binds, key state
 *   xi.addons   load, unload, reload, list
 *   xi.fs       host paths, listing, folders
 *   xi.game     the game's data (game_lua.c)
 *   xi.res      the game's resources (res_lua.c)
 *   xi.log, xi.clock, xi.time, xi.paths, xi.sjis_to_utf8 / utf8_to_sjis,
 *   xi.open_url
 */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <SDL3/SDL.h>

#include "build.h"
#include "../../runtime/portable/winapi/d3d8.h"
#include "../../runtime/portable/winapi/dsound.h"
#include "gthread.h"
#include "gwin.h"
#include "host.h"
#include "gui_lua.h"
#include "../frame.h"
#include "../modern.h"
#include "../fu_mapdat.h"
#include "../fu_offer.h" /* (typing lane) offer_item: the row and the number keys */
#include "../fu_config.h" /* (fullui-config) the game's Config */
#include "../../runtime/portable/winapi/input.h" /* (fullui-pad) a controller's face buttons and remap */
#include "../../runtime/portable/padface.h"
#include "../svc/game.h"
#include "../svc/xi.h"
#include "../svc/ipc.h"
#include "../svc/res.h"
#include "mods/mods.h" /* XI_MOD_<NAME>_OFF, for the mods' shims */
#include "plat.h"

#include "lauxlib.h"
#include "lua.h"

#if defined(_WIN32)
#include <windows.h>
#else
#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

extern int xi_game_open(lua_State *L);
extern int xi_res_open(lua_State *L);
extern void xi_ashita_open(lua_State *L);
extern void xi_windower_open(lua_State *L);
extern void xi_gui_lua_push_manager(lua_State *L);
extern void xi_d3d_ffi_open(lua_State *L);

extern uint32_t xi_text_new(void);
extern void xi_text_delete(uint32_t id);
extern int xi_text_set(uint32_t id, const char *f, double n, const char *s);
extern int xi_text_get(uint32_t id, const char *f, double *n, const char **s);
extern uint32_t xi_prim_new(void);
extern void xi_prim_delete(uint32_t id);
extern int xi_prim_set(uint32_t id, const char *f, double n);
extern int xi_prim_get(uint32_t id, const char *f, double *n);
extern uint32_t xi_gui_texture_file(const char *path, int *w, int *h);
extern uint32_t xi_gui_art(const char *name, int *w, int *h);
extern int xi_gui_set_skin(const char *set);
extern int xi_gui_pad_skins(
	int set); /* (hot-strip) gui.cpp: job pad skins on / off, -1 asks */
extern int xi_gui_pad_look(int set); /* (matte) gui.cpp: matte black pad on / off, -1 asks */
extern const char *xi_gui_skin(int *gen);
extern uint32_t xi_gui_texture_memory(const uint8_t *data, size_t n, int w,
				      int h, int bgra, int *ow, int *oh);
extern void xi_gui_texture_free(uint32_t id);
extern int xi_gui_texture_size(uint32_t id, int *w, int *h);

static Addon *addon_of(lua_State *L)
{
	lua_getfield(L, LUA_REGISTRYINDEX, "xi.addon");
	Addon *a = (Addon *)lua_touserdata(L, -1);
	lua_pop(L, 1);
	return a;
}

/* --- addresses ------------------------------------------------------------ */

static uint32_t arg_addr(lua_State *L, int i)
{
	if (lua_type(L, i) == 10 /* LUA_TCDATA: an ffi pointer */) {
		/*
		 * lua_topointer gives where the cdata's value is stored. That
		 * value is the pointer.
		 */
		const void *p = *(void *const *)lua_topointer(L, i);
		return xi_guest_addr((double)(uintptr_t)p, NULL);
	}
	int ok;
	uint32_t a = xi_guest_addr(luaL_checknumber(L, i), &ok);
	return ok ? a : 0;
}

static void push_addr(lua_State *L, uint32_t guest)
{
	lua_pushnumber(L, xi_host_addr(guest));
}

/*
 * Writes into FFXiMain's code change nothing alone, because the recompiled C is
 * what runs. Each write is reported as a code patch (patch.c), which a
 * translated variant may stand in for. A write over the game's frame-rate
 * divisor belongs to host64 (xi_fps_write). Called before the bytes are
 * written.
 */
static void code_write(lua_State *L, uint32_t a, const void *src, uint32_t n)
{
	Addon *ad = addon_of(L);

	xi_code_patch(ad ? ad->name : "?", a, (const uint8_t *)src, n);
	xi_fps_write(a, (const uint8_t *)src, n);
}

/* --- xi.memory ------------------------------------------------------------ */

static int m_find(lua_State *L)
{
	/* find(module_or_address, size, pattern, offset, count) */
	uint32_t start = 0, size = 0;
	if (lua_type(L, 1) == LUA_TSTRING) {
		const char *mod = lua_tostring(L, 1);
		if (!strcasecmp(mod, "FFXiMain.dll") ||
		    !strcasecmp(mod, "FFXiMain"))
			xi_image(
				&start, &size, NULL,
				NULL); /* the whole image, as Ashita's module size is */
		else if (!strcasecmp(mod, "FFXi.dll"))
			start = 0x0F000000u, size = 0x100000u;
		else {
			lua_pushnumber(L, 0);
			return 1;
		}
		if (lua_isnumber(L, 2) && lua_tonumber(L, 2) > 0)
			size = (uint32_t)lua_tonumber(L, 2);
	} else if (lua_isnumber(L, 1) && lua_tonumber(L, 1) == 0 &&
		   lua_tonumber(L, 2) == 0)
		xi_image(
			&start, &size, NULL,
			NULL); /* Ashita's find(0, 0, ...): FFXiMain, the whole image */
	else {
		start = arg_addr(L, 1);
		size = (uint32_t)luaL_checknumber(L, 2);
	}
	const char *pattern = luaL_checkstring(L, 3);
	int32_t offset = (int32_t)luaL_optnumber(L, 4, 0);
	uint32_t count = (uint32_t)luaL_optnumber(L, 5, 0);
	uint32_t a = xi_find_pattern(start, size, pattern, offset, count);
	push_addr(L, a);
	return 1;
}

#define READ(name, T, rd)                               \
	static int m_read_##name(lua_State *L)          \
	{                                               \
		uint32_t a = arg_addr(L, 1);            \
		if (!xi_mapped(a, sizeof(T)))           \
			return lua_pushnumber(L, 0), 1; \
		T v;                                    \
		memcpy(&v, GUEST_PTR(a), sizeof v);     \
		lua_pushnumber(L, (lua_Number)v);       \
		return 1;                               \
	}
READ(int8, int8_t, rd8)
READ(uint8, uint8_t, rd8)
READ(int16, int16_t, rd16)
READ(uint16, uint16_t, rd16)
READ(int32, int32_t, rd32)
READ(uint32, uint32_t, rd32)
READ(int64, int64_t, rd64)
READ(uint64, uint64_t, rd64)
READ(float, float, rdf32)
READ(double, double, rdf64)

#define WRITE(name, T)                                   \
	static int m_write_##name(lua_State *L)          \
	{                                                \
		uint32_t a = arg_addr(L, 1);             \
		T v = (T)luaL_checknumber(L, 2);         \
		if (!xi_mapped(a, sizeof(T)))            \
			return lua_pushboolean(L, 0), 1; \
		code_write(L, a, &v, sizeof(T));         \
		memcpy(GUEST_PTR(a), &v, sizeof v);      \
		lua_pushboolean(L, 1);                   \
		return 1;                                \
	}
WRITE(int8, int8_t)
WRITE(uint8, uint8_t)
WRITE(int16, int16_t)
WRITE(uint16, uint16_t)
WRITE(int32, int32_t)
WRITE(uint32, uint32_t)
WRITE(int64, int64_t)
WRITE(uint64, uint64_t)
WRITE(float, float)
WRITE(double, double)

static int m_read_string(lua_State *L)
{
	uint32_t a = arg_addr(L, 1);
	uint32_t max = (uint32_t)luaL_optnumber(L, 2, 0x10000);
	luaL_Buffer b;
	luaL_buffinit(L, &b);
	for (uint32_t i = 0; i < max && xi_mapped(a + i, 1); ++i) {
		char c = (char)rd8(a + i);
		if (!c && !lua_toboolean(L, 3))
			break;
		luaL_addchar(&b, c);
	}
	luaL_pushresult(&b);
	return 1;
}

static int m_write_string(lua_State *L)
{
	uint32_t a = arg_addr(L, 1);
	size_t n;
	const char *s = luaL_checklstring(L, 2, &n);
	int terminate = lua_isnoneornil(L, 3) || lua_toboolean(L, 3);
	if (!xi_mapped(a, (uint32_t)n + (terminate ? 1 : 0)))
		return lua_pushboolean(L, 0), 1;
	code_write(L, a, s,
		   (uint32_t)n +
			   (terminate ? 1 :
					0)); /* a Lua string ends in its NUL */
	memcpy(GUEST_PTR(a), s, n);
	if (terminate)
		wr8(a + (uint32_t)n, 0);
	lua_pushboolean(L, 1);
	return 1;
}

/* read_array(address, count) -> table of bytes (1-based) */
static int m_read_array(lua_State *L)
{
	uint32_t a = arg_addr(L, 1);
	uint32_t n = (uint32_t)luaL_checknumber(L, 2);
	lua_createtable(L, (int)n, 0);
	for (uint32_t i = 0; i < n; ++i) {
		lua_pushnumber(L, xi_mapped(a + i, 1) ? rd8(a + i) : 0);
		lua_rawseti(L, -2, (int)i + 1);
	}
	return 1;
}

/* write_array(address, table_of_bytes | string) */
static int m_write_array(lua_State *L)
{
	uint32_t a = arg_addr(L, 1);
	if (lua_type(L, 2) == LUA_TSTRING) {
		size_t n;
		const char *s = lua_tolstring(L, 2, &n);
		if (!xi_mapped(a, (uint32_t)n))
			return lua_pushboolean(L, 0), 1;
		code_write(L, a, s, (uint32_t)n);
		memcpy(GUEST_PTR(a), s, n);
		return lua_pushboolean(L, 1), 1;
	}
	luaL_checktype(L, 2, LUA_TTABLE);
	uint32_t n = (uint32_t)lua_objlen(L, 2);
	if (!xi_mapped(a, n))
		return lua_pushboolean(L, 0), 1;
	uint8_t *bytes = (uint8_t *)malloc(n ? n : 1);
	for (uint32_t i = 0; i < n; ++i) {
		lua_rawgeti(L, 2, (int)i + 1);
		bytes[i] = (uint8_t)lua_tonumber(L, -1);
		lua_pop(L, 1);
	}
	code_write(L, a, bytes, n);
	memcpy(GUEST_PTR(a), bytes, n);
	free(bytes);
	return lua_pushboolean(L, 1), 1;
}

/* read_bytes(address, n) -> string */
static int m_read_bytes(lua_State *L)
{
	uint32_t a = arg_addr(L, 1);
	uint32_t n = (uint32_t)luaL_checknumber(L, 2);
	if (!xi_mapped(a, n))
		return lua_pushnil(L), 1;
	lua_pushlstring(L, (const char *)GUEST_PTR(a), n);
	return 1;
}

static int m_alloc(lua_State *L)
{
	uint32_t n = (uint32_t)luaL_checknumber(L, 1);
	uint32_t a = gheap_alloc(n ? n : 1, 1);
	push_addr(L, a);
	return 1;
}

static int m_free(lua_State *L)
{
	uint32_t a = arg_addr(L, 1);
	if (a && gheap_size(a) != ~0u)
		gheap_free(a);
	return 0;
}

/*
 * protect/unprotect: guest memory is always writable. Return 0x40 as the old
 * protection, as Windows would.
 */
static int m_protect(lua_State *L)
{
	lua_pushboolean(L, 1);
	lua_pushnumber(L, 0x40);
	return 2;
}

static int m_module(lua_State *L)
{
	const char *name = luaL_checkstring(L, 1);
	uint32_t base = 0, size = 0;
	if (!strcasecmp(name, "FFXiMain.dll") || !strcasecmp(name, "FFXiMain"))
		xi_image(&base, &size, NULL, NULL);
	else if (!strcasecmp(name, "FFXi.dll"))
		base = 0x0F000000u, size = 0x100000u;
	if (!base)
		return lua_pushnumber(L, 0), lua_pushnumber(L, 0), 2;
	push_addr(L, base);
	lua_pushnumber(L, size);
	return 2;
}

/*
 * call(fn, conv, sig, ...): call one of the game's recompiled functions from
 * Lua, as an ffi.cast of its address to a function pointer would on Windows.
 * xi.lua builds the calls from the addons' typedefs.
 *
 * conv: 'c' cdecl, 's' stdcall, 't' thiscall (first argument in ecx), 'f'
 * fastcall (first two in ecx and edx).
 *
 * sig: the result's kind, then ':', then each argument's kind. Argument kinds:
 * 'i' 32 bits (numbers, booleans, host or guest addresses, cdata; strings are
 * copied into guest memory for the call), 'f' float, 'd' double. Result kinds
 * add 'v' void, 'u' unsigned, 'b' bool, 'c'/'C' 8-bit, 'h'/'H' 16-bit, 'l'
 * 64-bit, 'p' a pointer (the host address), 'F' float/double.
 */
static int m_call(lua_State *L)
{
	uint32_t fn = arg_addr(L, 1);
	const char *conv = luaL_checkstring(L, 2);
	const char *sig = luaL_checkstring(L, 3);
	char ret = sig[0];
	const char *kinds = strchr(sig, ':') ? strchr(sig, ':') + 1 : "";
	uint32_t words[32], temps[16];
	unsigned nw = 0, nt = 0;
	int nargs = lua_gettop(L) - 3;
	for (int i = 0; i < nargs && nw < 30; ++i) {
		int at = 4 + i;
		char k = kinds[i] ? kinds[i] : 'i';
		if (k == 'f' || k == 'd') {
			double d = lua_tonumber(L, at);
			if (k == 'f') {
				float f = (float)d;
				memcpy(&words[nw++], &f, 4);
			} else {
				uint64_t u;
				memcpy(&u, &d, 8);
				words[nw++] = (uint32_t)u,
				words[nw++] = (uint32_t)(u >> 32);
			}
			continue;
		}
		switch (lua_type(L, at)) {
		case LUA_TBOOLEAN:
			words[nw++] = (uint32_t)lua_toboolean(L, at);
			break;
		case LUA_TSTRING: {
			size_t n;
			const char *str = lua_tolstring(L, at, &n);
			uint32_t g = gheap_alloc((uint32_t)n + 1, 1);
			if (g)
				memcpy(GUEST_PTR(g), str, n);
			if (nt < 16)
				temps[nt++] = g;
			words[nw++] = g;
			break;
		}
		case LUA_TNUMBER: {
			double v = lua_tonumber(L, at);
			int ok;
			uint32_t g = xi_guest_addr(v, &ok);
			words[nw++] =
				ok ? g :
				     (uint32_t)(int64_t)
						v; /* a host address in the window: its guest address */
			break;
		}
		case LUA_TNIL:
		case LUA_TNONE:
			words[nw++] = 0;
			break;
		default:
			words[nw++] = arg_addr(L, at);
			break; /* cdata pointers */
		}
	}
	int regs = conv[0] == 't' ? 1 : conv[0] == 'f' ? 2 : 0;
	uint32_t ecx = 0, edx = 0;
	unsigned skip = 0;
	if (regs >= 1 && nw > 0)
		ecx = words[0], skip = 1;
	if (regs >= 2 && nw > 1)
		edx = words[1], skip = 2;
	uint32_t hi = 0;
	double st0 = 0;
	uint32_t eax = guest_call_full(fn, regs, ecx, edx, nw - skip,
				       words + skip, &hi, &st0);
	for (unsigned i = 0; i < nt; ++i)
		if (temps[i])
			gheap_free(temps[i]);
	switch (ret) {
	case 'v':
		return 0;
	case 'b':
		lua_pushboolean(L, (eax & 0xFF) != 0);
		return 1;
	case 'c':
		lua_pushnumber(L, (int8_t)eax);
		return 1;
	case 'C':
		lua_pushnumber(L, (uint8_t)eax);
		return 1;
	case 'h':
		lua_pushnumber(L, (int16_t)eax);
		return 1;
	case 'H':
		lua_pushnumber(L, (uint16_t)eax);
		return 1;
	case 'u':
		lua_pushnumber(L, eax);
		return 1;
	case 'l':
		lua_pushnumber(L, (double)(int64_t)((uint64_t)hi << 32 | eax));
		return 1;
	case 'p':
		push_addr(L, eax);
		return 1;
	case 'F':
		lua_pushnumber(L, st0);
		return 1;
	default:
		lua_pushnumber(L, (int32_t)eax);
		return 1;
	}
}

static int m_guest(lua_State *L)
{
	lua_pushnumber(L, arg_addr(L, 1));
	return 1;
}

static int m_host(lua_State *L)
{
	push_addr(L, (uint32_t)luaL_checknumber(L, 1));
	return 1;
}

static int m_base(lua_State *L)
{
	lua_pushnumber(L, (lua_Number)(uintptr_t)rt_guest_base);
	return 1;
}

static const luaL_Reg MEMORY[] = {
	{ "find", m_find },
	{ "read_int8", m_read_int8 },
	{ "read_uint8", m_read_uint8 },
	{ "read_int16", m_read_int16 },
	{ "read_uint16", m_read_uint16 },
	{ "read_int32", m_read_int32 },
	{ "read_uint32", m_read_uint32 },
	{ "read_int64", m_read_int64 },
	{ "read_uint64", m_read_uint64 },
	{ "read_float", m_read_float },
	{ "read_double", m_read_double },
	{ "read_string", m_read_string },
	{ "read_array", m_read_array },
	{ "read_bytes", m_read_bytes },
	{ "write_int8", m_write_int8 },
	{ "write_uint8", m_write_uint8 },
	{ "write_int16", m_write_int16 },
	{ "write_uint16", m_write_uint16 },
	{ "write_int32", m_write_int32 },
	{ "write_uint32", m_write_uint32 },
	{ "write_int64", m_write_int64 },
	{ "write_uint64", m_write_uint64 },
	{ "write_float", m_write_float },
	{ "write_double", m_write_double },
	{ "write_string", m_write_string },
	{ "write_array", m_write_array },
	{ "alloc", m_alloc },
	{ "free", m_free },
	{ "protect", m_protect },
	{ "unprotect", m_protect },
	{ "module", m_module },
	{ "guest", m_guest },
	{ "host", m_host },
	{ "base", m_base },
	{ "call", m_call },
	{ NULL, NULL },
};

/* --- xi.chat -------------------------------------------------------------- */

static int c_write(lua_State *L)
{
	/* write(text, mode) */
	const char *s = luaL_checkstring(L, 1);
	int mode = (int)luaL_optnumber(L, 2, 1);
	xi_chat_write(mode, s);
	return 0;
}

static int c_run(lua_State *L)
{
	const char *s = luaL_checkstring(L, 1);
	int mode = (int)luaL_optnumber(L, 2, 1);
	xi_chat_queue(mode, s);
	return 0;
}

static int c_input(lua_State *L)
{
	char buf[512];
	xi_chat_input(buf, sizeof buf);
	lua_pushstring(L, buf);
	lua_pushboolean(L, xi_chat_input_open());
	return 2;
}

static int c_set_input(lua_State *L)
{
	xi_chat_set_input(luaL_checkstring(L, 1));
	return 0;
}

static int c_exec(lua_State *L)
{
	lua_pushboolean(L, xi_exec_script(luaL_checkstring(L, 1),
					  (int)luaL_optnumber(L, 2, -1)));
	return 1;
}

static int c_alias(lua_State *L)
{
	xi_alias_set(luaL_checkstring(L, 1), luaL_optstring(L, 2, NULL));
	return 0;
}

static int c_game_lines(lua_State *L)
{
	lua_pushboolean(L, xi_chat_game_lines());
	return 1;
}

static const luaL_Reg CHAT[] = {
	{ "write", c_write },
	{ "run", c_run },
	{ "input", c_input },
	{ "set_input", c_set_input },
	{ "exec", c_exec },
	{ "alias", c_alias },
	{ "game_lines", c_game_lines },
	{ NULL, NULL },
};

/* --- xi.ui ---------------------------------------------------------------- */

static int u_text_new(lua_State *L)
{
	lua_pushnumber(L, xi_text_new());
	return 1;
}
static int u_text_delete(lua_State *L)
{
	xi_text_delete((uint32_t)luaL_checknumber(L, 1));
	return 0;
}
static int u_text_set(lua_State *L)
{
	uint32_t id = (uint32_t)luaL_checknumber(L, 1);
	const char *f = luaL_checkstring(L, 2);
	int ok = lua_type(L, 3) == LUA_TSTRING ?
			 xi_text_set(id, f, 0, lua_tostring(L, 3)) :
			 xi_text_set(id, f,
				     lua_isboolean(L, 3) ? lua_toboolean(L, 3) :
							   lua_tonumber(L, 3),
				     NULL);
	lua_pushboolean(L, ok);
	return 1;
}
static int u_text_get(lua_State *L)
{
	double n = 0;
	const char *s = NULL;
	if (!xi_text_get((uint32_t)luaL_checknumber(L, 1),
			 luaL_checkstring(L, 2), &n, &s))
		return lua_pushnil(L), 1;
	if (s)
		lua_pushstring(L, s);
	else
		lua_pushnumber(L, n);
	return 1;
}
static int u_prim_new(lua_State *L)
{
	lua_pushnumber(L, xi_prim_new());
	return 1;
}
static int u_prim_delete(lua_State *L)
{
	xi_prim_delete((uint32_t)luaL_checknumber(L, 1));
	return 0;
}
static int u_prim_set(lua_State *L)
{
	lua_pushboolean(L,
			xi_prim_set((uint32_t)luaL_checknumber(L, 1),
				    luaL_checkstring(L, 2),
				    lua_isboolean(L, 3) ? lua_toboolean(L, 3) :
							  lua_tonumber(L, 3)));
	return 1;
}
static int u_prim_get(lua_State *L)
{
	double n = 0;
	if (!xi_prim_get((uint32_t)luaL_checknumber(L, 1),
			 luaL_checkstring(L, 2), &n))
		return lua_pushnil(L), 1;
	lua_pushnumber(L, n);
	return 1;
}
static int u_texture_file(lua_State *L)
{
	int w = 0, h = 0;
	uint32_t id = xi_gui_texture_file(luaL_checkstring(L, 1), &w, &h);
	if (!id)
		return lua_pushnil(L), 1;
	lua_pushnumber(L, id);
	lua_pushnumber(L, w);
	lua_pushnumber(L, h);
	return 3;
}
static int u_texture_memory(lua_State *L)
{
	/*
	 * texture_memory(bytes[, width, height, bgra]): from a file's bytes, or
	 * from raw 32-bit pixels.
	 */
	size_t n;
	const char *s = luaL_checklstring(L, 1, &n);
	int w = (int)luaL_optnumber(L, 2, 0), h = (int)luaL_optnumber(L, 3, 0),
	    ow = 0, oh = 0;
	uint32_t id = xi_gui_texture_memory((const uint8_t *)s, n, w, h,
					    lua_toboolean(L, 4), &ow, &oh);
	if (!id)
		return lua_pushnil(L), 1;
	lua_pushnumber(L, id);
	lua_pushnumber(L, ow);
	lua_pushnumber(L, oh);
	return 3;
}
static int u_texture_free(lua_State *L)
{
	xi_gui_texture_free((uint32_t)luaL_checknumber(L, 1));
	return 0;
}
static int u_texture_size(lua_State *L)
{
	int w, h;
	if (!xi_gui_texture_size((uint32_t)luaL_checknumber(L, 1), &w, &h))
		return 0;
	lua_pushnumber(L, w);
	lua_pushnumber(L, h);
	return 2;
}
static int u_screen(lua_State *L)
{
	uint32_t w = 0, h = 0;
	xi_ui_size(&w, &h);
	lua_pushnumber(L, w);
	lua_pushnumber(L, h);
	return 2;
}
/*
 * capture(path): write the next frame to a file (d3d8_capture).
 * capture_result() -> serial, ok, w, h, format.
 */
static int u_capture(lua_State *L)
{
	d3d8_capture(luaL_checkstring(L, 1));
	return 0;
}
static int u_capture_result(lua_State *L)
{
	uint32_t w, h, f;
	int ok;
	lua_pushnumber(L, d3d8_capture_result(&w, &h, &f, &ok));
	lua_pushboolean(L, ok);
	lua_pushnumber(L, w);
	lua_pushnumber(L, h);
	lua_pushnumber(L, f);
	return 5;
}
static int u_wants(lua_State *L)
{
	lua_pushboolean(L, xi_gui_wants_mouse());
	lua_pushboolean(L, xi_gui_wants_keyboard());
	return 2;
}
static int u_in_frame(lua_State *L)
{
	lua_pushboolean(L, xi_gui_in_frame());
	return 1;
}
static int u_imgui(lua_State *L)
{
	xi_gui_lua_push_manager(L);
	return 1;
}

/* Full UI, phase 0 (FFXI_FULLUI; modern.c): xi.ui.fullui() its mode (0 off); xi.ui.windows() the game's
 * open windows { name, x0, y0, x1, y1, front }; xi.ui.tap(x, y) in the menus' pixels: the item under it
 * in the window in front gets the cursor and Enter (the item, or 0); xi.ui.hide_party() the party list
 * out of sight until 2 s after the last call. With Full UI off: 0, {}, 0, nothing. */
/* xi.ui.fullui_talk() -> who, say: the newest NPC line Full UI keeps for its talk window (nil none) */
/* xi.ui.type(): the chat line and the keyboard (as the pad's Type); xi.ui.menu_open(name): a game menu
 * by its layout's short name ('equip'). Full UI on only. */
/* (r17f3, host ask 3) What the server sent the game, kept by the host from the incoming packets themselves (hooks.c's
 * tap, before any addon sees them; from login, so an addon reload loses nothing). No game memory is read and nothing
 * is sent. The packet tap's thread writes, the game's thread reads: a spin lock.
 *   0x056 the quest / mission log, one packet per port (u16 at 0x24): its 32 data bytes (0x04..0x23)
 *   0x113 / 0x118 the replies to the game's Currencies / Currencies 2 windows: the whole packet, header included
 *   0x00A a zone-in: Full UI's window holds released (modern_fullui_hold_zone)
 *   (12-11e, Records of Eminence) 0x110 / 0x111 / 0x112: the last 0x110 and 0x111 whole, and the last XD_ROE_N 0x112
 *   whole (the completion bits come as several packets; the Lua side reads which part each is). Kept raw: their
 *   layout on this build is unverified, the Lua side decodes and checks it */
enum { XD_NPORT = 64, XD_CUR_MAX = 0x200 };
static SDL_SpinLock g_xd_lock;
static struct {
	uint16_t port;
	uint8_t have, data[32];
} g_xd_port[XD_NPORT];
static uint8_t g_xd_cur[2][XD_CUR_MAX];
static size_t g_xd_cur_n[2];
enum { XD_ROE_N = 8 };
static uint8_t g_xd_roe1[2][XD_CUR_MAX]; /* [0] 0x110, [1] 0x111 */
static size_t g_xd_roe1_n[2];
static uint8_t g_xd_roe2[XD_ROE_N][XD_CUR_MAX]; /* 0x112, a ring */
static size_t g_xd_roe2_n[XD_ROE_N];
static unsigned g_xd_roe2_at;
void xi_data_packet_in(const uint8_t *p, size_t n)
{
	if (n < 4)
		return;
	int id = (p[0] | p[1] << 8) & 0x1FF;
	if (id == 0x00A)
		modern_fullui_hold_zone();
	else if (id == 0x056 && n >= 0x26) {
		uint16_t port = (uint16_t)(p[0x24] | p[0x25] << 8);
		SDL_LockSpinlock(&g_xd_lock);
		int at = -1;
		for (int i = 0; i < XD_NPORT && at < 0; ++i)
			if (!g_xd_port[i].have || g_xd_port[i].port == port)
				at = i;
		if (at >= 0)
			g_xd_port[at].port = port, g_xd_port[at].have = 1,
			memcpy(g_xd_port[at].data, p + 4, 32);
		SDL_UnlockSpinlock(&g_xd_lock);
	} else if (id == 0x110 || id == 0x111) {
		int k = id == 0x110 ? 0 : 1;
		size_t m = n < XD_CUR_MAX ? n : XD_CUR_MAX;
		SDL_LockSpinlock(&g_xd_lock);
		memcpy(g_xd_roe1[k], p, m), g_xd_roe1_n[k] = m;
		SDL_UnlockSpinlock(&g_xd_lock);
	} else if (id == 0x112) {
		size_t m = n < XD_CUR_MAX ? n : XD_CUR_MAX;
		SDL_LockSpinlock(&g_xd_lock);
		unsigned k = g_xd_roe2_at++ % XD_ROE_N;
		memcpy(g_xd_roe2[k], p, m), g_xd_roe2_n[k] = m;
		SDL_UnlockSpinlock(&g_xd_lock);
	} else if (id == 0x113 || id == 0x118) {
		int k = id == 0x113 ? 0 : 1;
		size_t m = n < XD_CUR_MAX ? n : XD_CUR_MAX;
		SDL_LockSpinlock(&g_xd_lock);
		memcpy(g_xd_cur[k], p, m), g_xd_cur_n[k] = m;
		SDL_UnlockSpinlock(&g_xd_lock);
	}
}
/* quest_log(port) -> the 32 data bytes of the last 0x056 for that port (a string), or nil: none since login */
static int g_quest_log(lua_State *L)
{
	int port = (int)luaL_checkinteger(L, 1);
	uint8_t d[32];
	int have = 0;
	SDL_LockSpinlock(&g_xd_lock);
	for (int i = 0; i < XD_NPORT && g_xd_port[i].have; ++i)
		if (g_xd_port[i].port == (uint16_t)port)
			memcpy(d, g_xd_port[i].data, 32), have = 1;
	SDL_UnlockSpinlock(&g_xd_lock);
	if (!have)
		return 0;
	lua_pushlstring(L, (const char *)d, 32);
	return 1;
}
/* currencies(page) -> page 1: the last 0x113, page 2: the last 0x118, the whole packet (a string), or nil: the game's
 * window for that page not opened since login (the server sends it only then) */
static int g_currencies(lua_State *L)
{
	int page = (int)luaL_checkinteger(L, 1);
	if (page != 1 && page != 2)
		return 0;
	uint8_t d[XD_CUR_MAX];
	size_t m;
	SDL_LockSpinlock(&g_xd_lock);
	m = g_xd_cur_n[page - 1];
	memcpy(d, g_xd_cur[page - 1], m);
	SDL_UnlockSpinlock(&g_xd_lock);
	if (!m)
		return 0;
	lua_pushlstring(L, (const char *)d, m);
	return 1;
}
/* (12-11e) roe(id) -> id 0x110 or 0x111: the last such packet whole (a string), or nil: none since login; id 0x112: a
 * list of the last few 0x112 packets whole, oldest first (empty: none since login). Read only */
static int g_roe(lua_State *L)
{
	int id = (int)luaL_checkinteger(L, 1);
	static uint8_t d[XD_ROE_N][XD_CUR_MAX];
	size_t m[XD_ROE_N];
	if (id == 0x110 || id == 0x111) {
		int k = id == 0x110 ? 0 : 1;
		SDL_LockSpinlock(&g_xd_lock);
		m[0] = g_xd_roe1_n[k];
		memcpy(d[0], g_xd_roe1[k], m[0]);
		SDL_UnlockSpinlock(&g_xd_lock);
		if (!m[0])
			return 0;
		lua_pushlstring(L, (const char *)d[0], m[0]);
		return 1;
	}
	if (id != 0x112)
		return 0;
	unsigned at;
	SDL_LockSpinlock(&g_xd_lock);
	at = g_xd_roe2_at;
	for (int i = 0; i < XD_ROE_N; ++i)
		m[i] = g_xd_roe2_n[i], memcpy(d[i], g_xd_roe2[i], m[i]);
	SDL_UnlockSpinlock(&g_xd_lock);
	lua_newtable(L);
	int j = 0;
	for (unsigned i = 0; i < XD_ROE_N; ++i) {
		unsigned k = (at + i) % XD_ROE_N; /* oldest first */
		if (m[k])
			lua_pushlstring(L, (const char *)d[k], m[k]),
				lua_rawseti(L, -2, ++j);
	}
	return 1;
}
/* (r17f2) game_draws(name): the window in front named so is left to the game (drawn where it is, its own input, no
 * sheet); "" clears. Asked each frame it applies (a new window in front clears it) */
static int u_game_draws(lua_State *L)
{
	modern_fullui_pass(luaL_optstring(L, 1, ""));
	return 0;
}
/* (r17o) menu_card(name): Full UI's menu rule (xi_ui_menugate) allows its card for this NPC event menu; "" clears. Any
 * other NPC event menu is the game's own window. Asked each frame it applies (a new window in front clears it) */
static int u_menu_card(lua_State *L)
{
	modern_fullui_menu_card(luaL_optstring(L, 1, ""));
	return 0;
}
static int g_drive_on; /* (r17h) the menu driver's master switch (xi.ui.drive) */
/* (r17f3, host ask 1) hold(name, seconds) -> true, or false and why (modern_fullui_hold) */
static int u_hold(lua_State *L)
{
	/* (r17g, after the Drop crash) refused from Lua in this build: nothing of Full UI's may keep a game window open and
     * unseen. A release (seconds 0) is still taken */
	const char *name = luaL_checkstring(L, 1);
	double secs = luaL_optnumber(L, 2, 0.0);
	xi_addon_note_call("xi.ui.hold");
	/* (fullui-driver) taken again: the crash was the cold open, never the hold. The menu driver holds only windows
     * the game opened itself through its own menus (xi.ui.pad, row taps), FU_HOLD_MAX_S at most, every one given back */
	/* (r17h) a hold only while the menu driver is switched on (/fullui drive on: xi.ui.drive(true)); off, as map2: refused */
	const char *why = secs > 0.0 && !g_drive_on ?
				  "the menu driver is off (/fullui drive on)" :
				  modern_fullui_hold(name, secs);
	lua_pushboolean(L, why == NULL);
	if (!why)
		return 1;
	lua_pushstring(L, why);
	return 2;
}
static int
u_type(lua_State *
	       L) /* type([prefix]): (r17f1c) the compose bar opens with the prefix ("/t name ") */
{
	modern_fullui_type_text(lua_isstring(L, 1) ? lua_tostring(L, 1) : "");
	modern_fullui_type();
	return 0;
}
/* (r17g) compose_purpose('chat' | 'field'): what the next Send of the compose bar is for (a field's text never goes to the
 * command queue); compose_take() -> the field's text after its Send, once, else nil */
/* (r17g) row_tap(short_name, item, cursor_only) -> true when asked (the window named is in front): a game window shown as
 * it is, tapped on a row; menu_map() -> { x0, y0, x1, y1 (fractions of the picture), u0, v0, u1, v1 (of the menus' layer),
 * mw, mh (its pixels: xi.ui.items' rects), seen } */
static int u_row_tap(lua_State *L)
{
	xi_addon_note_call("xi.ui.row_tap");
	lua_pushboolean(L, modern_fullui_row_tap(luaL_checkstring(L, 1),
						 (int)luaL_checkinteger(L, 2),
						 lua_toboolean(L, 3)));
	return 1;
}
static int u_menu_map(lua_State *L)
{
	float m[8];
	int mw = 0, mh = 0, seen = modern_fullui_menu_map(m, &mw, &mh);
	static const char *K[8] = { "x0", "y0", "x1", "y1",
				    "u0", "v0", "u1", "v1" };
	lua_newtable(L);
	for (int i = 0; i < 8; ++i)
		lua_pushnumber(L, m[i]), lua_setfield(L, -2, K[i]);
	lua_pushinteger(L, mw), lua_setfield(L, -2, "mw");
	lua_pushinteger(L, mh), lua_setfield(L, -2, "mh");
	lua_pushboolean(L, seen), lua_setfield(L, -2, "seen");
	return 1;
}
/* (typing lane) compose_purpose(p [, label [, placeholder]]) -> true: p 'chat' | 'field' (a search of Full UI's own) |
 * 'entry' (a game window's text field: line mode, host64.c); label / placeholder dress iOS's bar for the field ("Name",
 * "Who to send it to"). An unknown purpose is a field (never the command queue). Returns true so Lua can tell this
 * host from one that knows only chat / field (no return). */
static int u_compose_purpose(lua_State *L)
{
	const char *p = luaL_optstring(L, 1, "chat");
	int pu = !strcmp(p, "chat") ? 0 : !strcmp(p, "entry") ? 2 : 1;
	modern_fullui_compose_purpose_set(pu);
	modern_fullui_compose_look_set(pu ? luaL_optstring(L, 2, "") : "",
				       pu ? luaL_optstring(L, 3, "") : "");
	lua_pushboolean(L, 1);
	return 1;
}
/* (typing lane) offer_item(which, container, index, count, slot [, dry]) -> true | false, why. which 'trade' (the open
 * player trade) or 'post' (the delivery box's send side, in front); container 0 (the game takes items for these only
 * from the inventory); slot the home window's empty slot item (1..8: the trade's / send box's own slot + 1). Started,
 * it runs over the next frames through the game's own windows (fu_offer.h); offer_state() follows it. dry: nothing
 * done, true and the plan ("row 12, Up x4") instead. Never a packet. */
static int u_offer_item(lua_State *L)
{
	const char *w = luaL_checkstring(L, 1);
	int which = !strcmp(w, "trade") ? 1 : !strcmp(w, "post") ? 2 : 0;
	int container = (int)luaL_checkinteger(L, 2),
	    index = (int)luaL_checkinteger(L, 3),
	    count = (int)luaL_checkinteger(L, 4);
	int slot = (int)luaL_optinteger(L, 5, 0), dry = lua_toboolean(L, 6);
	xi_addon_note_call("xi.ui.offer_item");
	const char *why = NULL;
	unsigned short ids[81];
	int held = 0, flags = 0;
	memset(ids, 0, sizeof ids);
	if (!which)
		why = "which: 'trade' or 'post'";
	else if (container != 0)
		why = "only from the inventory (the game takes nothing else here)";
	else if (index < 1 || index > 80)
		why = "the bag slot: 1 to 80";
	else {
		for (int i = 1; i <= 80 && !why; ++i) {
			uint32_t it = xi_game_container_item(0, (uint32_t)i);
			if (!it || !xi_mapped(it, 12))
				why = "the inventory could not be read";
			else {
				uint32_t cf[2];
				memcpy(&ids[i], GUEST_PTR(it), 2);
				if (i == index)
					memcpy(cf, GUEST_PTR(it + 4), 8),
						held = (int)cf[0],
						flags = (int)cf[1];
			}
		}
		if (!why && !ids[index])
			why = "nothing in that bag slot";
		else if (!why && flags)
			why = "in use: worn, in your bazaar or the linkshell";
		else if (!why && (count < 1 || count > held))
			why = "more than the slot holds";
	}
	int row = why ? -1 : fu_offer_row(ids, index);
	if (!why && dry) {
		int key = 0, n = fu_offer_qty_keys(count, held, &key);
		char plan[96];
		snprintf(plan, sizeof plan, "%s slot %d, row %d, %s",
			 which == 1 ? "trade" : "post", slot, row,
			 !n		    ? "no number keys" :
			 key == FU_DIK_DOWN ? "Down x1 (all)" :
					      "Up");
		if (n && key == FU_DIK_UP)
			snprintf(plan + strlen(plan),
				 sizeof plan - strlen(plan), " x%d", n);
		lua_pushboolean(L, 1);
		lua_pushstring(L, plan);
		return 2;
	}
	if (!why)
		why = modern_fullui_offer(which, slot, row, count, held);
	lua_pushboolean(L, why == NULL);
	if (!why)
		return 1;
	lua_pushstring(L, why);
	return 2;
}
/* offer_state() -> stage ('idle', 'pick', 'list', 'walk', 'after', 'qty', 'back', 'done', 'fail'), note (a failure's
 * reason; done: 'in' (in the window) or 'name' (the game's line open for the recipient)) */
static int u_offer_state(lua_State *L)
{
	char note[128];
	int st = modern_fullui_offer_state(note, sizeof note);
	lua_pushstring(L, fu_offer_stage_name(st));
	lua_pushstring(L, note);
	return 2;
}
/* (typing lane) line_mode() -> true: this host's iOS bar types into the game's own input line for a window's field
 * (a delivery name), Send its Enter, never the command queue (host64.c) */
static int u_line_mode(lua_State *L)
{
	lua_pushboolean(L, 1);
	return 1;
}
static int u_compose_take(lua_State *L)
{
	char t[512];
	if (modern_fullui_compose_take(t, sizeof t))
		lua_pushstring(L, t);
	else
		lua_pushnil(L);
	return 1;
}
#ifdef FFXI_IOS
int ios_compose_enabled(void);
float ios_compose_bar_top(void); /* ios_compose.m */
#endif
/* (fullui-tray) compose_text() -> the text in the bar while it is up for a field of Full UI's own (a search), else nil;
 * (r17j) and the bar's top (points, the layer's; nil unknown): the layer is not cut at iOS's keyboard while the bar is up;
 * compose_close(): the bar away (Cancel) on the next frame. Read only: nothing here reaches the command queue */
static int u_compose_text(
	lua_State *
		L) /* -> text | nil, ios: true where iOS's own bar is the keyboard's (no game line) */
{
	char t[512];
	if (modern_fullui_compose_live(t, sizeof t))
		lua_pushstring(L, t);
	else
		lua_pushnil(L);
#ifdef FFXI_IOS
	lua_pushboolean(L, ios_compose_enabled());
	float bt = ios_compose_bar_top();
	if (bt > 0.0f)
		lua_pushnumber(L, bt);
	else
		lua_pushnil(L);
#else
	lua_pushboolean(L, 0);
	lua_pushnil(L);
#endif
	return 3;
}
static int u_compose_close(lua_State *L)
{
	(void)L;
	modern_fullui_compose_close();
	return 0;
}
static int u_keyboard(lua_State *L)
{
	(void)L;
	modern_fullui_keyboard(); /* (round 9) */
	return 0;
}
/* (round 9) confirm_attack(armed) -> whether the pad's Confirm was taken for it since the last call */
static int u_confirm_attack(lua_State *L)
{
	modern_fullui_confirm_arm(lua_toboolean(L, 1));
	lua_pushboolean(L, modern_fullui_confirm_hit());
	return 1;
}
static int u_menu_open(lua_State *L)
{
	/* (r17g) queued: the host opens it at its own point of the frame (never inside this call); own: the game's window as
     * it is, with Full UI's Back, not replaced by a page */
	xi_addon_note_call("xi.ui.menu_open");
	lua_pushboolean(L, modern_fullui_menu_open(luaL_checkstring(L, 1),
						   lua_toboolean(L, 2)));
	return 1;
}
/* (r17h) drive(on): the master switch for the menu driver (/fullui drive on|off, saved by Lua, off by default). Off:
 * xi.ui.pad, xi.ui.own and a hold of more than 0 s are refused (as map2). fingers() -> fingers on the game's controls */
#ifdef FFXI_MOBILE
int touch_game_fingers(void); /* touch.c */
#endif
static int u_drive(lua_State *L)
{
	if (lua_gettop(L) >= 1)
		g_drive_on = lua_toboolean(L, 1);
	lua_pushboolean(L, g_drive_on);
	return 1;
}
static int u_fingers(lua_State *L)
{
#ifdef FFXI_MOBILE
	lua_pushinteger(L, touch_game_fingers());
#else
	lua_pushinteger(L, 0);
#endif
	return 1;
}
/* (fullui-driver) pad(fn) -> true when pressed: the game function's button on the touch pad, as a player's thumb
 * ('menu' the main menu, 'window' a window's options, 'cancel', 'confirm'); false off the phone, the controls put away
 * or a real controller in use. own(name): the window the driver reached, shown as the game's own. game_shown() ->
 * 'raw' | 'lifted' | nil, the window in front's short name: what the player sees of the game's own interface */
#ifdef FFXI_MOBILE
int touch_pad_function(int func); /* touch.c */
#endif
static int u_pad(lua_State *L)
{
	const char *k = luaL_checkstring(L, 1);
	int f = !strcmp(k, "menu")    ? 6 :
		!strcmp(k, "window")  ? 8 :
		!strcmp(k, "cancel")  ? 5 :
		!strcmp(k, "confirm") ? 7 :
					-1;
	xi_addon_note_call("xi.ui.pad");
#ifdef FFXI_MOBILE
	lua_pushboolean(L, g_drive_on && f >= 0 && modern_fullui() > 0 &&
				   touch_pad_function(f));
#else
	(void)f;
	lua_pushboolean(L, 0);
#endif
	return 1;
}
static int u_own(lua_State *L)
{
	lua_pushboolean(L, g_drive_on &&
				   modern_fullui_own(luaL_checkstring(L, 1)));
	return 1;
}
static int u_game_shown(lua_State *L)
{
	char name[16];
	int k = modern_fullui_game_shown(name, sizeof name);
	if (k == 0)
		return 0;
	lua_pushstring(L, k == 3 ? "raw" : "lifted");
	lua_pushstring(L, name);
	return 2;
}
static int u_fullui_talk(lua_State *L)
{
	char who[64], say[1200];
	if (!modern_fullui_talk(who, sizeof who, say, sizeof say))
		return 0;
	lua_pushstring(L, who);
	lua_pushstring(L, say);
	return 2;
}

/* xi.ui.fullui_ios() -> true while Full UI is on with iOS's pad (the default; /fullui pad art: false): the shared
 * band (xi_band) and the readout take iOS's look then, else theirs as ever (round 7) */
static int u_fullui_ios(lua_State *L)
{
	lua_pushboolean(L, modern_fullui_pad_ios());
	return 1;
}
static int u_fullui(lua_State *L)
{
	lua_pushinteger(L, modern_fullui());
	lua_pushinteger(
		L,
		modern_fullui_away() ?
			modern_fullui_away() :
			modern_fullui_session()); /* (r17o) put aside before the game: not the player's off; (12-11h) nor a game menu session's pad */
	return 2;
}
static void u_window_row(void *ctx, const char *name, const int r[4], int front)
{
	lua_State *L = (lua_State *)ctx;
	lua_newtable(L);
	lua_pushstring(L, name);
	lua_setfield(L, -2, "name");
	static const char *const K[4] = { "x0", "y0", "x1", "y1" };
	for (int i = 0; i < 4; ++i) {
		lua_pushinteger(L, r[i]);
		lua_setfield(L, -2, K[i]);
	}
	lua_pushboolean(L, front);
	lua_setfield(L, -2, "front");
	lua_rawseti(L, -2, (int)lua_objlen(L, -2) + 1);
}
/* (round 17) native_compose() -> true while iOS's own compose bar (ios_compose.m) is up: Full UI draws none of its own */
#ifdef FFXI_IOS
int ios_compose_active(void);
void ios_compose_enable(int on);
#endif
static int u_native_compose(
	lua_State *
		L) /* native_compose(on): Layout's switch told (false: our drawn bar, SDL's field) */
{
#ifdef FFXI_IOS
	if (lua_isboolean(L, 1))
		ios_compose_enable(lua_toboolean(L, 1));
	lua_pushboolean(L, ios_compose_active());
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
/* (round 17, step 2) Full UI's native pieces (ios_native.m): nat(spec) hands a frame's spec to UIKit's thread,
 * nat_poll() -> the events since the last call (lines of tab-separated fields) or nil, nat_env() -> reduce_motion,
 * reduce_transparency, bold_text, type_scale, nat_up() -> how many are up. Off iOS nat() is false: Lua draws its own */
#ifdef FFXI_IOS
void ios_native_send(const char *spec);
int ios_native_poll(char *out, size_t n);
void ios_native_env(int *reduce_motion, int *reduce_transparency, int *bold,
		    float *type_scale);
int ios_native_up(void);
void ios_native_image(const char *key, const void *bytes, size_t n);
#endif
static int u_nat(lua_State *L)
{
#ifdef FFXI_IOS
	ios_native_send(luaL_checkstring(L, 1));
	lua_pushboolean(L, 1);
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
/* (r17f) nat_image(key, bytes): a picture Lua has as bytes (an item's BMP from its resource) for iOS's views */
static int u_nat_image(lua_State *L)
{
#ifdef FFXI_IOS
	size_t n = 0;
	const char *key = luaL_checkstring(L, 1);
	const char *b = luaL_checklstring(L, 2, &n);
	if (n > 0 && n < (1u << 20))
		ios_native_image(key, b, n);
	lua_pushboolean(L, n > 0);
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
static int u_nat_poll(lua_State *L)
{
#ifdef FFXI_IOS
	static char buf[16384];
	if (ios_native_poll(buf, sizeof buf) > 0) {
		lua_pushstring(L, buf);
		return 1;
	}
#endif
	lua_pushnil(L);
	return 1;
}
/* (r17f, economy hand-off 5) nat_number(id, title, message, value) -> true: iOS's alert with a number pad; the answer
 * comes back through nat_poll as "id\tnumber\t<digits>" or "id\tcancel". iOS only: elsewhere the call is not there,
 * so Lua's has_pad() is false and the game's own number window is used */
#ifdef FFXI_IOS
static void nat_clean(luaL_Buffer *b, const char *s)
{
	for (; s && *s; s++)
		luaL_addchar(b, (*s == '\t' || *s == '\n' || *s == '\r') ? ' ' :
									   *s);
}
static int u_nat_number(lua_State *L)
{
	luaL_Buffer b;
	luaL_buffinit(L, &b);
	luaL_addstring(&b, "number");
	for (int i = 1; i <= 4; i++) {
		luaL_addchar(&b, '\t');
		nat_clean(&b, luaL_optstring(L, i, ""));
	}
	luaL_pushresult(&b);
	ios_native_send(lua_tostring(L, -1));
	lua_pushboolean(L, 1);
	return 1;
}
#endif
static int u_nat_env(lua_State *L)
{
	int rm = 0, rt = 0, bold = 0;
	float scale = 1.f;
#ifdef FFXI_IOS
	ios_native_env(&rm, &rt, &bold, &scale);
#endif
	lua_pushboolean(L, rm);
	lua_pushboolean(L, rt);
	lua_pushboolean(L, bold);
	lua_pushnumber(L, scale);
	return 4;
}
static int u_nat_up(lua_State *L)
{
#ifdef FFXI_IOS
	lua_pushinteger(L, ios_native_up());
#else
	lua_pushinteger(L, 0);
#endif
	return 1;
}
static int u_windows(lua_State *L)
{
	lua_newtable(L);
	modern_fullui_windows(u_window_row, L);
	return 1;
}
static int u_tap(lua_State *L)
{
	lua_pushinteger(L,
			modern_fullui() > 0 ?
				modern_fullui_tap((int)luaL_checknumber(L, 1),
						  (int)luaL_checknumber(L, 2)) :
				0);
	return 1;
}
static int u_hide_party(lua_State *L)
{
	modern_fullui_hide_party();
	lua_pushboolean(L, modern_fullui_party_hidden());
	return 1;
}

/* lifted() -> kind (0 none, 1 a window's items, 2 an NPC's talk, 3 a window as it is), items: what Full UI
 * is showing of the game's own windows now (its popover / card; the floating layout keeps clear of it) */
static int u_lifted(lua_State *L)
{
	lua_pushinteger(L, modern_fullui_need_kind());
	lua_pushinteger(L, modern_fullui_need_n());
	lua_pushinteger(
		L,
		modern_fullui_shown_kind()); /* (round 8) what is shown now: 0 while nothing is yet */
	float px = 0.0f, py = 0.0f;
	modern_fullui_pop_xy(
		&px,
		&py); /* (round 8) the floating popover's left and top, points */
	lua_pushnumber(L, px);
	lua_pushnumber(L, py);
	char name[16], page[16];
	modern_fullui_front(name, sizeof name, page,
			    sizeof page); /* (round 9) */
	lua_pushstring(L, name);
	if (page[0])
		lua_pushstring(L, page);
	else
		lua_pushnil(L);
	return 7;
}

/* press('enter' | 'escape' | 'up' | 'down' | 'left' | 'right'): the key as the pad's Confirm / Cancel / d-pad press it */
static int u_press(lua_State *L)
{
	const char *k = luaL_checkstring(L, 1);
	modern_fullui_press(!strcmp(k, "enter")	 ? 0x1c :
			    !strcmp(k, "escape") ? 0x01 :
			    !strcmp(k, "up")	 ? 0xc8 :
			    !strcmp(k, "down")	 ? 0xd0 :
			    !strcmp(k, "left")	 ? 0xcb :
			    !strcmp(k, "right")	 ? 0xcd :
						   0);
	return 0;
}
/* (r17f) items() -> { name=, kind=, pager=, { item=, cap=, x0=, y0=, x1=, y1=, cursor= }... }: the window in front's
 * items, for Full UI's generic list (cap "" when its caption is not known) */
static void u_item_row(void *ctx, int item, const char *cap, const int r[4],
		       int cursor, const char *help, int on)
{
	lua_State *L = (lua_State *)ctx;
	lua_newtable(L);
	lua_pushinteger(L, item), lua_setfield(L, -2, "item");
	lua_pushstring(L, cap), lua_setfield(L, -2, "cap");
	lua_pushinteger(L, r[0]), lua_setfield(L, -2, "x0");
	lua_pushinteger(L, r[1]), lua_setfield(L, -2, "y0");
	lua_pushinteger(L, r[2]), lua_setfield(L, -2, "x1");
	lua_pushinteger(L, r[3]), lua_setfield(L, -2, "y1");
	lua_pushboolean(L, cursor), lua_setfield(L, -2, "cursor");
	if (help &&
	    help[0]) /* (r17f, D) the game's help line (Config pages); `on` only when known */
		lua_pushstring(L, help), lua_setfield(L, -2, "help");
	if (on >= 0)
		lua_pushboolean(L, on), lua_setfield(L, -2, "on");
	lua_rawseti(L, -2, (int)lua_objlen(L, -2) + 1);
}
/* (fullui-map) xi.ui.map_image(x, y, z): the area map under the player, for the Map page (x, y, z: the player's
 * GetLocalPositionX / Y / Z, which the floor of a zone of several is found from), as
 *   { image = <texture id the draw list takes>, w, h (512), ox, oy, sx, sy, zone, floor, floors, scale, have }
 * where a ground point (x, y) lands on pixel (ox + x * sx, oy + y * sy), the game's own arrow formula (sy < 0: north
 * up); have = false when the game would not show it (the area's map key item not held: the page says so and shows no
 * picture). nil where there is no map (no table, an area without one, the floor not known yet, its file not readable).
 * One picture at a time (the last one freed when the place changes); a file that failed is not read again for 10 s. */
extern int xi_gui_d3d_texture_exists(uint32_t id);
extern int xi_game_key_item(uint32_t id);
static struct {
	int zone, sub;
	uint32_t tex;
	Uint32 failed_at;
} g_map_tex = { -1, -1, 0, 0 };
static int fu_map_have(
	const FuMapEntry *
		e) /* the game's own check (0x101f8a90): which key item shows this map */
{
	int id;
	if (e->ki < 0)
		return 1; /* (0x17f: none needed) */
	switch (e->group & 0xf0) {
	case 0x00:
		id = 0x180 + e->ki;
		break;
	case 0x10:
		id = 0x73f + e->ki;
		break;
	case 0x20:
		id = 0x8fd + e->ki;
		break;
	default:
		return 1;
	}
	if (id == 0x180)
		return 1;
	return xi_game_key_item((uint32_t)id) !=
	       0; /* (-1, the table not found: shown, as before this check) */
}
static int u_map_image(lua_State *L)
{
	if (modern_fullui_map_off()) /* (hardening) the floor lookup faulted this session: nothing asked; the page gives way */
		return lua_pushnil(L), lua_pushstring(L, "off"), 2;
	if (lua_isnumber(L, 1) && lua_isnumber(L, 2) && lua_isnumber(L, 3)) {
		/* arg 4: the others the page shows, { { id, x, y, z }, ... } (24 at most): their floors for xi.ui.map_floor */
		int ids[24], n = 0;
		float pts[24 * 3];
		if (lua_istable(L, 4))
			for (int i = 1; i <= 24 && n < 24; ++i) {
				lua_rawgeti(L, 4, i);
				if (lua_istable(L, -1)) {
					double v[4];
					int ok = 1;
					for (int k = 0; k < 4; ++k) {
						lua_rawgeti(L, -1, k + 1);
						ok = ok && lua_isnumber(L, -1);
						v[k] = lua_tonumber(L, -1);
						lua_pop(L, 1);
					}
					if (ok)
						ids[n] = (int)v[0],
						pts[3 * n] = (float)v[1],
						pts[3 * n + 1] = (float)v[2],
						pts[3 * n + 2] = (float)v[3],
						++n;
				}
				lua_pop(L, 1);
			}
		modern_fullui_map_ask(
			(float)lua_tonumber(L, 1), (float)lua_tonumber(L, 2),
			(float)lua_tonumber(L, 3), n, ids, pts,
			(int)luaL_optinteger(
				L, 5,
				500)); /* (map2) arg 5: ms between looks */
	}
	FuMapEntry e;
	int floors = 0;
	if (!modern_fullui_map_where(&e, &floors))
		return lua_pushnil(L), 1;
	int have = fu_map_have(&e);
	if (have &&
	    (e.zone != g_map_tex.zone || e.sub != g_map_tex.sub ||
	     (g_map_tex.tex && !xi_gui_d3d_texture_exists(g_map_tex.tex)))) {
		Uint32 now = (Uint32)SDL_GetTicks();
		int same = e.zone == g_map_tex.zone && e.sub == g_map_tex.sub;
		if (!(same && !g_map_tex.tex && g_map_tex.failed_at &&
		      now - g_map_tex.failed_at < 10000)) {
			if (g_map_tex.tex &&
			    xi_gui_d3d_texture_exists(g_map_tex.tex))
				xi_gui_texture_free(g_map_tex.tex);
			g_map_tex.zone = e.zone, g_map_tex.sub = e.sub,
			g_map_tex.tex = 0, g_map_tex.failed_at = 0;
			uint8_t *px = (uint8_t *)malloc((size_t)FU_MAP_PX *
							FU_MAP_PX * 4);
			int ow = 0, oh = 0;
			if (px && modern_fullui_map_pixels(e.zone, e.sub, px))
				g_map_tex.tex = xi_gui_texture_memory(
					px, (size_t)FU_MAP_PX * FU_MAP_PX * 4,
					FU_MAP_PX, FU_MAP_PX, 0, &ow, &oh);
			free(px);
			if (!g_map_tex.tex)
				g_map_tex.failed_at = now | 1u;
		}
	}
	if (have && !g_map_tex.tex)
		return lua_pushnil(L), 1;
	float ox, oy, sx, sy;
	fu_map_calib(&e, &ox, &oy, &sx, &sy);
	lua_newtable(L);
	if (have)
		lua_pushinteger(L, (lua_Integer)g_map_tex.tex),
			lua_setfield(L, -2, "image");
	lua_pushinteger(L, FU_MAP_PX), lua_setfield(L, -2, "w");
	lua_pushinteger(L, FU_MAP_PX), lua_setfield(L, -2, "h");
	lua_pushnumber(L, ox), lua_setfield(L, -2, "ox");
	lua_pushnumber(L, oy), lua_setfield(L, -2, "oy");
	lua_pushnumber(L, sx), lua_setfield(L, -2, "sx");
	lua_pushnumber(L, sy), lua_setfield(L, -2, "sy");
	lua_pushinteger(L, e.zone), lua_setfield(L, -2, "zone");
	lua_pushinteger(L, e.sub), lua_setfield(L, -2, "floor");
	lua_pushinteger(L, floors), lua_setfield(L, -2, "floors");
	lua_pushinteger(L, e.n), lua_setfield(L, -2, "scale");
	lua_pushboolean(L, have), lua_setfield(L, -2, "have");
	return 1;
}
/* (fullui-config) xi.ui.config_get(): the game's Config as the Config page reads it, or nil (Full UI off, or off after a
 * fault: then also false, "off"). Asking keeps the host reading it (it stops 2 s after the page last asks).
 *   { ok, seq, v = { [id] = value }, lo = { [id] = least }, hi = { [id] = most (-1 any) }, def = { [id] = default },
 *     chat = { { name, state }, ... } (Chat Filters' rows: state 0 off, 1 on, 2 and 3 the window's other marks),
 *     effects = { { name, on }, ... }, charinfo = 0 show | 1 hide | nil, stylelock = true when it can be set,
 *     str = { [id] = text } (the game's Config strings: the Log and Font Colors rows' names) } */
static int u_config_get(lua_State *L)
{
	static FuCfgSnap s;
	if (!modern_fullui_config_snapshot(&s, sizeof s)) {
		if (modern_fullui_config_off())
			return lua_pushnil(L), lua_pushstring(L, "off"), 2;
		return lua_pushnil(L), 1;
	}
	lua_createtable(L, 0, 12);
	lua_pushboolean(L, s.ok), lua_setfield(L, -2, "ok");
	lua_pushinteger(L, (lua_Integer)s.seq), lua_setfield(L, -2, "seq");
	const char *keys[4] = { "v", "lo", "hi", "def" };
	const int32_t *arrs[4] = { s.v, s.lo, s.hi, s.def };
	for (int k = 0; k < 4; ++k) {
		lua_createtable(L, 0, FU_CFG_N);
		for (int id = 0; id < FU_CFG_N; ++id)
			if (s.have[id])
				lua_pushinteger(L, arrs[k][id]),
					lua_rawseti(L, -2, id);
		lua_setfield(L, -2, keys[k]);
	}
	lua_createtable(L, s.cf_n, 0);
	for (int i = 0; i < s.cf_n; ++i) {
		lua_createtable(L, 0, 3);
		int sid = s.cf_str[i];
		lua_pushstring(L, sid < FU_CFG_STR_N && s.str_have[sid] ?
					  s.str[sid] :
					  ""),
			lua_setfield(L, -2, "name");
		lua_pushinteger(L, sid), lua_setfield(L, -2, "sid");
		lua_pushinteger(L, s.cf_state[i]), lua_setfield(L, -2, "state");
		lua_rawseti(L, -2, i + 1);
	}
	lua_setfield(L, -2, "chat");
	lua_createtable(L, s.fx_n, 0);
	for (int i = 0; i < s.fx_n; ++i) {
		lua_createtable(L, 0, 3);
		int sid = s.fx_str[i];
		lua_pushstring(L, sid < FU_CFG_STR_N && s.str_have[sid] ?
					  s.str[sid] :
					  ""),
			lua_setfield(L, -2, "name");
		lua_pushinteger(L, sid), lua_setfield(L, -2, "sid");
		lua_pushboolean(L, s.fx_on[i]), lua_setfield(L, -2, "on");
		lua_rawseti(L, -2, i + 1);
	}
	lua_setfield(L, -2, "effects");
	if (s.charinfo >= 0)
		lua_pushinteger(L, s.charinfo), lua_setfield(L, -2, "charinfo");
	lua_pushboolean(L, s.stylelock_ok), lua_setfield(L, -2, "stylelock");
	lua_createtable(L, 0, 64);
	for (int id = 0; id < FU_CFG_STR_N; ++id)
		if (s.str_have[id])
			lua_pushstring(L, s.str[id]), lua_rawseti(L, -2, id);
	lua_setfield(L, -2, "str");
	return 1;
}
/* (fullui-config) xi.ui.config_set(id, value): the setting changed as its Config window's item does (the game's own
 * setter, at the safe point). xi.ui.config_cycle('chat' | 'effects', row) (row from 0): a Chat Filters or Effects
 * row to its next mark, the game's own way. xi.ui.config_charinfo(0 | 1), xi.ui.config_stylelock(0 | 1).
 * Each: true, or false and why not. Only the ids the game's Config windows set (host/fu_config.h). */
static int u_config_answer(lua_State *L, const char *why)
{
	if (why)
		return lua_pushboolean(L, 0), lua_pushstring(L, why), 2;
	return lua_pushboolean(L, 1), 1;
}
static int u_config_set(lua_State *L)
{
	lua_Integer id = luaL_checkinteger(L, 1), v = luaL_checkinteger(L, 2);
	if (v < INT32_MIN || v > (lua_Integer)UINT32_MAX)
		return u_config_answer(L, "out of the setting's range");
	return u_config_answer(L, modern_fullui_config_ask(
					  FU_CFG_SET, (int)id,
					  (int32_t)(uint32_t)(v & 0xffffffff)));
}
static int u_config_cycle(lua_State *L)
{
	const char *which = luaL_checkstring(L, 1);
	int row = (int)luaL_checkinteger(L, 2);
	int kind = !strcmp(which, "chat")    ? FU_CFG_CYCLE_CHAT :
		   !strcmp(which, "effects") ? FU_CFG_CYCLE_FX :
					       0;
	return u_config_answer(L,
			       kind ? modern_fullui_config_ask(kind, row, 0) :
				      "chat or effects");
}
static int u_config_charinfo(lua_State *L)
{
	return u_config_answer(
		L, modern_fullui_config_ask(FU_CFG_CHARINFO, 0,
					    (int32_t)luaL_checkinteger(L, 1)));
}
static int u_config_stylelock(lua_State *L)
{
	return u_config_answer(
		L, modern_fullui_config_ask(FU_CFG_STYLELOCK, 0,
					    (int32_t)luaL_checkinteger(L, 1)));
}
/* (hardening) xi.ui.map_off(): true when the Map page's floor lookup faulted this session */
static int u_map_off(lua_State *L)
{
	lua_pushboolean(L, modern_fullui_map_off());
	return 1;
}
/* (fullui-map) xi.ui.map_floor(id): the floor one of map_image's others stands on, as the game finds it; nil when not
 * known (a zone of one floor: every one is on it) */
static int u_map_floor(lua_State *L)
{
	int f = modern_fullui_map_floor_of((int)luaL_checknumber(L, 1));
	if (f < 0)
		return lua_pushnil(L), 1;
	lua_pushinteger(L, f);
	return 1;
}
/* (fullui-map) xi.ui.pinch(want): a page that pinches asks each frame (want true: a second finger on the panel then
 * pinches instead of being a touch of its own, host/touch.c); returns on (two fingers down), the spread's ratio since
 * the second landed, and the seconds since the last pinch ended (a page takes no tap that soon after one) */
static SDL_AtomicInt g_pinch_on, g_pinch_ratio_k; /* the ratio x 10000 */
static SDL_AtomicU32 g_pinch_want_at, g_pinch_end_at;
int xi_panel_pinch_wanted(void)
{
	Uint32 at = SDL_GetAtomicU32(&g_pinch_want_at);
	return at && (Uint32)SDL_GetTicks() - at < 250;
}
void xi_panel_pinch_set(int on, float ratio)
{
	if (!(ratio > 0.05f && ratio < 50.0f))
		ratio = 1.0f;
	SDL_SetAtomicInt(&g_pinch_ratio_k, (int)(ratio * 10000.0f));
	if (!on && SDL_GetAtomicInt(&g_pinch_on))
		SDL_SetAtomicU32(&g_pinch_end_at, (Uint32)SDL_GetTicks() | 1u);
	SDL_SetAtomicInt(&g_pinch_on, on != 0);
}
static int u_pinch(lua_State *L)
{
	if (lua_toboolean(L, 1))
		SDL_SetAtomicU32(&g_pinch_want_at, (Uint32)SDL_GetTicks() | 1u);
	Uint32 end = SDL_GetAtomicU32(&g_pinch_end_at);
	lua_pushboolean(L, SDL_GetAtomicInt(&g_pinch_on));
	lua_pushnumber(L, SDL_GetAtomicInt(&g_pinch_ratio_k) / 10000.0);
	lua_pushnumber(L, end ? ((Uint32)SDL_GetTicks() - end) / 1000.0 : 1e9);
	return 3;
}
static int u_items(lua_State *L)
{
	char name[16] = "", q[240] = "";
	int kind = 0, pager = 0;
	lua_newtable(L);
	modern_fullui_items(u_item_row, L, name, sizeof name, &kind, &pager, q,
			    sizeof q);
	lua_pushstring(L, q), lua_setfield(L, -2, "question");
	lua_pushstring(L, name), lua_setfield(L, -2, "name");
	lua_pushinteger(L, kind), lua_setfield(L, -2, "kind");
	lua_pushboolean(L, pager), lua_setfield(L, -2, "pager");
	lua_pushboolean(L, modern_fullui_game_draws()),
		lua_setfield(
			L, -2,
			"game_draws"); /* (r17f2) no sheet: the game's own */
	lua_pushstring(L, modern_fullui_handback()),
		lua_setfield(
			L, -2,
			"handback"); /* (r17n) why ("" none): fullui-fallbacks.log */
	return 1;
}
/* (fullui-model, route B) xi.ui.model(): the game's open windows, front first (this build: the window in front only),
 *   { { name, n, cursor (its item), items = { { item, x0, y0, x1, y1, text, src, drawn, grey, cursor } },
 *       texts = { { x, y, s, colour } }, value, input } }
 * text is what the game drew there, read back letter by letter (src 1), else the caption Full UI knows (src 2), else
 * nil; a letter the font table does not know is U+FFFD (drawn keeps the reading when text is the caption). value and
 * input are nil: not read yet. {} no window open; nil with Full UI off: callers fall back to xi.ui.items. */
static void u_model_item(void *ctx, int it, const int r[4], const char *text,
			 int src, const char *drawn, int grey, int cursor)
{
	lua_State *L = (lua_State *)ctx;
	lua_newtable(L);
	lua_pushinteger(L, it), lua_setfield(L, -2, "item");
	lua_pushinteger(L, r[0]), lua_setfield(L, -2, "x0");
	lua_pushinteger(L, r[1]), lua_setfield(L, -2, "y0");
	lua_pushinteger(L, r[2]), lua_setfield(L, -2, "x1");
	lua_pushinteger(L, r[3]), lua_setfield(L, -2, "y1");
	if (text && text[0])
		lua_pushstring(L, text), lua_setfield(L, -2, "text"),
			lua_pushinteger(L, src), lua_setfield(L, -2, "src");
	if (drawn && drawn[0] && (!text || strcmp(drawn, text)))
		lua_pushstring(L, drawn), lua_setfield(L, -2, "drawn");
	lua_pushboolean(L, grey), lua_setfield(L, -2, "grey");
	lua_pushboolean(L, cursor), lua_setfield(L, -2, "cursor");
	lua_rawseti(L, -2, (int)lua_objlen(L, -2) + 1);
}
static void u_model_word(void *ctx, int x, int y, const char *s,
			 uint32_t colour)
{
	lua_State *L = (lua_State *)ctx;
	lua_newtable(L);
	lua_pushinteger(L, x), lua_setfield(L, -2, "x");
	lua_pushinteger(L, y), lua_setfield(L, -2, "y");
	lua_pushstring(L, s), lua_setfield(L, -2, "s");
	lua_pushnumber(L, (lua_Number)colour), lua_setfield(L, -2, "colour");
	lua_rawseti(L, -2, (int)lua_objlen(L, -2) + 1);
}
typedef struct {
	lua_State *L;
	int texts;
} UModel;
static void u_model_item_at(void *ctx, int it, const int r[4], const char *text,
			    int src, const char *drawn, int grey, int cursor)
{
	u_model_item(((UModel *)ctx)->L, it, r, text, src, drawn, grey, cursor);
}
static void u_model_word_at(void *ctx, int x, int y, const char *s,
			    uint32_t colour)
{
	UModel *m = (UModel *)ctx;
	if (!m->texts) /* the items' table done: the words' table in its place on the stack */
	{
		lua_setfield(m->L, -2, "items");
		lua_newtable(m->L);
		m->texts = 1;
	}
	u_model_word(m->L, x, y, s, colour);
}
static int u_model(lua_State *L)
{
	char name[16] = "";
	int n = 0, cursor = 0;
	UModel m = { L, 0 };
	lua_newtable(L); /* the windows */
	lua_newtable(L); /* the window */
	lua_newtable(L); /* its items */
	int got = modern_fullui_model(&m, name, sizeof name, &n, &cursor,
				      u_model_item_at, u_model_word_at);
	if (got != 1) {
		lua_pop(L,
			got ? 2 :
			      3); /* (no window: the empty list; Full UI off: nil) */
		if (!got)
			lua_pushnil(L);
		return 1;
	}
	if (!m.texts)
		lua_setfield(L, -2, "items"), lua_newtable(L);
	lua_setfield(L, -2, "texts");
	lua_pushstring(L, name), lua_setfield(L, -2, "name");
	lua_pushinteger(L, n), lua_setfield(L, -2, "n");
	if (cursor > 0)
		lua_pushinteger(L, cursor), lua_setfield(L, -2, "cursor");
	if (name[0])
		lua_rawseti(L, -2, 1);
	else
		lua_pop(L, 1);
	return 1;
}
/* (fullui-choices) xi.ui.event_menu(): the NPC's menu in front, named from the zone's dialog file, or nil:
 *   { title, entry, first (the option in the window's first row, 1-based; 0 the question), title_row,
 *     cursor (the option under the game's cursor, 1-based; nil the question or not known),
 *     options = { { text, known } ... } }
 * Only when the letters the game drew in its rows agree with the file (host/fullui_choices.h). */
static void u_event_opt(void *ctx, int i, const char *text, int known)
{
	lua_State *L = (lua_State *)ctx;
	lua_newtable(L);
	lua_pushstring(L, text), lua_setfield(L, -2, "text");
	lua_pushboolean(L, known), lua_setfield(L, -2, "known");
	lua_rawseti(L, -2, i + 1);
}
static int u_event_menu(lua_State *L)
{
	char title[240];
	int entry = 0, first = 0, title_row = 0, cursor = -1, nopt = 0;
	uint32_t win = 0;
	lua_newtable(L);
	lua_newtable(L); /* options */
	if (!modern_fullui_event_menu(title, sizeof title, &entry, &first,
				      &title_row, &cursor, &nopt, u_event_opt,
				      L, &win)) {
		lua_pop(L, 2);
		lua_pushnil(L);
		return 1;
	}
	lua_setfield(L, -2, "options");
	lua_pushstring(L, title), lua_setfield(L, -2, "title");
	lua_pushinteger(L, entry), lua_setfield(L, -2, "entry");
	lua_pushinteger(L, (lua_Integer)win), lua_setfield(L, -2, "win");
	lua_pushinteger(L, first + 1), lua_setfield(L, -2, "first");
	lua_pushboolean(L, title_row), lua_setfield(L, -2, "title_row");
	lua_pushboolean(L, modern_fullui_event_loose()),
		lua_setfield(
			L, -2,
			"loose"); /* (r17n) a row named loosely: the game's menu */
	if (cursor >= 0)
		lua_pushinteger(L, cursor + 1), lua_setfield(L, -2, "cursor");
	return 1;
}
/* (fullui-model) xi.ui.model_record(on): record mode (each new model to fullui.log; on by default) */
static int u_model_record(lua_State *L)
{
	modern_fullui_model_record(lua_toboolean(L, 1));
	return 0;
}
static int u_claim(lua_State *L)
{
	modern_fullui_claim(luaL_optstring(L, 1, ""));
	return 0;
}
/* (r17f) project(x, y, z) -> u, v, depth (u, v: 0..1 of the game's picture), or nil: behind the eye / no camera yet.
 * The point in D3D's own axes (Lua picks the order of an entity's x, y, z: xi_ui_follow) */
static int u_project(lua_State *L)
{
	float p[3] = { (float)luaL_checknumber(L, 1),
		       (float)luaL_checknumber(L, 2),
		       (float)luaL_checknumber(L, 3) },
	      u, v, d;
	if (!d3d8_scene_project(p, &u, &v, &d))
		return 0;
	lua_pushnumber(L, u), lua_pushnumber(L, v), lua_pushnumber(L, d);
	lua_pushinteger(
		L,
		d3d8_scene_cam_age()); /* (visuals) 0: the camera this frame's world was drawn with */
	return 4;
}
static int u_pick(lua_State *L)
{
	/* (r17g) pick(item [, short_name]) -> true, or false and why: only an item the window in front has (and only that
     * window, when named); carried out next frame only while it is still in front */
	xi_addon_note_call("xi.ui.pick");
	const char *why = modern_fullui_pick((int)luaL_checkinteger(L, 1),
					     luaL_optstring(L, 2, NULL));
	lua_pushboolean(L, why == NULL);
	if (!why)
		return 1;
	lua_pushstring(L, why);
	return 2;
}

#if defined(FFXI_IOS)
void ios_haptic(int kind); /* ios_hinge.m */
#endif
/* xi.ui.haptic(kind): 'light' (a control), 'medium' (a confirm), 'success', 'warning' - iOS's feedback; nothing elsewhere */
static int u_haptic(lua_State *L)
{
	const char *k = luaL_optstring(L, 1, "light");
#if defined(FFXI_IOS)
	if (modern_fullui() > 0)
		ios_haptic(!strcmp(k, "medium")	 ? 1 :
			   !strcmp(k, "success") ? 2 :
			   !strcmp(k, "warning") ? 3 :
						   0);
#else
	(void)k;
#endif
	return 0;
}
/* (round 10) classic(['show'|'on'|'off']) -> whether a game window is waiting under Full UI's classic-view sheet */
static int u_classic(lua_State *L)
{
	const char *k = luaL_optstring(L, 1, "");
	lua_pushboolean(L, modern_fullui_classic(!strcmp(k, "show") ? 1 :
						 !strcmp(k, "on")   ? 2 :
						 !strcmp(k, "off")  ? 3 :
								      0));
	return 1;
}
static int u_game_menu(lua_State *L)
{
	(void)L;
	modern_fullui_game_menu();
	return 0;
}

static const luaL_Reg UI[] = {
	{ "game_menu", u_game_menu },
	{ "haptic", u_haptic },
	{ "classic", u_classic },
	{ "lifted", u_lifted },
	{ "press", u_press },
	{ "fullui_talk", u_fullui_talk },
	{ "type", u_type },
	{ "row_tap", u_row_tap },
	{ "menu_map", u_menu_map },
	{ "compose_purpose", u_compose_purpose },
	{ "compose_take", u_compose_take },
	{ "compose_text", u_compose_text },
	{ "compose_close", u_compose_close },
	{ "hold", u_hold },
	{ "game_draws", u_game_draws },
	{ "menu_card", u_menu_card },
	{ "keyboard", u_keyboard },
	{ "confirm_attack", u_confirm_attack },
	{ "menu_open", u_menu_open },
	{ "pad", u_pad },
	{ "own", u_own },
	{ "game_shown", u_game_shown },
	{ "drive", u_drive },
	{ "fingers", u_fingers },
	{ "fullui", u_fullui },
	{ "fullui_ios", u_fullui_ios },
	{ "windows", u_windows },
	{ "native_compose", u_native_compose },
	{ "nat", u_nat },
	{ "nat_poll", u_nat_poll },
	{ "nat_image", u_nat_image },
	{ "nat_env", u_nat_env },
	{ "nat_up", u_nat_up },
	{ "tap", u_tap },
	{ "items", u_items },
	{ "model", u_model },
	{ "model_record", u_model_record },
	{ "event_menu", u_event_menu },
	{ "map_image", u_map_image },
	{ "pinch", u_pinch },
	{ "map_floor", u_map_floor },
	{ "map_off", u_map_off },
	{ "config_get", u_config_get },
	{ "config_set", u_config_set },
	{ "config_cycle", u_config_cycle },
	{ "config_charinfo", u_config_charinfo },
	{ "config_stylelock", u_config_stylelock },
	{ "pick", u_pick },
	{ "project", u_project },
	{ "claim", u_claim },
	{ "hide_party", u_hide_party },
	{ "offer_item", u_offer_item },
	{ "offer_state", u_offer_state },
	{ "line_mode", u_line_mode },
	{ "text_new", u_text_new },
	{ "text_delete", u_text_delete },
	{ "text_set", u_text_set },
	{ "text_get", u_text_get },
	{ "prim_new", u_prim_new },
	{ "prim_delete", u_prim_delete },
	{ "prim_set", u_prim_set },
	{ "prim_get", u_prim_get },
	{ "texture_file", u_texture_file },
	{ "texture_memory", u_texture_memory },
	{ "texture_free", u_texture_free },
	{ "texture_size", u_texture_size },
	{ "screen", u_screen },
	{ "wants", u_wants },
	{ "in_frame", u_in_frame },
	{ "imgui", u_imgui },
	{ "capture", u_capture },
	{ "capture_result", u_capture_result },
#ifdef FFXI_IOS
	{ "nat_number", u_nat_number },
#endif
	{ NULL, NULL },
};

/* --- xi.packets ----------------------------------------------------------- */

static int p_inject(lua_State *L)
{
	/* inject(outgoing, bytes) */
	int out = lua_toboolean(L, 1);
	size_t n;
	const char *s = luaL_checklstring(L, 2, &n);
	xi_packet_inject_handled(out, (const uint8_t *)s, n);
	return 0;
}

static int p_last(lua_State *L)
{
	uint8_t buf[0x200];
	uint64_t when;
	size_t n = xi_packet_last(lua_toboolean(L, 1),
				  (uint16_t)luaL_checknumber(L, 2), buf,
				  sizeof buf, &when);
	if (!n)
		return lua_pushnil(L), 1;
	lua_pushlstring(L, (const char *)buf, n);
	lua_pushnumber(L, (double)when / 1000.0);
	return 2;
}

static const luaL_Reg PACKETS[] = { { "inject", p_inject },
				    { "last", p_last },
				    { NULL, NULL } };

/* --- xi.input ------------------------------------------------------------- */

static int i_bind(lua_State *L)
{
	lua_pushboolean(L,
			xi_bind(luaL_checkstring(L, 1), luaL_checkstring(L, 2),
				lua_toboolean(L, 3) ? 2 : 1));
	return 1;
}
static int i_unbind(lua_State *L)
{
	lua_pushboolean(L, xi_unbind(lua_isnoneornil(L, 1) ?
					     NULL :
					     luaL_checkstring(L, 1)));
	return 1;
}
static int i_key_down(lua_State *L)
{
	lua_pushboolean(L, xi_key_down((uint32_t)luaL_checknumber(L, 1)));
	return 1;
}
/*
 * code(name) -> DIK code or nil.
 * inject(key, down): key is a DIK code or a name.
 */
static int i_code(lua_State *L)
{
	int d = xi_key_code(luaL_checkstring(L, 1));
	if (d < 0)
		return 0;
	lua_pushinteger(L, d);
	return 1;
}
static int i_inject(lua_State *L)
{
	int d = lua_type(L, 1) == LUA_TNUMBER ?
			(int)lua_tointeger(L, 1) :
			xi_key_code(luaL_checkstring(L, 1));
	if (d <= 0 || d > 255)
		return luaL_error(L, "inject: no key %s", lua_tostring(L, 1));
	xi_key_inject((uint32_t)d, lua_toboolean(L, 2));
	return 0;
}
/* pad(button, down): the test gamepad's button (keys.c xi_pad_inject) */
static int i_pad(lua_State *L)
{
	if (!xi_pad_inject(luaL_checkstring(L, 1), lua_toboolean(L, 2)))
		return luaL_error(L, "pad: no button %s", lua_tostring(L, 1));
	return 0;
}
/*
 * The Gamepad window (F12, host/modern.c), for the control port's tests.
 *
 *   pad_window(open | nil) -> open
 *   pad_row(i) -> label, kind, choice name, recording
 *   pad_row_set(i, choice)
 *   pad_row_record(i | -1)
 */
static int i_pad_window(lua_State *L)
{
	if (!lua_isnoneornil(L, 1))
		modern_pad_window_set(lua_toboolean(L, 1));
	lua_pushboolean(L, modern_pad_window());
	return 1;
}
static int i_pad_row(lua_State *L)
{
	int i = (int)luaL_checkinteger(L, 1), kind;
	const char *help;
	const char *label = modern_pad_row(i, &kind, &help);
	if (!label)
		return 0;
	lua_pushstring(L, label);
	lua_pushinteger(L, kind);
	lua_pushstring(L, kind ? modern_pad_choice(i, modern_pad_get(i)) : "");
	lua_pushboolean(L, modern_pad_recording() == i);
	return 4;
}
static int i_pad_row_set(lua_State *L)
{
	modern_pad_set((int)luaL_checkinteger(L, 1),
		       (int)luaL_checkinteger(L, 2));
	return 0;
}
static int i_pad_row_record(lua_State *L)
{
	modern_pad_record((int)luaL_checkinteger(L, 1));
	return 0;
}
/* (fullui-pad) controller([name]) -> { name, face = 'auto' | 'position' | 'labels', face_now = 'position' | 'labels',
 * auto = what auto reads it as, codes = { 16 XInput codes, [0]..[15] as 1..16 }, saved } for the controller called
 * name (default: the first connected one that is not the touch controls'), nil when there is none.
 * controller_set({ name, face, codes }): kept by that name (input.c, <data dir>/controllers.txt) and read so at
 * once; face 'auto' and codes 0..15 in order forget it. The game's own padsin000 is not touched. */
static void push_controller(lua_State *L, const char *name)
{
	PadCfg c;
	int saved = input_pad_config(name, &c);
	lua_createtable(L, 0, 6);
	lua_pushstring(L, c.name), lua_setfield(L, -2, "name");
	lua_pushstring(L, padface_word(c.face)), lua_setfield(L, -2, "face");
	lua_pushstring(L, padface_word(input_pad_face_now(name))),
		lua_setfield(L, -2, "face_now");
#if defined(SDL_PLATFORM_IOS) || defined(SDL_PLATFORM_TVOS)
	lua_pushstring(L, padface_word(padface_auto(name, 1))),
		lua_setfield(L, -2, "auto");
#else
	lua_pushstring(L, padface_word(padface_auto(name, 0))),
		lua_setfield(L, -2, "auto");
#endif
	lua_createtable(L, PADCFG_CODES, 0);
	for (int i = 0; i < PADCFG_CODES; ++i)
		lua_pushinteger(L, c.remap[i]), lua_rawseti(L, -2, i + 1);
	lua_setfield(L, -2, "codes");
	lua_pushboolean(L, saved), lua_setfield(L, -2, "saved");
}
static int i_controller(lua_State *L)
{
	const char *name = luaL_optstring(L, 1, NULL);
	if (!name)
		name = input_pad_real_name();
	if (!name)
		return 0;
	push_controller(L, name);
	return 1;
}
static int i_controller_set(lua_State *L)
{
	luaL_checktype(L, 1, LUA_TTABLE);
	lua_getfield(L, 1, "name");
	const char *name = lua_tostring(L, -1);
	if (!name)
		name = input_pad_real_name();
	if (!name)
		return 0;
	PadCfg c;
	padcfg_default(&c, name);
	lua_pop(L, 1);
	lua_getfield(L, 1, "face");
	c.face = padface_parse(lua_tostring(L, -1));
	lua_pop(L, 1);
	lua_getfield(L, 1, "codes");
	if (lua_istable(L, -1))
		for (int i = 0; i < PADCFG_CODES; ++i) {
			lua_rawgeti(L, -1, i + 1);
			if (lua_isnumber(L, -1)) {
				int v = (int)lua_tointeger(L, -1);
				c.remap[i] =
					(int8_t)(v >= -1 && v < PADCFG_CODES ?
							 v :
							 i);
			}
			lua_pop(L, 1);
		}
	lua_pop(L, 1);
	input_pad_config_set(&c);
	push_controller(L, c.name);
	return 1;
}
static const luaL_Reg INPUT_FNS[] = { { "controller", i_controller },
				      { "controller_set", i_controller_set },
				      { "bind", i_bind },
				      { "unbind", i_unbind },
				      { "key_down", i_key_down },
				      { "code", i_code },
				      { "inject", i_inject },
				      { "pad", i_pad },
				      { "pad_window", i_pad_window },
				      { "pad_row", i_pad_row },
				      { "pad_row_set", i_pad_row_set },
				      { "pad_row_record", i_pad_row_record },
				      { NULL, NULL } };

/* --- xi.addons ------------------------------------------------------------ */

static int a_load(lua_State *L)
{
	const char *k = luaL_optstring(L, 2, NULL);
	int kind = -1;
	for (int i = 0; k && i < XI_KINDS; ++i)
		if (!strcasecmp(k, xi_kind_name[i]))
			kind = i;
	/*
	 * Load on the next frame. Loading from inside Lua would run the new
	 * addon nested in this one.
	 */
	char line[300];
	snprintf(line, sizeof line, "//addon load %s%s%s",
		 luaL_checkstring(L, 1), kind >= 0 ? " " : "",
		 kind >= 0 ? xi_kind_name[kind] : "");
	xi_chat_queue(1, line);
	return 0;
}
static int a_unload(lua_State *L)
{
	Addon *a = xi_addon_find(luaL_checkstring(L, 1));
	if (a)
		xi_addon_unload(a);
	lua_pushboolean(L, a != NULL);
	return 1;
}
static int a_reload(lua_State *L)
{
	Addon *a = xi_addon_find(luaL_checkstring(L, 1));
	if (a)
		xi_addon_reload(a);
	lua_pushboolean(L, a != NULL);
	return 1;
}
static int a_list(lua_State *L)
{
	lua_createtable(L, (int)xi_addon_count(), 0);
	for (unsigned i = 0; i < xi_addon_count(); ++i) {
		Addon *a = xi_addon_at(i);
		lua_createtable(L, 0, 3);
		lua_pushstring(L, a->name);
		lua_setfield(L, -2, "name");
		lua_pushstring(L, xi_kind_name[a->kind]);
		lua_setfield(L, -2, "kind");
		lua_pushstring(L, a->dir);
		lua_setfield(L, -2, "path");
		lua_rawseti(L, -2, (int)i + 1);
	}
	return 1;
}
static int a_loaded(lua_State *L)
{
	lua_pushboolean(L, xi_addon_find(luaL_checkstring(L, 1)) != NULL);
	return 1;
}

/*
 * send(name, ...): pass values to another addon's 'message' event. This is
 * Windower's IPC between addons and Ashita's plugin events. Strings only,
 * delivered next frame.
 */
static int a_send(lua_State *L)
{
	const char *to = luaL_optstring(L, 1, "");
	size_t n;
	const char *s = luaL_checklstring(L, 2, &n);
	struct xi_event e;
	memset(&e, 0, sizeof e);
	e.name = "message";
	e.data = (const uint8_t *)s, e.size = n;
	e.chunk = (const uint8_t *)to, e.chunk_size = strlen(to);
	xi_raise(&e);
	return 0;
}

/*
 * ipc(message): passes a string to the same addon in the player's other
 * games, as their "ipc" event (svc/ipc.h). On the wire the addon comes
 * first, as "windower/send", then a zero byte, then the message.
 */
static int a_ipc(lua_State *L)
{
	const Addon *a = addon_of(L);
	size_t n;
	const char *s;

	luaL_checkstring(L, 1);
	lua_pushfstring(L, "%s/%s", xi_kind_name[a->kind], a->name);
	lua_pushlstring(L, "", 1);
	lua_pushvalue(L, 1);
	lua_concat(L, 3);
	s = lua_tolstring(L, -1, &n);
	lua_pushinteger(L, ipc_send("addon", s, n));
	return 1;
}

static void ipc_message(uint64_t from, const void *data, size_t size)
{
	const char *to = data, *end = memchr(data, 0, size);
	struct xi_event e = { .name = "ipc" };

	(void)from;
	if (!end)
		return;
	e.chunk = data;
	e.chunk_size = (size_t)(end - to);
	e.data = (const uint8_t *)end + 1;
	e.size = size - e.chunk_size - 1;
	xi_raise(&e);
}

void xi_lua_ipc_init(void)
{
	ipc_on("addon", ipc_message);
}

static const luaL_Reg ADDONS[] = {
	{ "load", a_load }, { "unload", a_unload }, { "reload", a_reload },
	{ "list", a_list }, { "loaded", a_loaded }, { "send", a_send },
	{ "ipc", a_ipc },   { NULL, NULL }
};

/* --- xi.fs ---------------------------------------------------------------- */

static int f_path(lua_State *L)
{
	char out[1200];
	lua_pushstring(L,
		       xi_host_path(luaL_checkstring(L, 1), out, sizeof out));
	return 1;
}

static int f_exists(lua_State *L)
{
	char out[1200];
	PlatStat st;
	lua_pushboolean(L, plat_stat(xi_host_path(luaL_checkstring(L, 1), out,
						  sizeof out),
				     &st));
	return 1;
}

static int f_is_dir(lua_State *L)
{
	char out[1200];
#if !defined(_WIN32)
	struct stat st;
	lua_pushboolean(
		L, !stat(xi_host_path(luaL_checkstring(L, 1), out, sizeof out),
			 &st) &&
			   S_ISDIR(st.st_mode));
#else
	DWORD a = GetFileAttributesA(
		xi_host_path(luaL_checkstring(L, 1), out, sizeof out));
	lua_pushboolean(L, a != INVALID_FILE_ATTRIBUTES &&
				   (a & FILE_ATTRIBUTE_DIRECTORY));
#endif
	return 1;
}

static int f_mkdir(lua_State *L)
{
	char out[1200];
	xi_host_path(luaL_checkstring(L, 1), out, sizeof out);
	int ok = 1;
	for (char *c = out + 1; *c; ++c)
		if (*c == '/' || *c == '\\') {
			char k = *c;
			*c = 0;
			plat_mkdir(out);
			*c = k;
		}
	PlatStat st;
	if (!plat_stat(out, &st))
		ok = plat_mkdir(out);
	lua_pushboolean(L, ok);
	return 1;
}

static int f_list(lua_State *L)
{
	/* list(dir[, dirs_only]) -> names */
	char out[1200];
	xi_host_path(luaL_checkstring(L, 1), out, sizeof out);
	int dirs = lua_toboolean(L, 2);
	int filter = lua_gettop(L) >= 2 &&
		     !lua_isnil(L, 2); /* before the result goes on the stack */
	lua_newtable(L);
	int n = 0;
#if !defined(_WIN32)
	DIR *d = opendir(out);
	if (!d)
		return 1;
	struct dirent *e;
	while ((e = readdir(d))) {
		if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, ".."))
			continue;
		if (filter) {
			char full[1500];
			struct stat st;
			snprintf(full, sizeof full, "%s/%s", out, e->d_name);
			int is_dir = !stat(full, &st) && S_ISDIR(st.st_mode);
			if (dirs != is_dir)
				continue;
		}
		lua_pushstring(L, e->d_name);
		lua_rawseti(L, -2, ++n);
	}
	closedir(d);
#else
	char pattern[1300];
	snprintf(pattern, sizeof pattern, "%s\\*", out);
	WIN32_FIND_DATAA fd;
	HANDLE h = FindFirstFileA(pattern, &fd);
	if (h == INVALID_HANDLE_VALUE)
		return 1;
	do {
		if (!strcmp(fd.cFileName, ".") || !strcmp(fd.cFileName, ".."))
			continue;
		if (filter &&
		    dirs != !!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY))
			continue;
		lua_pushstring(L, fd.cFileName);
		lua_rawseti(L, -2, ++n);
	} while (FindNextFileA(h, &fd));
	FindClose(h);
#endif
	return 1;
}

static int f_remove(lua_State *L)
{
	char out[1200];
	lua_pushboolean(L, remove(xi_host_path(luaL_checkstring(L, 1), out,
					       sizeof out)) == 0);
	return 1;
}

static const luaL_Reg FS[] = { { "path", f_path },     { "exists", f_exists },
			       { "is_dir", f_is_dir }, { "mkdir", f_mkdir },
			       { "list", f_list },     { "remove", f_remove },
			       { NULL, NULL } };

/* --- misc ----------------------------------------------------------------- */

static int x_log(lua_State *L)
{
	Addon *a = addon_of(L);
	xi_log("%s: %s", a ? a->name : "?", luaL_checkstring(L, 1));
	return 0;
}

static int x_error(lua_State *L)
{
	xi_addon_error(addon_of(L), luaL_optstring(L, 2, "handler"),
		       luaL_checkstring(L, 1));
	return 0;
}

/*
 * native.listen(name, on): whether the addon has handlers for an event (xi.lua
 * events).
 */
static int x_listen(lua_State *L)
{
	Addon *a = addon_of(L);
	if (a)
		xi_listen(a, luaL_checkstring(L, 1), lua_toboolean(L, 2));
	return 0;
}

static int x_clock(lua_State *L)
{
	lua_pushnumber(L, (double)rt_monotonic_ns() / 1e9);
	return 1;
}

static int x_time(lua_State *L)
{
	lua_pushnumber(L, (double)time(NULL));
	return 1;
}

static int x_simulation(lua_State *L)
{
	struct sim_clock *s = &frame_sim;
	const char *cmd = luaL_checkstring(L, 1);

	if (!s->fps)
		return luaL_error(L, "start with FFXI_TIME_SCALE");
	if (s->owned && strcmp(cmd, "time"))
		return luaL_error(L, "the group clock owns the simulation");
	if (!strcmp(cmd, "step")) {
		double n = luaL_checknumber(L, 2);

		if (!(n >= 1 && n <= 1000000) || n != (unsigned int)n)
			return luaL_error(L, "expected 1 to 1000000 frames");
		if (!sim_step(s, (unsigned int)n))
			return luaL_error(L, "step needs an idle paused world");
	} else if (!strcmp(cmd, "scale")) {
		double rate = luaL_checknumber(L, 2);

		if (!sim_rate(s, rate, rt_monotonic_ns()))
			return luaL_error(L,
					  "invalid rate or step in progress");
	} else if (strcmp(cmd, "time")) {
		return luaL_error(L, "unknown simulation command");
	}
	lua_createtable(L, 0, 8);
	lua_pushboolean(L, s->active);
	lua_setfield(L, -2, "active");
	lua_pushboolean(L, s->owned);
	lua_setfield(L, -2, "group");
	lua_pushnumber(L, s->rate);
	lua_setfield(L, -2, "scale");
	lua_pushnumber(L, s->resume);
	lua_setfield(L, -2, "resume_scale");
	lua_pushinteger(L, s->fps);
	lua_setfield(L, -2, "fps");
	lua_pushnumber(L, (double)s->frames);
	lua_setfield(L, -2, "frames");
	lua_pushnumber(L, (double)sim_elapsed_ms(s));
	lua_setfield(L, -2, "elapsed_ms");
	lua_pushinteger(L, s->pending);
	lua_setfield(L, -2, "pending");
	return 1;
}

/*
 * Open a web page in the player's browser when an addon asks. Never from the
 * harness: surveys run every addon's commands, and a wiki link would open the
 * browser each time.
 */
int xi_open_url(const char *url)
{
	if (xi_headless) {
		xi_log("open_url %s: not opened (harness)", url);
		return 1;
	}
	return SDL_OpenURL(url);
}

static int x_open_url(lua_State *L)
{
	lua_pushboolean(L, xi_open_url(luaL_checkstring(L, 1)));
	return 1;
}

/*
 * Convert between Shift-JIS (FFXI's text, with its colour and auto-translate
 * codes) and UTF-8, through the resource reader's CP932 table (res.c). No
 * iconv, so every host converts the same way.
 */
static int x_sjis_to_utf8(lua_State *L)
{
	size_t n;
	const char *s = luaL_checklstring(L, 1, &n);
	int flags = (int)luaL_optnumber(L, 2, RES_UTF8_KEEP_CODES);
	size_t cap = n * 3 + 16;
	char *out = (char *)malloc(cap);
	size_t w = res_utf8(s, n, out, cap, flags);
	if (w >= cap) /* auto-translate phrases grow more than three times */
	{
		free(out);
		cap = w + 1;
		out = (char *)malloc(cap);
		w = res_utf8(s, n, out, cap, flags);
	}
	lua_pushlstring(L, out, w < cap ? w : cap - 1);
	free(out);
	return 1;
}

static int x_utf8_to_sjis(lua_State *L)
{
	/* (r17m) the one converter (res.c res_sjis_from_utf8): an emoji as '?', iOS's smart quotes plain, never raw UTF-8 */
	size_t n;
	const char *s = luaL_checklstring(L, 1, &n);
	char small[512];
	size_t need = n * 2 + 1;
	char *out = need <= sizeof small ? small : (char *)malloc(need);
	if (!out)
		return luaL_error(L, "utf8_to_sjis: out of memory");
	size_t w = res_sjis_from_utf8(s, out, need);
	lua_pushlstring(L, out, w < need ? w : need - 1);
	if (out != small)
		free(out);
	return 1;
}

/* embedded(name): the source of host/addons/lua/<name>.lua, or nil */
static int x_embedded(lua_State *L)
{
	size_t n;
	const char *s = xi_embedded(luaL_checkstring(L, 1), &n);
	if (!s)
		return lua_pushnil(L), 1;
	lua_pushlstring(L, s, n);
	return 1;
}

static const luaL_Reg MISC[] = { { "log", x_log },
				 { "embedded", x_embedded },
				 { "error", x_error },
				 { "listen", x_listen },
				 { "clock", x_clock },
				 { "time", x_time },
				 { "open_url", x_open_url },
				 { "sjis_to_utf8", x_sjis_to_utf8 },
				 { "utf8_to_sjis", x_utf8_to_sjis },
				 { NULL, NULL } };

/* --- the touch panel (gui.cpp): the band between the game and the touch pad -------------------- */

static int
pn_page(lua_State *
		L) /* (name, order, on): add or remove one of this addon's pages */
{
	const char *name = luaL_checkstring(L, 1);
	int order = (int)luaL_optinteger(L, 2, 100);
	int on = lua_isnoneornil(L, 3) ? 1 : lua_toboolean(L, 3);
	lua_pushboolean(L, xi_panel_page(addon_of(L), name, order, on));
	return 1;
}
static int pn_readout(
	lua_State *
		L) /* (on): this addon draws the readout box (portrait); whether the app has one */
{
	lua_pushboolean(L, xi_panel_readout(addon_of(L), lua_toboolean(L, 1)));
	return 1;
}
static int
pn_slot(lua_State *
		L) /* (kind 'strip' | 'toast', h): this addon draws it, h points tall; 0 none */
{
	const char *k = luaL_checkstring(L, 1);
	lua_pushboolean(L,
			xi_panel_slot(addon_of(L), !strcmp(k, "toast") ? 1 : 0,
				      (int)luaL_optinteger(L, 2, 0)));
	return 1;
}
static int pn_current(lua_State *L)
{
	lua_pushstring(L, xi_panel_current());
	return 1;
}
static int pn_select(lua_State *L)
{
	lua_pushboolean(L, xi_panel_select(luaL_checkstring(L, 1)));
	return 1;
}
static int
pn_expand(lua_State *L) /* (on): the band over the game too, for a full view */
{
	xi_panel_expand(lua_toboolean(L, 1));
	return 0;
}
static int pn_expanded(
	lua_State *
		L) /* (): whether the band is over the game now (the host may lower it: Full UI) */
{
	lua_pushboolean(L, xi_panel_expanded());
	return 1;
}
static int pn_readout_card(
	lua_State *
		L) /* (on): the readout draws its own card in Full UI's iOS look (none from the host) */
{
	xi_panel_set_readout_card(lua_toboolean(L, 1));
	return 0;
}
static int pn_safe_top(
	lua_State *
		L) /* (): the window's safe area's top, points (0 none known): under the status bar */
{
	lua_pushnumber(L, xi_panel_safe_top());
	return 1;
}
/* (fixes 12-11, Onzozo: "I expected the chat float to be left aligned with the left edge of the screen") turned, which side
 * the top of the phone (its island, its camera) is on: 'left', 'right', or nil (upright, unknown). The safe area is the
 * same on both sides, so the layout kept off both; the side away from the island can use its edge. SDL's iOS map:
 * UIInterfaceOrientationLandscapeRight (the phone's top on the left) = SDL_ORIENTATION_LANDSCAPE. Read only. */
static int pn_island_side(lua_State *L)
{
	SDL_DisplayOrientation o =
		SDL_GetCurrentDisplayOrientation(SDL_GetPrimaryDisplay());
	if (o == SDL_ORIENTATION_LANDSCAPE)
		lua_pushstring(L, "left");
	else if (o == SDL_ORIENTATION_LANDSCAPE_FLIPPED)
		lua_pushstring(L, "right");
	else
		lua_pushnil(L);
	lua_pushinteger(L, (lua_Integer)o);
	return 2;
}
static int pn_avoid(
	lua_State *
		L) /* (): { {x, y, w, h}, ... } the pad's parts over the picture (landscape), points */
{
	lua_newtable(L);
	int n = 0;
	float r[4];
	for (int i = 0; i < 6; ++i)
		if (xi_panel_avoid(i, r)) {
			lua_newtable(L);
			for (int k = 0; k < 4; ++k)
				lua_pushnumber(L, r[k]),
					lua_rawseti(L, -2, k + 1);
			lua_rawseti(L, -2, ++n);
		}
	return 1;
}
/* (round 14) the drawer model: xi.panel.drawer([on [, open]]) asks for it (nil keeps either); returns up (the model is
 * laid out now), open, and the drawer's x, y, w, h in points (w 0 while shut), and on (wanted) */
static int pn_drawer(lua_State *L)
{
	int on = lua_isnoneornil(L, 1) ? -1 : lua_toboolean(L, 1);
	int open = lua_isnoneornil(L, 2) ? -1 : lua_toboolean(L, 2);
	xi_panel_drawer_beat();
	if (on >= 0 || open >= 0)
		xi_panel_drawer_set(on, open);
	int won = 0, wopen = 0;
	xi_panel_drawer_get(&won, &wopen);
	float r[4] = { 0, 0, 0, 0 };
	int up = xi_panel_drawer_up(r);
	lua_pushboolean(L, up);
	lua_pushboolean(L, wopen);
	for (int k = 0; k < 4; ++k)
		lua_pushnumber(L, r[k]);
	lua_pushboolean(L, won);
	return 7;
}
static int pn_floating(
	lua_State *
		L) /* (): Full UI's floating layout is up (the panel over the picture) */
{
	lua_pushboolean(L, xi_panel_float());
	return 1;
}
static int pn_dual(lua_State *L) /* (): the panel has a screen of its own */
{
#ifdef __ANDROID__
	extern int touch_dual_on(void); /* touch.c */
	lua_pushboolean(L, touch_dual_on());
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
static int pn_dual_edit(lua_State *L) /* (): the sheet asked for the editor */
{
#ifdef __ANDROID__
	extern int touch_dual_edit_take(void); /* touch.c */
	lua_pushboolean(L, touch_dual_edit_take());
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
static int pn_dual_gear(lua_State *L) /* (op): see touch_dual_gear */
{
#ifdef __ANDROID__
	extern int touch_dual_gear(int op); /* touch.c */
	lua_pushboolean(L, touch_dual_gear((int)luaL_optinteger(L, 1, 0)));
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
static int
pn_hits(lua_State *
		L) /* ({ {x, y, w, h}, ... }): where the floating elements are (points), their fingers the panel's */
{
	float r[64 * 4];
	int n = 0;
	if (lua_istable(L, 1))
		for (int i = 1; n < 64; ++i) {
			lua_rawgeti(L, 1, i);
			if (!lua_istable(L, -1)) {
				lua_pop(L, 1);
				break;
			}
			for (int k = 0; k < 4; ++k) {
				lua_rawgeti(L, -1, k + 1);
				r[n * 4 + k] = (float)lua_tonumber(L, -1);
				lua_pop(L, 1);
			}
			lua_pop(L, 1);
			++n;
		}
	xi_panel_set_hits(r, n);
	return 0;
}
static int pn_float_page(
	lua_State *
		L) /* (x, y, w, h [, s]) points, or (): the job's page floating there (drawn at
                                         * scale s, laid out at w / s x h / s), or not shown */
{
	xi_panel_set_float_page((float)luaL_optnumber(L, 1, 0),
				(float)luaL_optnumber(L, 2, 0),
				(float)luaL_optnumber(L, 3, 0),
				(float)luaL_optnumber(L, 4, 0),
				(float)luaL_optnumber(L, 5, 1));
	return 0;
}
static int
pn_font(lua_State *
		L) /* (weight 'regular' | 'semibold' | 'bold'): Full UI's font of that weight, or nil */
{
	const char *w = luaL_optstring(L, 1, "regular");
	int k = !strcmp(w, "bold") ? 2 : !strcmp(w, "semibold") ? 1 : 0;
	return xi_gui_lua_push_font(L, xi_panel_font(k));
}
static int pn_trusts(
	lua_State *
		L) /* ([on]): the Trusts view (the band the "Trusts" page alone); its state */
{
	if (!lua_isnoneornil(L, 1))
		xi_panel_set_trusts(lua_toboolean(L, 1));
	lua_pushboolean(L, xi_panel_trusts());
	return 1;
}
/* (list): the pad's utility row, up to four slots { label, cd (seconds), lit, warn }; a missing one is
 * drawn empty (dim). The row's taps come back through utility_events. */
void xi_panel_util_icon(int i, const char *path);
static int pn_utility(lua_State *L)
{
	for (int i = 0; i < 4; ++i) {
		int used = 0;
		const char *label = "";
		double cd = 0;
		int lit = 0, warn = 0;
		if (lua_istable(L, 1)) {
			lua_rawgeti(L, 1, i + 1);
			if (lua_istable(L, -1)) {
				used = 1;
				lua_getfield(L, -1, "label"),
					label = lua_isstring(L, -1) ?
							lua_tostring(L, -1) :
							"",
					lua_pop(L, 1);
				lua_getfield(L, -1, "cd"),
					cd = lua_isnumber(L, -1) ?
						     lua_tonumber(L, -1) :
						     0,
					lua_pop(L, 1);
				lua_getfield(L, -1, "lit"),
					lit = lua_toboolean(L, -1),
					lua_pop(L, 1);
				lua_getfield(L, -1, "warn"),
					warn = lua_toboolean(L, -1),
					lua_pop(L, 1);
				xi_panel_util_set(i, label, (float)cd, lit,
						  warn, 1);
				/* (matte) icon: a round picture's path under the addons folder, without ".png" (the
                                 * matte pad's quick keys draw it); none: the key's own by its label, if any */
				lua_getfield(L, -1, "icon"),
					xi_panel_util_icon(i, lua_isstring(L, -1) ? lua_tostring(L, -1) : ""),
					lua_pop(L, 1);
			}
			lua_pop(L, 1);
		}
		if (!used)
			xi_panel_util_set(i, "", 0, 0, 0, 0), xi_panel_util_icon(i, "");
	}
	/* run = { lit }: the addon takes Run (a held Run comes as slot 0's "run", the stick's touch while it
     * runs as "stop"), lit while it runs */
	int run_owned = 0, run_lit = 0;
	if (lua_istable(L, 1)) {
		lua_getfield(L, 1, "run");
		if (lua_istable(L, -1))
			run_owned = 1, lua_getfield(L, -1, "lit"),
			run_lit = lua_toboolean(L, -1), lua_pop(L, 1);
		lua_pop(L, 1);
	}
	xi_panel_util_run_set(run_owned, run_lit);
	return 0;
}
/* (): the taps on the utility row since the last call: { { slot = 1..4, kind = 'tap' | 'hold' }, { slot = 0,
 * kind = 'mount' } ... } */
/* (round 14) the drawer model has no utility row: the band's Utility group reads the slots the utility addon filled
 * (xi.panel.utility_slots() -> { { label, cd, lit, warn } x4, run = lit or nil }) and presses them as the row's pills
 * did (xi.panel.utility_press(slot, kind): slot 1-4 'tap' / 'hold', 0 'run' / 'mount') - the addon's own events */
static int pn_utility_slots(lua_State *L)
{
	lua_newtable(L);
	for (int i = 0; i < 4; ++i) {
		char lab[32] = "";
		float cd = 0;
		int lit = 0, warn = 0;
		if (!xi_panel_util_get(i, lab, sizeof lab, &cd, &lit, &warn))
			continue;
		lua_newtable(L);
		lua_pushstring(L, lab), lua_setfield(L, -2, "label");
		lua_pushnumber(L, cd), lua_setfield(L, -2, "cd");
		lua_pushboolean(L, lit), lua_setfield(L, -2, "lit");
		lua_pushboolean(L, warn), lua_setfield(L, -2, "warn");
		lua_rawseti(L, -2, i + 1);
	}
	int run_lit = 0;
	if (xi_panel_util_run_get(&run_lit))
		lua_pushboolean(L, run_lit), lua_setfield(L, -2, "run");
	return 1;
}
static int pn_utility_press(lua_State *L)
{
	int slot = (int)luaL_checkinteger(L, 1);
	const char *k = luaL_optstring(L, 2, "tap");
	int kind = !strcmp(k, "hold")  ? 2 :
		   !strcmp(k, "mount") ? 3 :
		   !strcmp(k, "run")   ? 4 :
					 1;
	if (slot < 0 || slot > 4)
		return 0;
	xi_panel_util_event(slot, kind);
	return 0;
}
static int pn_utility_events(lua_State *L)
{
	lua_newtable(L);
	int n = 0, slot = 0, kind = 0;
	while (xi_panel_util_pop(&slot, &kind)) {
		lua_newtable(L);
		lua_pushinteger(L, slot), lua_setfield(L, -2, "slot");
		lua_pushstring(L, kind == 2 ? "hold" :
				  kind == 3 ? "mount" :
				  kind == 4 ? "run" :
				  kind == 5 ? "stop" :
					      "tap"),
			lua_setfield(L, -2, "kind");
		lua_rawseti(L, -2, ++n);
	}
	return 1;
}
/* (visuals) glass(x, y, w, h, r [, a]) -> taken: the picture under the rect blurred this frame (the floating layout's
 * panels); glass_style(blur_pt, saturation, brightness [, on]); glass_live() -> the host draws it (iOS, on) */
static int pn_glass(lua_State *L)
{
	lua_pushboolean(L, xi_panel_glass((float)luaL_checknumber(L, 1),
					  (float)luaL_checknumber(L, 2),
					  (float)luaL_checknumber(L, 3),
					  (float)luaL_checknumber(L, 4),
					  (float)luaL_optnumber(L, 5, 0),
					  (float)luaL_optnumber(L, 6, 1)));
	return 1;
}
static int pn_glass_style(lua_State *L)
{
	xi_panel_glass_style((float)luaL_checknumber(L, 1),
			     (float)luaL_optnumber(L, 2, 1.9),
			     (float)luaL_optnumber(L, 3, 0.92),
			     lua_isnoneornil(L, 4) ? 1 : lua_toboolean(L, 4));
	return 0;
}
static int pn_talk_bubble(
	lua_State *
		L) /* (showcase) xi.panel.talk_bubble(on): /fullui bubble on | off */
{
	modern_fullui_bubble(lua_toboolean(L, 1));
	return 0;
}
static int pn_game_parts(
	lua_State *
		L) /* (toggles) xi.panel.game_parts(mask): the game's own HUD windows drawn (Layout > Customize) */
{
	modern_fullui_game_parts((int)luaL_optinteger(L, 1, 0));
	return 0;
}
static int pn_frame_rate(
	lua_State *
		L) /* (12-11f) xi.panel.frame_rate(2 | 1 | nil): 30 / 60 fps, as Config > Modern > Frame Rate; returns the divisor */
{
	lua_pushinteger(
		L, modern_fullui_frame_rate((int)luaL_optinteger(L, 1, 0)));
	return 1;
}
static int pn_pad_skins(
	lua_State *
		L) /* (hot-strip) xi.panel.pad_skins(true | false | nil): job pad skins on / off (kept), nil asks; returns the setting */
{
	int set = lua_isnoneornil(L, 1) ?
			  -1 :
			  lua_toboolean(L, 1) && !(lua_isnumber(L, 1) &&
						   lua_tonumber(L, 1) == 0);
	lua_pushboolean(L, xi_gui_pad_skins(set));
	return 1;
}
static int pn_pad_look(
	lua_State *
		L) /* (matte) xi.panel.pad_look(true | false | nil): the matte black pad on / off (kept), nil asks; returns the setting */
{
	int set = lua_isnoneornil(L, 1) ?
			  -1 :
			  lua_toboolean(L, 1) && !(lua_isnumber(L, 1) &&
						   lua_tonumber(L, 1) == 0);
	lua_pushboolean(L, xi_gui_pad_look(set));
	return 1;
}
int xi_panel_strip_glass(void);
static int pn_strip_glass(lua_State *L)
{
	lua_pushboolean(L, xi_panel_strip_glass());
	return 1;
}
int xi_gui_status_bar_hide(int set);
static int pn_status_bar_hide(
	lua_State *
		L) /* (pill) xi.panel.status_bar_hide(true | false | nil): iOS's time and Wi-Fi pill hidden (kept), nil asks; the setting */
{
	int set = lua_isnoneornil(L, 1) ? -1 : lua_toboolean(L, 1);
	int hide = xi_gui_status_bar_hide(set);
#ifdef FFXI_IOS
	if (set >= 0) {
		extern void ios_native_status_bar_hide(int hide);
		ios_native_status_bar_hide(hide);
	}
#endif
	lua_pushboolean(L, hide);
	return 1;
}
static int pn_transition(
	lua_State *
		L) /* (hot-flap) xi.panel.transition('zoom' | 'fade' | 'none' | nil): a game menu session's transition (kept in transition.txt), nil asks; returns the setting's name */
{
	int set = -1;
	if (lua_type(L, 1) == LUA_TSTRING) {
		const char *v = lua_tostring(L, 1);
		set = !strcmp(v, "zoom") ? 0 :
		      !strcmp(v, "fade") ? 1 :
		      !strcmp(v, "none") ? 2 :
					   -1;
	}
	int st = modern_fullui_transition(set);
	lua_pushstring(L, st == 2 ? "none" : st == 1 ? "fade" : "zoom");
	return 1;
}
static int pn_game_parts_bits(
	lua_State *
		L) /* (12-11d) the parts this app can hand to the game: 1 log, 2 party, 4 target bar, 8 status icons, 32 talk */
{
	lua_pushinteger(L, 1 | 2 | 4 | 8 | 32);
	return 1;
}
static int pn_glass_live(lua_State *L)
{
	lua_pushboolean(L, xi_panel_glass_live());
	return 1;
}
static int pn_landscape(
	lua_State *L) /* (): the band is landscape's small panel (touch.c) */
{
	lua_pushboolean(L, xi_panel_land());
	return 1;
}
static int
pn_fan(lua_State *L) /* (): the band is landscape layout B's fans (touch.c) */
{
	lua_pushboolean(L, xi_panel_fan());
	return 1;
}
static int pn_land_strip(
	lua_State *
		L) /* (strip) (): the band is in Touch Controller's strip along the foot (touch.c) */
{
	lua_pushboolean(L, xi_panel_strip());
	return 1;
}
/* (strip) land_style(['strip' | 'classic']): Touch Controller turned, the strip along the foot (the default) or the layout
 * before it (layout B's discs and fans); kept by the app (Documents/touch-land.txt). Returns the style now. */
#ifdef FFXI_MOBILE
int touch_land_style(int set);
#endif
static int pn_land_style(lua_State *L)
{
#ifdef FFXI_MOBILE
	int set = -1;
	if (lua_gettop(L) >= 1 && lua_isstring(L, 1)) {
		const char *w = lua_tostring(L, 1);
		set = (w[0] == 'c' || w[0] == 'C') ? 0 : 1;
	}
	lua_pushstring(L, touch_land_style(set) ? "strip" : "classic");
#else
	lua_pushstring(L, "classic");
#endif
	return 1;
}
/* Sound reset: the output closed and opened again (iPhone: the audio session let go and made active
 * again first, ios_hinge.m); the Utility menu's Sound reset does the same */
#if defined(FFXI_IOS)
void ios_audio_reset(const char *why);
#endif
void xi_sound_reset(const char *why)
{
#if defined(FFXI_IOS)
	ios_audio_reset(why);
#else
	if (dsound_output_open())
		dsound_reset_output();
	(void)why;
#endif
}
static int pn_sound_reset(lua_State *L) /* (): the game's sound output reset */
{
	(void)L;
	xi_sound_reset("asked by an addon");
	return 0;
}
static int
pn_mute(lua_State *
		L) /* ([on]): the player's Mute, kept across launches; returns it */
{
	if (lua_gettop(L) >= 1 && !lua_isnil(L, 1))
		dsound_set_muted(lua_toboolean(L, 1));
	lua_pushboolean(L, dsound_muted());
	return 1;
}
static int
pn_art(lua_State *
	       L) /* (name): the app's picture (assets/crystal/<name>.png): texture id, w, h; or nil */
{
	int w = 0, h = 0;
	uint32_t id = xi_gui_art(luaL_checkstring(L, 1), &w, &h);
	if (!id)
		return 0;
	lua_pushinteger(L, (lua_Integer)id);
	lua_pushinteger(L, w);
	lua_pushinteger(L, h);
	return 3;
}
static int pn_set_skin(
	lua_State *
		L) /* (set): the band's and the pad's pictures from a job's skin ("WAR",
                                        crystal/WAR/) or the app's own ("crystal"); true, or false for any other name */
{
	lua_pushboolean(L, xi_gui_set_skin(luaL_checkstring(L, 1)));
	return 1;
}
static int
pn_skin(lua_State *
		L) /* (): the skin's name ("crystal" or a job's) and its generation, which
                                    goes up at each change (a cache of xi.panel.art's ids is stale when it does) */
{
	int gen = 0;
	lua_pushstring(L, xi_gui_skin(&gen));
	lua_pushinteger(L, gen);
	return 2;
}
/* (modes) game_mode(on): Game mode, nothing of ours drawn (touch.c); game_mode() -> on. ui_mode_pending() -> the mode
 * the host's own sheet picked ('touch' | 'pad' | 'game', once; Lua saves it) or nil. status_bar() -> x y w h of iOS's
 * status bar in the layer's points, or nil (hidden, unknown, not a phone) */
#ifdef FFXI_MOBILE
int touch_game_mode(void);
void touch_game_mode_set(int on);
#endif
const char *modern_ui_mode_pending(void); /* modern.c */
#ifdef FFXI_IOS
void ios_native_status_bar(float out[4]);
#endif
static int pn_game_mode(lua_State *L)
{
#ifdef FFXI_MOBILE
	if (lua_gettop(L) >= 1)
		touch_game_mode_set(lua_toboolean(L, 1));
	lua_pushboolean(L, touch_game_mode());
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
/* (Kraken UI) mode_menu([who]) -> shown: the one mode menu (touch.c touch_mode_menu, iOS's sheet); false where the
 * app has no sheet (the Mac: the caller lists /ui's words instead) */
#ifdef FFXI_MOBILE
void touch_mode_menu(const char *who);
#endif
static int pn_mode_menu(lua_State *L)
{
#ifdef FFXI_IOS
	touch_mode_menu(luaL_optstring(L, 1, "Full UI"));
	lua_pushboolean(L, 1);
#else
	lua_pushboolean(L, 0);
#endif
	return 1;
}
static int pn_ui_mode_pending(lua_State *L)
{
	const char *m = modern_ui_mode_pending();
	if (m)
		lua_pushstring(L, m);
	else
		lua_pushnil(L);
	return 1;
}
static int pn_status_bar(lua_State *L)
{
#ifdef FFXI_IOS
	float r[4];
	ios_native_status_bar(r);
	if (r[2] > 0 && r[3] > 0) {
		for (int i = 0; i < 4; ++i)
			lua_pushnumber(L, r[i]);
		return 4;
	}
#endif
	lua_pushnil(L);
	return 1;
}
static const luaL_Reg PANEL[] = { { "native_page", pn_page },
				  { "current", pn_current },
				  { "select", pn_select },
				  { "expand", pn_expand },
				  { "expanded", pn_expanded },
				  { "floating", pn_floating },
				  { "dual", pn_dual },
				  { "dual_edit", pn_dual_edit },
				  { "dual_gear", pn_dual_gear },
				  { "drawer", pn_drawer },
				  { "safe_top", pn_safe_top },
				  { "avoid", pn_avoid },
				  { "island_side", pn_island_side },
				  { "readout_card", pn_readout_card },
				  { "hits", pn_hits },
				  { "float_page", pn_float_page },
				  { "trusts", pn_trusts },
				  { "art", pn_art },
				  { "utility", pn_utility },
				  { "utility_events", pn_utility_events },
				  { "utility_slots", pn_utility_slots },
				  { "utility_press", pn_utility_press },
				  { "landscape", pn_landscape },
				  { "fan", pn_fan },
				  { "land_strip", pn_land_strip },
				  { "land_style", pn_land_style },
				  { "native_readout", pn_readout },
				  { "native_slot", pn_slot },
				  { "sound_reset", pn_sound_reset },
				  { "mute", pn_mute },
				  { "set_skin", pn_set_skin },
				  { "skin", pn_skin },
				  { "font", pn_font },
				  { "glass", pn_glass },
				  { "glass_style", pn_glass_style },
				  { "talk_bubble", pn_talk_bubble },
				  { "game_parts", pn_game_parts },
				  { "game_parts_bits", pn_game_parts_bits },
				  { "frame_rate", pn_frame_rate },
				  { "pad_skins", pn_pad_skins },
				  { "pad_look", pn_pad_look },
				  { "status_bar_hide", pn_status_bar_hide },
				  { "strip_glass", pn_strip_glass },
				  { "transition", pn_transition },
				  { "glass_live", pn_glass_live },
				  { "game_mode", pn_game_mode },
				  { "ui_mode_pending", pn_ui_mode_pending },
				  { "mode_menu", pn_mode_menu },
				  { "status_bar", pn_status_bar },
				  { NULL, NULL } };

/*
 * The DLLs whose ffi.load is the host's own exports, as a set of names
 * without ".dll" (shims.json and the built mods', by tools/mods.py).
 */
static void ffi_dlls(lua_State *L)
{
	static const char *const DLLS[] = {
#include "xi_host_dlls.inc"
		NULL,
	};

	lua_newtable(L);
	for (int i = 0; DLLS[i]; ++i) {
		lua_pushboolean(L, 1);
		lua_setfield(L, -2, DLLS[i]);
	}
}

static void sub(lua_State *L, const char *name, const luaL_Reg *fns)
{
	lua_newtable(L);
	luaL_register(L, NULL, fns);
	lua_setfield(L, -2, name);
}

void xi_lua_open(lua_State *L, Addon *a)
{
	lua_pushlightuserdata(L, a);
	lua_setfield(L, LUA_REGISTRYINDEX, "xi.addon");
	lua_newtable(L);
	luaL_register(L, NULL, MISC);
	if (!strcmp(a->name, "control")) {
		lua_pushcfunction(L, x_simulation);
		lua_setfield(L, -2, "simulation");
	}
	sub(L, "memory", MEMORY);
	sub(L, "chat", CHAT);
	sub(L, "ui", UI);
	sub(L, "packets", PACKETS);
	sub(L, "input", INPUT_FNS);
	sub(L, "addons", ADDONS);
	sub(L, "fs", FS);
	sub(L, "panel", PANEL);
	ffi_dlls(L);
	lua_setfield(L, -2, "ffi_dlls");
	xi_windower_open(L), lua_setfield(L, -2, "windower_native");
	xi_game_open(L);
	lua_pushcfunction(L, g_quest_log),
		lua_setfield(L, -2, "quest_log"); /* (r17f3) host ask 3 */
	lua_pushcfunction(L, g_currencies), lua_setfield(L, -2, "currencies");
	lua_pushcfunction(L, g_roe),
		lua_setfield(
			L, -2,
			"roe"); /* (12-11e) Records of Eminence packets, raw */
	lua_setfield(L, -2, "game");
	xi_res_open(L);
	lua_setfield(L, -2, "res");
	xi_ashita_open(L),
		lua_setfield(L, -2, "ashita_native"); /* ashita_native.c */
	/* paths */
	lua_newtable(L);
	lua_pushstring(L, xi_data_dir());
	lua_setfield(L, -2, "data");
	lua_pushstring(L, xi_game_dir());
	lua_setfield(L, -2, "game");
	for (int k = 0; k < XI_KINDS; ++k) {
		lua_pushstring(L, xi_kind_root(k));
		lua_setfield(L, -2, xi_kind_name[k]);
	}
	lua_setfield(L, -2, "paths");
	lua_pushstring(L, FFXI_BUILD);
	lua_setfield(L, -2, "build");
	xi_d3d_ffi_open(L); /* xi.d3d8_device and ffi.C (d3d_ffi.c) */
}
