#pragma once
#include <windows.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cstdint>
#include <cwchar>
#include <memory>
#include <string>
#include <vector>

namespace paws {
namespace cursor_detail {
// Match the resource groups emitted by windows/build/cursors.py. The last
// four IDs are Help, Location, Person and Handwriting. Their availability
// varies with the OS even when LoadCursor can resolve the image.
inline constexpr DWORD roles[] = {
    OCR_NORMAL, OCR_IBEAM, OCR_WAIT, OCR_CROSS, OCR_UP,
    OCR_SIZENWSE, OCR_SIZENESW, OCR_SIZEWE, OCR_SIZENS, OCR_SIZEALL,
    OCR_NO, OCR_HAND, OCR_APPSTARTING, 32651, 32671, 32672, 32631
};
inline constexpr int count = int(sizeof(roles) / sizeof(*roles));

inline BYTE* resource(HINSTANCE app, LPCWSTR type, int id, DWORD& size) {
    HRSRC item = FindResourceW(app, MAKEINTRESOURCEW(id), type);
    if (!item || !(size = SizeofResource(app, item))) return nullptr;
    return static_cast<BYTE*>(LockResource(LoadResource(app, item)));
}

struct Geometry {
    int width = 0, height = 0;
    DWORD x = 0, y = 0;
    bool read(HCURSOR cursor) {
        ICONINFO info{};
        if (!cursor || !GetIconInfo(reinterpret_cast<HICON>(cursor), &info)) return false;
        BITMAP bitmap{};
        GetObjectW(info.hbmColor ? info.hbmColor : info.hbmMask, sizeof(bitmap), &bitmap);
        width = bitmap.bmWidth;
        height = info.hbmColor ? bitmap.bmHeight : bitmap.bmHeight / 2;
        x = info.xHotspot;
        y = info.yHotspot;
        if (info.hbmMask) DeleteObject(info.hbmMask);
        if (info.hbmColor) DeleteObject(info.hbmColor);
        return !info.fIcon && width > 0 && height > 0 && width <= 1024 && height <= 1024 &&
               x < DWORD(width) && y < DWORD(height);
    }
    bool operator==(const Geometry& b) const {
        return x == b.x && y == b.y && width == b.width && height == b.height;
    }
};

// Resolve the static group explicitly so an unsupported animation can fall
// back to its correctly sized still, even though both have the same ID.
inline HCURSOR load(HINSTANCE app, int pet, int role, int width, int height, bool animate = true) {
    if (pet < 0 || pet > 2 || role < 0 || role >= count || width <= 0 || height <= 0 ||
        width > 1024 || height > 1024) return nullptr;
    const int groupID = 1000 + pet * 100 + role;
    DWORD size = 0;
    BYTE* group = resource(app, RT_GROUP_CURSOR, groupID, size);
    auto word = [](const BYTE* p) { return int(p[0]) + 256 * int(p[1]); };
    if (!group || size < 6 || word(group) || word(group + 2) != 2) return nullptr;
    int entries = word(group + 4), id = 0;
    if (!entries || size < 6u + 14u * entries) return nullptr;
    for (int i = 0; i < entries; ++i) {
        BYTE* entry = group + 6 + i * 14;
        if (word(entry) == width && word(entry + 2) == height) {
            id = word(entry + 12);
            break;
        }
    }
    if (!id) id = LookupIconIdFromDirectoryEx(group, FALSE, width, height, LR_DEFAULTCOLOR);
    BYTE* bytes = id ? resource(app, RT_CURSOR, id, size) : nullptr;
    if (!bytes || size <= 4) return nullptr;
    auto create = [&](BYTE* bits, DWORD length) {
        return reinterpret_cast<HCURSOR>(CreateIconFromResourceEx(
            bits, length, FALSE, 0x00030000, width, height, LR_DEFAULTCOLOR));
    };
    HCURSOR still = create(bytes, size);
    if (animate && still && (roles[role] == OCR_WAIT || roles[role] == OCR_APPSTARTING)) {
        auto ani = resource(app, RT_ANICURSOR, groupID, size);
        HCURSOR moving = ani && size > 12 ? create(ani, size) : nullptr;
        if (moving) {
            Geometry a, b;
            if (a.read(still) && b.read(moving) && a == b) {
                DestroyCursor(still);
                return moving;
            }
            DestroyCursor(moving);
        }
    }
    return still;
}

// A shared cursor can keep the same handle after another utility replaces
// its contents. Compare the actual hotspot and pixels at frame zero before
// restoring a slot. Drawing over gray also catches monochrome AND/XOR masks.
struct Snapshot {
    Geometry geometry;
    std::vector<DWORD> pixels;

