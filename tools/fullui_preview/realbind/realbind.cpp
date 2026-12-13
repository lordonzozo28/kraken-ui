/* realbind: Full UI's previews on the REAL ImGui Lua binding (round 12, the test doubles' fidelity).
 *
 * The previews (run.lua) draw the staged addon on a mock of imgui; three phone-only failures in a row came from
 * where the mock and the real binding differ (an ImVec2 object for a size, the first control created under a
 * finger taking the press, ...). This host runs Lua with the app's own binding (host/addons/gui_lua.cpp, the
 * phone's Ashita libs/imgui.lua over it) and a real ImGui frame shaped as gui.cpp's floating layer
 * (##xi_panel > ##xi_panel_strip, the job's page a sibling child after it), then runs a Lua driver:
 *   realbind.lua: the contract (each imgui call the staged libs make, with their argument shapes, and what it
 *   returns compared with the mock's), ImGui's real press order for overlapping zones / a child over the strip,
 *   and run.lua's every state with each draw call also made on the real draw list (REALBIND mode).
 *
 * Build (from the repo root; build/third_party/{imgui,luajit}.a as tests/imgui_lua_test.cpp says):
 *   clang++ -std=c++17 -O1 -Ithird_party/imgui -Ithird_party/luajit/src -Ihost/addons \
 *     '-DIMGUI_USER_CONFIG="../../host/addons/imconfig_xi.h"' tools/fullui_preview/realbind/realbind.cpp \
 *     host/addons/gui_lua.cpp build/third_party/imgui.a build/third_party/luajit.a -o build/realbind
 * Run: build/realbind tools/fullui_preview/realbind/realbind.lua <kraken-ui/ashita> <phone libs dir> <rec dir>
 * Preview tooling only; nothing here is installed on the phone. */
#include "gui_lua.h"

extern "C" {
#include "lauxlib.h"
#include "lua.h"
#include "lualib.h"
}

#include "imgui.h"
#include "imgui_internal.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vector>

static int g_in_frame, g_in_layer, g_asserts;
extern "C" int xi_gui_in_frame(void) { return g_in_frame; }
extern "C" char* xi_host_path(const char* in, char* out, size_t n) /* (the binding's AddFontFromFileTTF: never called here) */
{
    snprintf(out, n, "%s", in);
    return out;
}
extern "C" void xi_imgui_assert(const char* expr, const char* file, int line)
{
    if (++g_asserts <= 40)
        fprintf(stderr, "  imgui assert: %s (%s:%d)\n", expr, strrchr(file, '/') ? strrchr(file, '/') + 1 : file, line);
}

static ImGuiErrorRecoveryState g_recover;
static float g_w = 669, g_h = 951;

static void end_layer()
{
    if (!g_in_layer)
        return;
    if (g_in_layer == 1) /* the strip's child still open */
        ImGui::EndChild(), ImGui::PopStyleVar();
    ImGui::End();
    g_in_layer = 0;
}

static void end_frame()
{
    if (!g_in_frame)
        return;
    end_layer();
    ImGui::ErrorRecoveryTryToRecoverState(&g_recover);
    g_in_frame = 0;
    ImGui::Render();
    ImDrawData* dd = ImGui::GetDrawData();
    if (dd && dd->Textures)
        for (ImTextureData* td : *dd->Textures)
        {
            if (td->Status == ImTextureStatus_WantCreate)
                td->SetTexID((ImTextureID)(uintptr_t)td->UniqueID + 1), td->SetStatus(ImTextureStatus_OK);
            else if (td->Status == ImTextureStatus_WantUpdates)
                td->SetStatus(ImTextureStatus_OK);
            else if (td->Status == ImTextureStatus_WantDestroy)
                td->SetTexID(ImTextureID_Invalid), td->SetStatus(ImTextureStatus_Destroyed);
        }
}

struct Touch { int kind; float x, y; };
static std::vector<Touch> g_touch;
/* XI_TOUCH(kind, x, y): a finger as touch.c hands it to gui.cpp (xi_panel_touch: 1 down, 0 moved, 2 up), queued
 * for the next XI_FRAME(w, h, true) */
static int l_touch(lua_State* L)
{
    g_touch.push_back(Touch{ (int)luaL_checkinteger(L, 1), (float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3) });
    return 0;
}

/* XI_FRAME(w, h [, mx, my, down]): the last frame ended, a new one begun (the mouse where given, else away) and
 * gui.cpp's floating layer opened: ##xi_panel (the screen, no background) > ##xi_panel_strip (no padding) */
