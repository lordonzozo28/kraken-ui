// resx: the host's own item reader (host/addons/res.c, res_lua.c) as a desktop tool, for tools/itemstats/export.lua.
// Preview tooling only (read-only on the client folder). Build from the checkout (paths as on this Mac):
//   cc -std=c11 -O1 -w -Ihost/addons -Iruntime -Iruntime/portable -I<luajit src> tools/itemstats/resx.c host/addons/res.c \
//     host/addons/res_lua.c runtime/portable/vfs.c runtime/portable/plat_posix.c <luajit.a> -o resx   (as check_text_codes.lua builds res.c)
// Run:   /tmp/resx "<FINAL FANTASY XI folder>" tools/itemstats/export.lua <out dir>   -> items.lua, augments.lua
#include <stdio.h>
#include <stdlib.h>
#include "lauxlib.h"
#include "lua.h"
#include "lualib.h"
#include "res.h"
int xi_res_open(lua_State* L);
int main(int argc, char** argv)
{
    res_init(argv[1], NULL, 0);
    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    xi_res_open(L);
    lua_setglobal(L, "res");
    if (luaL_loadfile(L, argv[2])) { fprintf(stderr, "%s\n", lua_tostring(L, -1)); return 1; }
    for (int i = 3; i < argc; ++i) lua_pushstring(L, argv[i]);
    if (lua_pcall(L, argc - 3, 0, 0)) { fprintf(stderr, "%s\n", lua_tostring(L, -1)); return 1; }
    return 0;
}