    bool read(HCURSOR cursor) {
        if (!geometry.read(cursor)) return false;
        const int w = geometry.width, h = geometry.height;
        BITMAPINFO info{};
        info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth = w;
        info.bmiHeader.biHeight = -h;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        HDC dc = CreateCompatibleDC(nullptr);
        if (!dc) return false;
        void* address = nullptr;
        HBITMAP dib = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &address, nullptr, 0);
        auto old = dib ? SelectObject(dc, dib) : nullptr;
        bool drawn = false;
        if (old && old != HGDI_ERROR) {
            auto* data = static_cast<DWORD*>(address);
            std::fill_n(data, w * h, 0xff808080u);
            drawn = DrawIconEx(dc, 0, 0, reinterpret_cast<HICON>(cursor), w, h, 0, nullptr, DI_NORMAL);
            GdiFlush();
            if (drawn) pixels.assign(data, data + w * h);
            SelectObject(dc, old);
        }
        if (dib) DeleteObject(dib);
        DeleteDC(dc);
        return drawn;
    }

    bool operator==(const Snapshot& b) const {
        return geometry == b.geometry && pixels == b.pixels;
    }
    bool matches(HCURSOR cursor) const {
        Snapshot other;
        return other.read(cursor) && *this == other;
    }
};

struct Cursor {
    HCURSOR value = nullptr;
    Cursor() = default;
    Cursor(const Cursor&) = delete;
    Cursor& operator=(const Cursor&) = delete;
    ~Cursor() { if (value) DestroyCursor(value); }

    bool save(HCURSOR live) {
        if (!value && live) value = static_cast<HCURSOR>(CopyImage(live, IMAGE_CURSOR, 0, 0, 0));
        return value != nullptr;
    }

    // SetSystemCursor consumes a private cursor on success. A borrowed
    // LoadCursorW result is never transferred or destroyed.
    bool install(DWORD id) {
        if (!value || !SetSystemCursor(value, id)) return false;
        value = nullptr;
        return true;
    }
};

struct Request {
    DWORD magic = 0x50415743;
    int pet = -1, width = 0, height = 0;
    bool valid() const {
        return magic == 0x50415743 && pet >= 0 && pet < 3 &&
               width > 0 && height > 0 && width <= 1024 && height <= 1024;
    }
};

enum Result { ok, unavailable, changed, restoreFailed };

inline constexpr DWORD ownerExit = 0x50415700;
inline HCURSOR shared(int i) { return LoadCursorW(nullptr, MAKEINTRESOURCEW(roles[i])); }

// Installed and portable editions share the same desktop. Only the owner
// may install or restore a theme, including during fault recovery.
struct Ownership {
    HANDLE lock = CreateMutexW(nullptr, FALSE, L"Local\\PawTrioCursorOwner");
    bool held = false;
    Ownership() {
        if (lock) {
            const auto result = WaitForSingleObject(lock, 0);
            held = result == WAIT_OBJECT_0 || result == WAIT_ABANDONED;
        }
    }
    ~Ownership() {
        if (held) ReleaseMutex(lock);
        if (lock) CloseHandle(lock);
    }
};

// Keep a second private copy in the GUI process in case only the owner is
// force-quit. Leave cursors from other utilities and saved schemes alone.
struct Recovery {
    std::array<Cursor, count> originals;

    bool capture() {
        Ownership session;
        if (!session.held) return false;
        for (int i = 0; i < count; ++i) {
            if (!originals[i].save(shared(i)) && i < 13) return false;
        }
        return true;
    }

    bool restore() {
        Ownership session;
        if (!session.held) return false;
        bool success = true;
        for (int i = 0; i < count; ++i) {
            if (!originals[i].value) continue;
            Snapshot live;
            if (!live.read(shared(i))) { success = false; continue; }
            for (int pet = 0; pet < 3; ++pet) {
                Cursor reference;
                reference.value = load(GetModuleHandleW(nullptr), pet, i,
                                       live.geometry.width, live.geometry.height, false);
                if (!live.matches(reference.value)) continue;
                if (!live.matches(shared(i)) || !originals[i].install(roles[i])) success = false;
                break;
            }
        }
        return success;
    }
};

class Theme {
    struct Slot {
        Cursor original;
        Snapshot installed;
        bool active = false;
        bool unsupported = false;
    };
    std::array<Slot, count> slots;
    Request current;
    bool animated = false;

public:
    Result apply(HINSTANCE app, const Request& next) {
        if (!next.valid()) return unavailable;
        struct Candidate {
            Cursor cursor;
            Snapshot before, after;
            bool moving = false;
        };
        std::array<Candidate, count> pending;
        BOOL animate = TRUE;
        SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &animate, 0);
        const bool same = current.pet == next.pet && current.width == next.width &&
                          current.height == next.height && animated == bool(animate);