static int l_frame(lua_State* L)
{
    end_frame();
    g_w = (float)luaL_optnumber(L, 1, 669), g_h = (float)luaL_optnumber(L, 2, 951);
    ImGuiIO& io = ImGui::GetIO();
    io.DisplaySize = ImVec2(g_w, g_h);
    io.DeltaTime = 1.0f / 60.0f;
    if (lua_isnumber(L, 3))
    {
        io.AddMousePosEvent((float)lua_tonumber(L, 3), (float)lua_tonumber(L, 4));
        io.AddMouseButtonEvent(0, lua_toboolean(L, 5) != 0);
    }
    else if (!lua_isnil(L, 3) && !lua_isnone(L, 3) && lua_toboolean(L, 3))
    {
        /* (round 13) touch: gui.cpp xi_panel_frame's own sequence - the fingers queued since the last frame (XI_TOUCH),
         * each a TouchScreen source, its position, down / up; the frame after a lift the mouse goes away */
        static int lifted;
        if (lifted)
            io.AddMousePosEvent(-FLT_MAX, -FLT_MAX), lifted = 0;
        for (const Touch& t : g_touch)
        {
            io.AddMouseSourceEvent(ImGuiMouseSource_TouchScreen);
            io.AddMousePosEvent(t.x, t.y);
            if (t.kind == 1)
                io.AddMouseButtonEvent(0, true);
            else if (t.kind == 2)
                io.AddMouseButtonEvent(0, false), lifted = 1;
        }
        g_touch.clear();
    }
    else
    {
        io.AddMousePosEvent(-FLT_MAX, -FLT_MAX);
        io.AddMouseButtonEvent(0, false);
    }
    ImGui::NewFrame();
    ImGui::ErrorRecoveryStoreState(&g_recover);
    g_in_frame = 1;
    ImGui::SetNextWindowPos(ImVec2(0, 0));
    ImGui::SetNextWindowSize(io.DisplaySize);
    ImGui::SetNextWindowBgAlpha(0.0f);
    ImGuiWindowFlags root = ImGuiWindowFlags_NoDecoration | ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoSavedSettings |
        ImGuiWindowFlags_NoBringToFrontOnFocus | ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse;
    ImGui::Begin("##xi_panel", NULL, root | ImGuiWindowFlags_NoBackground);
    ImGui::SetCursorScreenPos(ImVec2(0, 0));
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0, 0));
    float ph = lua_isnumber(L, 6) ? (float)lua_tonumber(L, 6) : g_h;
    ImGui::BeginChild("##xi_panel_strip", ImVec2(g_w, ph), ImGuiChildFlags_None,
        ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse | ImGuiWindowFlags_NoBackground);
    g_in_layer = 1;
    return 0;
}

/* XI_PAGE(x, y, w, h, fn): the job's page as gui.cpp makes it, a sibling child after the strip's, fn drawn in it */
static int l_page(lua_State* L)
{
    if (g_in_layer != 1)
        return 0;
    ImGui::EndChild(); /* the strip's */
    ImGui::PopStyleVar();
    g_in_layer = 2;
    ImGui::SetCursorScreenPos(ImVec2((float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2)));
    ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(6.0f, 6.0f));
    if (ImGui::BeginChild("##xi_panel_page", ImVec2((float)luaL_checknumber(L, 3), (float)luaL_checknumber(L, 4)),
            ImGuiChildFlags_AlwaysUseWindowPadding, ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse))
    {
        lua_pushvalue(L, 5);
        if (lua_pcall(L, 0, 0, 0) != 0)
            fprintf(stderr, "page: %s\n", lua_tostring(L, -1)), lua_pop(L, 1);
    }
    ImGui::EndChild();
    ImGui::PopStyleVar();
    return 0;
}

static int l_end(lua_State*)
{
    end_frame();
    return 0;
}

static int l_manager(lua_State* L)
{
    xi_gui_lua_push_manager(L);
    return 1;
}

static int l_font(lua_State* L)
{
    ImFont* f = ImGui::GetIO().Fonts->Fonts.Size > 0 ? ImGui::GetIO().Fonts->Fonts[0] : NULL;
    return xi_gui_lua_push_font(L, f);
}

static int l_asserts(lua_State* L)
{
    lua_pushinteger(L, g_asserts);
    return 1;
}

int main(int argc, char** argv)
{
    setvbuf(stdout, nullptr, _IONBF, 0);
    if (argc < 2)
    {
        fprintf(stderr, "usage: realbind driver.lua [args...]\n");
        return 2;
    }
    IMGUI_CHECKVERSION();
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.IniFilename = nullptr;
    io.BackendFlags |= ImGuiBackendFlags_RendererHasTextures | ImGuiBackendFlags_RendererHasVtxOffset;
    io.ConfigErrorRecovery = true;
    io.ConfigErrorRecoveryEnableAssert = false;
    io.ConfigErrorRecoveryEnableDebugLog = false;
    io.DisplaySize = ImVec2(g_w, g_h);
    io.Fonts->AddFontDefault();
    ImGui::StyleColorsDark();
    ImGui::NewFrame();
    g_in_frame = 1;
    ImGui::ErrorRecoveryStoreState(&g_recover);
    end_frame();

    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    lua_pushcfunction(L, l_manager), lua_setglobal(L, "XI_MANAGER");
    lua_pushcfunction(L, l_frame), lua_setglobal(L, "XI_FRAME");
    lua_pushcfunction(L, l_page), lua_setglobal(L, "XI_PAGE");
    lua_pushcfunction(L, l_touch), lua_setglobal(L, "XI_TOUCH");
    lua_pushcfunction(L, l_end), lua_setglobal(L, "XI_END");
    lua_pushcfunction(L, l_font), lua_setglobal(L, "XI_FONT");
    lua_pushcfunction(L, l_asserts), lua_setglobal(L, "XI_ASSERTS");
    lua_newtable(L);
    for (int i = 1; i < argc; ++i)
        lua_pushstring(L, argv[i]), lua_rawseti(L, -2, i - 1);
    lua_setglobal(L, "arg");
    int rc = 0;
    if (luaL_dofile(L, argv[1]) != 0)
    {
        fprintf(stderr, "realbind: %s\n", lua_tostring(L, -1));
        rc = 1;
    }
    else if (lua_isnumber(L, -1))
        rc = (int)lua_tonumber(L, -1);
    end_frame();
    if (g_asserts)
        fprintf(stderr, "realbind: %d ImGui assertions\n", g_asserts);
    return rc ? rc : (g_asserts ? 3 : 0);
}
