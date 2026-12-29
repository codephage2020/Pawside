// Load the packaged resources through Windows Imaging Component without running
// the desktop UI, touching the user's preferences or claiming global hotkeys.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#define OEMRESOURCE
#include <windows.h>
#include <cstdio>
#include <cstring>
#include "../windows/src/sprites.hpp"
#include "../windows/src/pawcursor.hpp"

// Exercise the production loader without installing a single system cursor.
static bool verifyCursor(HMODULE app, int pet, int role, int index, int edge) {
    using namespace paws::cursor_detail;
    DWORD size = 0;
    const int id = 2000 + (pet * count + role) * 8 + index;
    const auto bytes = resource(app, RT_CURSOR, id, size);
    if (!bytes || size <= 4) return false;
    const Geometry expected{edge, edge, MAKEWORD(bytes[0], bytes[1]), MAKEWORD(bytes[2], bytes[3])};
    Cursor still;
    still.value = load(app, pet, role, edge, edge, false);
    Snapshot image;
    if (!still.value || !image.read(still.value) || !(image.geometry == expected) ||
        std::all_of(image.pixels.begin(), image.pixels.end(),
                    [&](DWORD pixel) { return pixel == image.pixels.front(); })) return false;
    if (roles[role] == OCR_WAIT || roles[role] == OCR_APPSTARTING) {
        const auto data = resource(app, RT_ANICURSOR, 1000 + 100 * pet + role, size);
        if (!data || size < 68 || std::memcmp(data, "RIFF", 4) != 0) return false;
        Cursor busy;
        busy.value = load(app, pet, role, edge, edge);
        Geometry geometry;
        if (!busy.value || !geometry.read(busy.value) || !(geometry == expected)) return false;
    }
    return true;
}

static bool verify(HMODULE app) {
    paws::Portraits portraits;
    if (!portraits.load(app)) return false;
    paws::WardrobeImages load(app);
    std::vector<unsigned> pixels;
    for (int pet = 0; pet < 3; ++pet) {
        static_assert(paws::cursor_detail::count == 17);
        for (int role = 0; role < paws::cursor_detail::count; ++role) {
            int index = 0;
            for (int edge : {32, 40, 48, 56, 64, 80, 96, 128}) {
                if (!verifyCursor(app, pet, role, index++, edge)) {
                    std::fprintf(stderr, "Cursor failed at pet %d, role %d, edge %d.\n", pet, role, edge);
                    return false;
                }
            }
        }
        for (int item = 1; item <= 24; ++item) {
            if (!load(600 + 32 * pet + item, pixels) ||
                std::none_of(pixels.begin(), pixels.end(), [](unsigned p) { return (p >> 24) != 0; }))
                return false;
        }
        if (!portraits.setWardrobe(app, pet, {1, 9, 14, 18})) return false;
        for (int frame = 0; frame < 62; ++frame) {
            if (frame == 48 || frame == 49) continue;
            pixels.assign(256 * 256, 0);
            portraits.draw(pet, {frame}, pixels.data(), 256, 1);
            if (std::none_of(pixels.begin(), pixels.end(), [](unsigned p) { return (p >> 24) != 0; }))
                return false;
        }
    }
    return true;
}

int wmain(int argc, wchar_t** argv) {
    if (argc != 3 || FAILED(CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED))) return 1;
    for (int i = 1; i < argc; ++i) {
        auto app = LoadLibraryExW(argv[i], nullptr, LOAD_LIBRARY_AS_DATAFILE | LOAD_LIBRARY_AS_IMAGE_RESOURCE);
        const bool valid = app && verify(app);
        if (app) FreeLibrary(app);
        if (!valid) {
            std::fprintf(stderr, "WIC resource validation failed for executable %d.\n", i);
            CoUninitialize();
            return 2;
        }
    }
    CoUninitialize();
    std::puts("Windows WIC: decoded 17 portrait sheets, 72 wardrobe atlases and rendered 180 poses per app.");
    std::puts("Windows cursors: loaded 3 x 17 roles x 8 sizes and checked hotspots and busy fallbacks per app.");
    return 0;
}