        // Preflight every required slot and retain one original through
        // every pet change. CopyImage preserves animated user schemes.
        for (int i = 0; i < count; ++i) {
            auto& slot = slots[i];
            if (slot.unsupported) continue;
            auto& item = pending[i];
            auto live = shared(i);
            if (!live && !slot.active && i >= 13) { slot.unsupported = true; continue; }
            if (!item.before.read(live)) return unavailable;
            if (slot.active && !(slot.installed == item.before)) return changed;
            if (same) continue;
            if (!slot.original.save(live)) return unavailable;
            item.moving = animate && (roles[i] == OCR_WAIT || roles[i] == OCR_APPSTARTING);
            item.cursor.value = load(app, next.pet, i, next.width, next.height, item.moving);
            if (!item.after.read(item.cursor.value)) return unavailable;
        }
        // Keep the active pointer usable throughout. On any failure the
        // owner restores only slots still showing one of our own images.
        for (int i = 0; i < count; ++i) {
            auto& slot = slots[i];
            auto& item = pending[i];
            if (!item.cursor.value) continue;
            if (!item.before.matches(shared(i))) return changed;
            if (!item.cursor.install(roles[i])) {
                if (i >= 13 && !slot.active) { slot.unsupported = true; continue; }
                if (!item.moving) return unavailable;
                Cursor still;
                still.value = load(app, next.pet, i, next.width, next.height, false);
                if (!item.after.read(still.value) || !still.install(roles[i])) return unavailable;
            }
            slot.active = true;
            slot.installed = std::move(item.after);
            if (!slot.installed.matches(shared(i))) return changed;
        }
        current = next;
        animated = bool(animate);
        return ok;
    }

    bool restore() {
        bool success = true;
        for (int i = 0; i < count; ++i) {
            auto& slot = slots[i];
            if (!slot.active) continue;
            Snapshot live;
            if (!live.read(shared(i))) { success = false; continue; }
            if (!(slot.installed == live)) {
                slot.active = false;
                continue;
            }
            if (slot.original.install(roles[i])) slot.active = false;
            else success = false;
        }
        return success;
    }

    ~Theme() { restore(); }
};
} // namespace cursor_detail

// A GUI-less instance owns both the backups and the live cursors. The app
// sends a small request only on activation, pet/DPI or system changes.
// A blocking read reaches EOF on normal exit and on an application crash.
// No scheme registry changes, timers, input hooks or overlay windows.
class PawCursor {
    inline static constexpr wchar_t command[] = L"--paw-cursor-owner ";
    HANDLE process = nullptr, channel = nullptr, watch = nullptr;
    std::unique_ptr<cursor_detail::Recovery> recovery;
    std::atomic_bool finished{false};
    int selected = -1;
    HMONITOR monitor = nullptr;
    bool dirty = true;
    DWORD lastResult = cursor_detail::ok;

    static void close(HANDLE& h) {
        if (h) CloseHandle(h);
        h = nullptr;
    }

    static VOID CALLBACK exited(PVOID context, BOOLEAN) {
        static_cast<PawCursor*>(context)->finished.store(true);
    }

    bool start(HINSTANCE app) {
        recovery = std::make_unique<cursor_detail::Recovery>();
        if (!recovery->capture()) return false;
        wchar_t path[32768];
        DWORD n = GetModuleFileNameW(app, path, 32768);
        if (!n || n >= 32768) return false;
        STARTUPINFOEXW startup{};
        startup.StartupInfo.cb = sizeof(startup);
        startup.StartupInfo.dwFlags = STARTF_FORCEOFFFEEDBACK;
        SIZE_T size = 0;
        InitializeProcThreadAttributeList(nullptr, 1, 0, &size);
        std::vector<BYTE> storage(size);
        startup.lpAttributeList = reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
        if (!InitializeProcThreadAttributeList(startup.lpAttributeList, 1, 0, &size)) return false;
        PROCESS_INFORMATION info{};
        SECURITY_ATTRIBUTES sa{sizeof(sa), nullptr, TRUE};
        HANDLE read = nullptr;
        if (CreatePipe(&read, &channel, &sa, 65536) &&
            SetHandleInformation(channel, HANDLE_FLAG_INHERIT, 0) &&
            UpdateProcThreadAttribute(startup.lpAttributeList, 0, PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                                      &read, sizeof(read), nullptr, nullptr)) {
            auto args = L"\"" + std::wstring(path) + L"\" " + command +
                        std::to_wstring(reinterpret_cast<uintptr_t>(read));
            if (CreateProcessW(path, args.data(), nullptr, nullptr, TRUE,
                               EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW, nullptr, nullptr,
                               &startup.StartupInfo, &info)) {
                process = info.hProcess;
                CloseHandle(info.hThread);
            }
        }
        DeleteProcThreadAttributeList(startup.lpAttributeList);
        close(read);
        if (!process || !RegisterWaitForSingleObject(&watch, process, exited, this, INFINITE, WT_EXECUTEONLYONCE)) {
            restore();
            return false;
        }
        return true;
    }

