// (r17m) Full UI's CJK fallback, measured with the build's own ImGui 1.92 (dynamic glyphs, stb_truetype): Helvetica
// Neue (what the phone loads for Full UI) with Hiragino Sans merged after it from a mapped file, the way gui.cpp
// xi_panel_font does it. Prints the time to add the fonts, the atlas texture size before and after drawing Japanese at
// the sizes Full UI uses, the glyphs baked, and whether each sample character has a real glyph (not the fallback '?').
//   c++ -std=c++17 -O1 -Ithird_party/imgui tests/cjk_font_test.cpp third_party/imgui/imgui*.cpp -o build/cjk_font_test
//   build/cjk_font_test "<base.ttc>" <face> "<cjk.ttc>" <face>
#include "imgui.h"
#include "imgui_internal.h"
#include <chrono>
#include <cstdio>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static void* map_file(const char* p, size_t* n)
{
    int fd = open(p, O_RDONLY);
    if (fd < 0) return nullptr;
    struct stat st;
    fstat(fd, &st);
    void* m = mmap(nullptr, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    *n = (size_t)st.st_size;
    return m == MAP_FAILED ? nullptr : m;
}
static double ms(std::chrono::steady_clock::time_point a) { return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - a).count(); }

int main(int argc, char** argv)
{
    if (argc < 5) return 2;
    ImGui::CreateContext();
    ImGuiIO& io = ImGui::GetIO();
    io.BackendFlags |= ImGuiBackendFlags_RendererHasTextures | ImGuiBackendFlags_RendererHasVtxOffset;
    io.DisplaySize = ImVec2(1290, 2796);
    auto t0 = std::chrono::steady_clock::now();
    ImFontConfig cfg;
    cfg.OversampleH = 2;
    cfg.FontNo = atoi(argv[2]);
    ImFont* f = io.Fonts->AddFontFromFileTTF(argv[1], 18.0f, &cfg);
    double t_base = ms(t0);
    size_t n = 0;
    auto t1 = std::chrono::steady_clock::now();
    void* data = map_file(argv[3], &n);
    ImFontConfig mc;
    mc.MergeMode = true;
    mc.FontDataOwnedByAtlas = false;
    mc.OversampleH = 1;
    mc.FontNo = atoi(argv[4]);
    ImFont* m = data ? io.Fonts->AddFontFromMemoryTTF(data, (int)n, 18.0f, &mc) : nullptr;
    double t_cjk = ms(t1);
    printf("base font %s in %.1f ms; CJK %s (%.1f MB mapped) merged in %.1f ms\n", f ? "loaded" : "FAILED", t_base, m ? "ok" : "FAILED", n / 1048576.0, t_cjk);
    const char* samples[] = { "\xe3\x81\x93\xe3\x82\x93\xe3\x81\xab\xe3\x81\xa1\xe3\x81\xaf", /* こんにちは */
        "\xe3\x82\xab\xe3\x82\xbf\xe3\x82\xab\xe3\x83\x8a", /* カタカナ */ "\xef\xbd\xb6\xef\xbe\x80\xef\xbd\xb6\xef\xbe\x85", /* ｶﾀｶﾅ */
        "\xe6\xbc\xa2\xe5\xad\x97\xe9\xbe\x8d\xe9\xac\xb1", /* 漢字龍鬱 */ "\xe3\x80\x8c\xe3\x80\x81\xe3\x80\x82\xe3\x80\x8d\xe3\x83\xbc", /* 「、。」ー */ "Hello" };
    float sizes[] = { 11, 12, 13, 15, 17, 20 };
    int tex_w0 = io.Fonts->TexData ? io.Fonts->TexData->Width : 0, tex_h0 = io.Fonts->TexData ? io.Fonts->TexData->Height : 0;
    auto t2 = std::chrono::steady_clock::now();
    double worst = 0;
    // a chat page's worth of Japanese: 40 lines of 24 distinct-ish characters, at every size, over 3 frames
    for (int frame = 0; frame < 3; ++frame)
    {
        auto tf = std::chrono::steady_clock::now();
        io.DeltaTime = 1 / 60.f;
        ImGui::NewFrame();
        ImDrawList* dl = ImGui::GetForegroundDrawList();
        for (float s : sizes)
            for (const char* t : samples)
                dl->AddText(f, s * 3, ImVec2(10, 10), 0xffffffff, t);
        // 960 common kanji in a row (CJK block from U+4E00, every 7th): a heavy chat page
        for (int i = 0; i < 960; ++i)
        {
            unsigned cp = 0x4E00 + i * 7;
            char u[4] = { (char)(0xE0 | (cp >> 12)), (char)(0x80 | ((cp >> 6) & 63)), (char)(0x80 | (cp & 63)), 0 };
            dl->AddText(f, 15 * 3, ImVec2(10, 40), 0xffffffff, u);
        }
        ImGui::Render();
        // the backend's part: textures the atlas asks for are 'created' (we only mark them done)
        for (ImTextureData* td : ImGui::GetPlatformIO().Textures)
            if (td->Status == ImTextureStatus_WantCreate || td->Status == ImTextureStatus_WantUpdates) td->SetStatus(ImTextureStatus_OK);
            else if (td->Status == ImTextureStatus_WantDestroy) td->SetStatus(ImTextureStatus_Destroyed);
        double t = ms(tf);
        if (t > worst) worst = t;
    }
    double t_draw = ms(t2);
    ImFontBaked* b = f->GetFontBaked(15 * 3);
    int missing = 0, total = 0;
    for (const char* t : samples)
    {
        const char* p = t;
        while (*p)
        {
            unsigned c;
            p += ImTextCharFromUtf8(&c, p, nullptr);
            ++total;
            if (!b->FindGlyphNoFallback((ImWchar)c)) ++missing, printf("  no glyph for U+%04X\n", c);
        }
    }
    ImTextureData* td = io.Fonts->TexData;
    printf("atlas: %dx%d before drawing, %dx%d after (%.1f MB RGBA32 / %.1f MB alpha8); first-use frames %.1f ms in all, worst %.1f ms\n",
        tex_w0, tex_h0, td->Width, td->Height, td->Width * td->Height * 4 / 1048576.0, td->Width * td->Height / 1048576.0, t_draw, worst);
    printf("samples: %d of %d characters have a real glyph\n", total - missing, total);
    // a picture: one mixed line at Full UI's 17 pt (x3), its quads rasterised from the atlas (text quads are axis-aligned)
    if (argc > 5)
    {
        io.DeltaTime = 1 / 60.f;
        ImGui::NewFrame();
        ImDrawList* dl = ImGui::GetForegroundDrawList();
        dl->AddText(f, 17 * 3, ImVec2(8, 8), 0xffffffff, "Tell Kenji>> \xe3\x81\x93\xe3\x82\x93\xe3\x81\xab\xe3\x81\xa1\xe3\x81\xaf\xe3\x80\x81\xe6\xbc\xa2\xe5\xad\x97 \xef\xbd\xb6\xef\xbe\x80\xef\xbd\xb6\xef\xbe\x85 Lv99 {Hello!}");
        dl->AddText(f, 13 * 3, ImVec2(8, 80), 0xffffffff, "You obtain a \xe3\x83\x9d\xe3\x83\xbc\xe3\x82\xb7\xe3\x83\xa7\xe3\x83\xb3 (Potion). gjpqy");
        ImGui::Render();
        for (ImTextureData* t2 : ImGui::GetPlatformIO().Textures)
            if (t2->Status != ImTextureStatus_OK && t2->Status != ImTextureStatus_Destroyed) t2->SetStatus(ImTextureStatus_OK);
        ImTextureData* tx = io.Fonts->TexData;
        const int W = 1100, H = 140;
        static unsigned char img[W * H];
        ImDrawData* dd = ImGui::GetDrawData();
        for (ImDrawList* l : dd->CmdLists)
            for (int i = 0; i + 3 < l->VtxBuffer.Size; i += 4)
            {
                ImDrawVert* v = &l->VtxBuffer[i];
                float x0 = v[0].pos.x, y0 = v[0].pos.y, x1 = v[2].pos.x, y1 = v[2].pos.y;
                float u0 = v[0].uv.x, v0 = v[0].uv.y, u1 = v[2].uv.x, v1 = v[2].uv.y;
                for (int y = (int)y0; y < (int)y1 && y < H; ++y)
                    for (int x = (int)x0; x < (int)x1 && x < W; ++x)
                    {
                        if (x < 0 || y < 0) continue;
                        float u = u0 + (u1 - u0) * ((x + 0.5f - x0) / (x1 - x0)), vv = v0 + (v1 - v0) * ((y + 0.5f - y0) / (y1 - y0));
                        int tx_ = (int)(u * tx->Width), ty_ = (int)(vv * tx->Height);
                        if (tx_ < 0 || ty_ < 0 || tx_ >= tx->Width || ty_ >= tx->Height) continue;
                        unsigned char a = tx->Format == ImTextureFormat_RGBA32 ? tx->Pixels[(ty_ * tx->Width + tx_) * 4 + 3] : tx->Pixels[ty_ * tx->Width + tx_];
                        if (a > img[y * W + x]) img[y * W + x] = a;
                    }
            }
        FILE* fp = fopen(argv[5], "wb");
        fprintf(fp, "P5 %d %d 255\n", W, H);
        fwrite(img, 1, sizeof img, fp);
        fclose(fp);
    }
    ImGui::DestroyContext();
    return missing ? 1 : 0;
}
