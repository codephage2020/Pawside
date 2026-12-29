// Load the packaged resources through Windows Imaging Component without running
// the desktop UI, touching the user's preferences or claiming global hotkeys.
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdio>
#include "../windows/src/sprites.hpp"

static bool verify(HMODULE app) {
    paws::Portraits portraits;
    if (!portraits.load(app)) return false;
    paws::WardrobeImages load(app);
    std::vector<unsigned> pixels;
    for (int pet = 0; pet < 3; ++pet) {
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
    return 0;
}