    void dimensions(cursor_detail::Request& next) {
        if (!monitor) {
            POINT point{};
            if (GetCursorPos(&point)) monitor = MonitorFromPoint(point, MONITOR_DEFAULTTONEAREST);
        }
        using Dpi = HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*);
        using Metrics = int(WINAPI*)(int, UINT);
        static auto shcore = LoadLibraryExW(L"shcore.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
        static auto dpi = shcore ? reinterpret_cast<Dpi>(GetProcAddress(shcore, "GetDpiForMonitor")) : nullptr;
        static auto metrics = reinterpret_cast<Metrics>(
            GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetSystemMetricsForDpi"));
        UINT x = 0, y = 0;
        if (monitor && dpi && metrics && SUCCEEDED(dpi(monitor, 0, &x, &y))) {
            next.width = metrics(SM_CXCURSOR, x);
            next.height = metrics(SM_CYCURSOR, y);
        }
        if (!next.width || !next.height) {
            next.width = GetSystemMetrics(SM_CXCURSOR);
            next.height = GetSystemMetrics(SM_CYCURSOR);
        }
    }

public:
    // Called before the normal single-instance check. Only the private read
    // handle is inherited. The parent retains the sole write handle.
    static int runOwner(HINSTANCE app, LPCWSTR args) {
        using namespace cursor_detail;
        constexpr auto length = sizeof(command) / sizeof(wchar_t) - 1;
        if (!args || std::wcsncmp(args, command, length) != 0) return -1;
        wchar_t* end = nullptr;
        auto read = reinterpret_cast<HANDLE>(std::wcstoull(args + length, &end, 10));
        if (!read || *end || GetFileType(read) != FILE_TYPE_PIPE) return ownerExit + unavailable;
        Ownership session;
        Result result = unavailable;
        if (session.held) {
            Theme theme;
            Request next;
            DWORD bytes = 0;
            while (ReadFile(read, &next, sizeof(next), &bytes, nullptr) && bytes == sizeof(next)) {
                result = theme.apply(app, next);
                if (result != ok) break;
            }
            if (!theme.restore() && !theme.restore()) result = restoreFailed;
        }
        CloseHandle(read);
        return ownerExit + result;
    }

    void pointingAt(HMONITOR screen) {
        if (monitor != screen) { monitor = screen; dirty = true; }
    }

    void invalidate() { monitor = nullptr; dirty = true; }

    bool update(HINSTANCE app, int pet) {
        if (finished.load()) { restore(); return false; }
        if (pet < 0) return !process || restore();
        if (selected == pet && !dirty) return true;
        lastResult = cursor_detail::ok;
        cursor_detail::Request next;
        next.pet = pet;
        dimensions(next);
        if (!next.valid() || (!process && !start(app))) return false;
        DWORD written = 0;
        if (!WriteFile(channel, &next, sizeof(next), &written, nullptr) || written != sizeof(next)) {
            restore();
            return false;
        }
        selected = pet;
        dirty = false;
        return true;
    }

    bool restore() {
        close(channel);
        if (watch) {
            UnregisterWaitEx(watch, INVALID_HANDLE_VALUE);
            watch = nullptr;
        }
        if (process) {
            using namespace cursor_detail;
            DWORD status = 0;
            if (WaitForSingleObject(process, 1500) != WAIT_OBJECT_0) lastResult = restoreFailed;
            else if (GetExitCodeProcess(process, &status) && status >= ownerExit && status < ownerExit + restoreFailed)
                lastResult = status - ownerExit;
            else lastResult = recovery && recovery->restore() ? unavailable : restoreFailed;
            close(process);
        }
        recovery.reset();
        finished.store(false);
        selected = -1;
        invalidate();
        return lastResult == cursor_detail::ok;
    }

    const char* message() const {
        if (lastResult == cursor_detail::changed) return "检测到其他指针方案，已关闭爪爪指针。";
        if (lastResult == cursor_detail::restoreFailed) return "请在 Windows 鼠标设置中重新应用原来的指针方案。";
        return "爪爪指针启用失败，已关闭。";
    }

    ~PawCursor() { restore(); }
};
} // namespace paws
