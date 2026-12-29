#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <vector>
#ifdef _WIN32
#include <wincodec.h>
#include <wrl/client.h>
#endif

namespace paws {

// A resource is one transparent 8 x 8 atlas, matching the 60 unmirrored
// 320-point portrait poses. The desktop and WebView share the same item IDs.
using WardrobeItems = std::array<int, 4>; // outfit, neckwear, eyewear, hat
constexpr int wardrobeEdge = 192;
constexpr int wardrobeWidth = 8 * wardrobeEdge;
constexpr int wardrobeHeight = 8 * wardrobeEdge;

#ifdef _WIN32
// A factory lives only for a change of clothes. There is no WIC or resource
// access on the animation timer, including the first visit to a new pose.
class WardrobeImages {
    HINSTANCE instance;
    Microsoft::WRL::ComPtr<IWICImagingFactory> factory;
public:
    explicit WardrobeImages(HINSTANCE module) : instance(module) {}

    bool operator()(int id, std::vector<unsigned>& pixels) {
        using Microsoft::WRL::ComPtr;
        auto resource = FindResourceW(instance, MAKEINTRESOURCEW(id), RT_RCDATA);
        if (!resource) return false;
        const auto length = SizeofResource(instance, resource);
        auto bytes = static_cast<BYTE*>(LockResource(LoadResource(instance, resource)));
        if (!bytes || !length) return false;
        if (!factory && FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
            IID_IWICImagingFactory, reinterpret_cast<void**>(factory.GetAddressOf())))) return false;

        ComPtr<IWICStream> stream;
        ComPtr<IWICBitmapDecoder> decoder;
        ComPtr<IWICBitmapFrameDecode> frame;
        ComPtr<IWICFormatConverter> bitmap;
        UINT width = 0, height = 0;
        if (FAILED(factory->CreateStream(stream.GetAddressOf())) ||
            FAILED(stream->InitializeFromMemory(bytes, length)) ||
            FAILED(factory->CreateDecoderFromStream(stream.Get(), nullptr, WICDecodeMetadataCacheOnLoad,
                                                    decoder.GetAddressOf())) ||
            FAILED(decoder->GetFrame(0, frame.GetAddressOf())) ||
            FAILED(frame->GetSize(&width, &height)) || width != wardrobeWidth || height != wardrobeHeight ||
            FAILED(factory->CreateFormatConverter(bitmap.GetAddressOf())) ||
            FAILED(bitmap->Initialize(frame.Get(), GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone,
                                      nullptr, 0, WICBitmapPaletteTypeCustom))) return false;
        pixels.resize(width * height);
        return SUCCEEDED(bitmap->CopyPixels(nullptr, width * 4, width * height * 4,
                                            reinterpret_cast<BYTE*>(pixels.data())));
    }
};
#endif

// Keep one combined transparent atlas per dressed pet. Cache just the last
// twelve composited poses at full resolution, enough for sit, turn and gait.
// Sheet owns the same mipmaps and optional white rim as the original artwork.
template<class Sheet>
class Wardrobe {
    struct PoseTile {
        int frame = -1;
        std::uint64_t lastUse = 0;
        Sheet sheet;
    };
    std::array<PoseTile, 26> tiles{};
    std::uint64_t clock = 0;
    WardrobeItems worn{};
    std::vector<unsigned> atlas;

    static unsigned over(unsigned fg, unsigned bg) {
        if (!fg) return bg;
        const unsigned inv = 255 - (fg >> 24);
        if (!inv) return fg;
        // Both inputs are premultiplied BGRA. Apply the same weight to alpha.
        auto behind = [=](int shift) { return (((bg >> shift) & 255) * inv + 127) / 255; };
        return fg + behind(0) + (behind(8) << 8) + (behind(16) << 16) + (behind(24) << 24);
    }

    struct Sample { int at; unsigned fraction; };
    static std::array<Sample, 320> sampling() {
        std::array<Sample, 320> result{};
        for (int i = 0; i < 320; ++i) {
            // Map pixel centres, clamping both taps to this one atlas cell.
            int value = std::clamp(((2 * i + 1) * wardrobeEdge - 320) * 128 / 320,
                                   0, (wardrobeEdge - 1) * 256);
            int index = std::min(value / 256, wardrobeEdge - 2);
            result[i] = {index, unsigned(value - index * 256)};
        }
        return result;
    }

    void compose(Sheet& tile, const Sheet& original, int frame) const {
        static const auto taps = sampling();
        const int cell = frame >= 50 ? frame - 50 : frame % 12;
        const auto* base = original.level[0].data() + ((cell / 4) * original.width0 + cell % 4) * 320;
        const auto* layer = atlas.data() + ((frame / 8) * wardrobeWidth + frame % 8) * wardrobeEdge;
        // A tall hat can reach the edge of the 320-pixel pose. Leave the rim
        // its own transparent border, aligned to all three mip levels.
        constexpr int border = 8, pitch = 320 + 2 * border;
        tile.level[0].resize(pitch * pitch);
        for (int y = 0; y < 320; ++y) {
            const auto* line = layer + taps[y].at * wardrobeWidth;
            const auto* src = base + y * original.width0;
            auto* dst = tile.level[0].data() + (y + border) * pitch + border;
            for (int x = 0; x < 320; ++x) {
                const auto* p = line + taps[x].at;
                if (!(p[0] | p[1] | p[wardrobeWidth] | p[wardrobeWidth + 1])) {
                    dst[x] = src[x];
                    continue;
                }
                const auto tx = taps[x].fraction;
                const auto pixel = Sheet::blend(Sheet::blend(p[0], p[1], tx),
                    Sheet::blend(p[wardrobeWidth], p[wardrobeWidth + 1], tx), taps[y].fraction);
                dst[x] = over(pixel, src[x]);
            }
        }
        tile.rimReady = false;
        tile.reduce(pitch, pitch);
    }

public:
    template<class Reader>
    bool set(int pet, const WardrobeItems& next, Reader&& read) {
        if (pet < 0 || pet >= 3) return false;
        if (next == worn) return true;
        // Fall back to the original pet if any layer is missing or corrupt.
        worn = {};
        tiles = {};
        std::vector<unsigned>().swap(atlas);
        constexpr int first[] = {1, 9, 14, 18, 25};
        std::vector<unsigned> combined, piece;
        for (unsigned slot = 0; slot < next.size(); ++slot) {
            const int item = next[slot];
            if (item == 0) continue;
            if (item < first[slot] || item >= first[slot + 1] ||
                !read(600 + pet * 32 + item, piece) ||
                piece.size() != wardrobeWidth * wardrobeHeight) return false;
            if (combined.empty()) {
                combined.swap(piece);
            } else {
                for (std::size_t i = 0; i < piece.size(); ++i)
                    combined[i] = over(piece[i], combined[i]);
            }
        }
        atlas.swap(combined);
        worn = next;
        return true;
    }

    Sheet& pose(Sheet& original, int frame) {
        // Back and side sleep (48–49) are separate dog pictures. As on Mac,
        // the two unadorned poses in the regular sheets keep their own rim.
        if (atlas.empty() || frame < 0 || frame == 48 || frame == 49 || frame >= 62 || frame == 11 || frame == 23) return original;
        PoseTile* oldest = &tiles.front();
        ++clock;
        for (auto& tile : tiles) {
            if (tile.frame == frame) {
                tile.lastUse = clock;
                return tile.sheet;
            }
            if (tile.lastUse < oldest->lastUse) oldest = &tile;
        }
        compose(oldest->sheet, original, frame);
        oldest->frame = frame;
        oldest->lastUse = clock;
        return oldest->sheet;
    }
};
}
