#pragma once
#include <windows.h>

namespace paws {
// Only the shared normal arrow is changed, never the user's saved scheme.
// SetSystemCursor consumes its argument. Keep an independent copy of the
// original for the entire run, including transitions between pets.
class PawCursor {
    HCURSOR original = nullptr;
    int installed = -1;

public:
    bool update(HINSTANCE app, int pet) {
        if (installed == pet) return true;
        if (pet < 0) return restore();

        HRSRC resource = FindResourceW(app, MAKEINTRESOURCEW(501 + pet), RT_CURSOR);
        if (!resource) return false;
        DWORD size = SizeofResource(app, resource);
        auto* bytes = static_cast<BYTE*>(LockResource(LoadResource(app, resource)));
        if (!bytes || size <= 4) return false;
        auto paw = reinterpret_cast<HCURSOR>(CreateIconFromResourceEx(
            bytes, size, FALSE, 0x00030000, 0, 0, LR_DEFAULTSIZE));
        if (!paw) return false;
        if (!original) {
            auto arrow = LoadCursorW(nullptr, IDC_ARROW);
            if (arrow) original = CopyCursor(arrow);
        }
        if (!original || !SetSystemCursor(paw, OCR_NORMAL)) {
            DestroyCursor(paw);
            if (installed < 0) forget();
            return false;
        }
        installed = pet;
        return true;
    }

    bool restore() {
        if (!original) return true;
        if (!SetSystemCursor(original, OCR_NORMAL)) return false;
        original = nullptr;
        installed = -1;
        return true;
    }

    // A new scheme was selected in Windows while the paw was displayed.
    void forget() {
        if (original) DestroyCursor(original);
        original = nullptr;
        installed = -1;
    }

    ~PawCursor() { restore(); }
};
} // namespace paws
