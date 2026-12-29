#pragma once
#include <windows.h>
#include <shlobj.h>
#include <string>

namespace paws {
// The portable preview has its own preferences, recordings, journal and WebView.
// The installed build keeps accepting the original paths and its tray protocol.
#if defined(PAW_GLASS_PORTABLE) && PAW_GLASS_PORTABLE
inline constexpr bool portable = true;
#else
inline constexpr bool portable = false;
#endif
inline const wchar_t* appFolder() { return portable ? L"\\PawTrioGlass" : L"\\PawTrio"; }
inline const wchar_t* controlTitle() { return portable ? L"爪爪 · 玻璃体验版" : L"爪爪"; }
inline const wchar_t* settingsPath() { return portable ? L"Software\\PawTrioGlass" : L"Software\\PawTrio"; }
inline std::wstring localData() {
    wchar_t path[MAX_PATH]{};
    if (FAILED(SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, SHGFP_TYPE_CURRENT, path))) return {};
    return std::wstring(path) + appFolder();
}
} // namespace paws
