#ifndef UNICODE
#define UNICODE
#endif
#define OEMRESOURCE
#define NOMINMAX
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <shellapi.h>
#include <mmsystem.h>
#include <mmdeviceapi.h>
#include <endpointvolume.h>
#include <cstdio>
#include <cstring>
#include <string>
#include <deque>
#include "engine.hpp"
#include "shift.hpp"
#include "sprites.hpp"
#include "voices.hpp"
#include "journal.hpp"
#include "console.hpp"
#include "quickplay.hpp"
#include "pawcursor.hpp"
#include "sticker_output.hpp"
#include "bridge.hpp"

namespace paws {
constexpr UINT TRAY = WM_APP + 11;
constexpr UINT SHOW_CONSOLE = WM_APP + 12;
constexpr UINT UI_DIALOG = WM_APP + 13;
constexpr int HOTKEY_QUICKPLAY = 1;
constexpr wchar_t trayTitle[] = L"爪爪 · Pawside";
constexpr wchar_t wn[] = L"PawTrioOverlay";
constexpr wchar_t runKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t runVal[] = L"Pawside";

HINSTANCE instance;
HWND control;
UINT taskbar;
NOTIFYICONDATAW icon{};
Layer layers[4];
Animation anim;
FetchSession fetch;
ShiftSession shift;
PetVoices sounds;
Journal journal;
ConsoleWindow console;
std::deque<std::string> dialogQueue;
PlayDockHud playDock;
QuickPlayHud quickPlay;

bool paused = false;
bool quiet = true;
LocalLink link;
bool bridgeInteractive=true;
bool bridgeControls=false;
bool bridgeCodex=false;
bool inputBuddy=false, pluginKey=false, localRules=false;
bool shareInput=false;
bool bridgeQuiet=false;
bool highFrameRate=true, expandedMotion=false, bridgeEnabled=false;
bool outlined = false;
bool optionTouch = true;
bool pawCursorEnabled = false;
PawCursor pawCursor;
int skyMode = 0; // 0=auto, 1=day, 2=night
// ShiftChange settings
int shiftStyle = ShiftRandom;
int shiftAutoMinutes = 0;
bool shiftAnimateOnSwitch = true;
bool shiftSoundEnabled = true;
int lastShiftScenario = -1;
int64_t nextAutoShiftEpoch = 0;

WardrobeItems outfits[3]{};
bool autoGlasses = true;
bool isValidOutfit(const WardrobeItems& items) {
    constexpr int starts[] = {1,9,14,18}, ends[] = {8,13,17,24};
    for (int i = 0; i < 4; ++i)
        if (items[i] && (items[i] < starts[i] || items[i] > ends[i])) return false;
    return true;
}

bool syncOutfits() {
    static WardrobeItems last[3]{};
    bool ok = true;
    for (int p = 0; p < 3; ++p) {
        auto desired = outfits[p];
        if (autoGlasses && journal.isFocusing() && !desired[2]) desired[2] = 14;
        if (desired == last[p]) continue;
        if (!portraits.setWardrobe(instance, p, desired)) {
            ok = false;
            last[p] = {};
        } else last[p] = desired;
    }
    return ok;
}

bool menuOpen = false, key = false, wheel = false, escDownPrev = false;
int pressed = 0;

double now() {
    static double hz = []() { LARGE_INTEGER q; QueryPerformanceFrequency(&q); return double(q.QuadPart); }();
    LARGE_INTEGER q;
    QueryPerformanceCounter(&q);
    return q.QuadPart / hz;
}

Box rect(RECT r) { return {double(r.left), double(r.top), double(r.right), double(r.bottom)}; }
POINT point(Pt p) { return {lround(p.x), lround(p.y)}; }
HMONITOR monitor(Pt p) { return MonitorFromPoint(point(p), MONITOR_DEFAULTTONEAREST); }
Box area(HMONITOR mon) {
    MONITORINFO mi{}; mi.cbSize = sizeof(mi);
    GetMonitorInfoW(mon, &mi);
    return rect(mi.rcWork);
}
double scale(HMONITOR mon) {
    using GetDpi = HRESULT(WINAPI*)(HMONITOR, int, UINT*, UINT*);
    static auto dpi = reinterpret_cast<GetDpi>(GetProcAddress(LoadLibraryW(L"shcore.dll"), "GetDpiForMonitor"));
    UINT x = 96, y = 96;
    return dpi && SUCCEEDED(dpi(mon, 0, &x, &y)) ? limit(x / 96., 1., 3.) : 1.;
}

int activeToyCode() {
    if (anim.scene == Bubbles) return 1;
    if (anim.scene == Tease) return 2;
    if (anim.scene == Fetch) return 3;
    return 0;
}

bool getAutostart() {
    if (portable) return false;
    wchar_t buf[MAX_PATH]{};
    DWORD len = sizeof(buf);
    return RegGetValueW(HKEY_CURRENT_USER, runKey, runVal, RRF_RT_REG_SZ, nullptr, buf, &len) == ERROR_SUCCESS && buf[0] != 0;
}

void setAutostart(bool enable) {
    if (portable) return;
    if (enable) {
        wchar_t exe[MAX_PATH]{};
        GetModuleFileNameW(nullptr, exe, MAX_PATH);
        std::wstring cmd = std::wstring(L"\"") + exe + L"\" --minimized";
        RegSetKeyValueW(HKEY_CURRENT_USER, runKey, runVal, REG_SZ, cmd.c_str(), DWORD((cmd.size() + 1) * sizeof(wchar_t)));
    } else {
        HKEY hk = nullptr;
        if (RegOpenKeyExW(HKEY_CURRENT_USER, runKey, 0, KEY_SET_VALUE, &hk) == ERROR_SUCCESS) {
            RegDeleteValueW(hk, runVal);
            RegCloseKey(hk);
        }
    }
}

void rescheduleAutoShift() {
    if (shiftAutoMinutes > 0) nextAutoShiftEpoch = Journal::nowEpoch() + int64_t(shiftAutoMinutes) * 60;
    else nextAutoShiftEpoch = 0;
}

std::string shiftCountdownText() {
    if (shiftAutoMinutes <= 0 || nextAutoShiftEpoch <= 0) return {};
    int64_t rem = std::max<int64_t>(0, nextAutoShiftEpoch - Journal::nowEpoch());
    int mins = int((rem + 59) / 60);
    if (mins <= 0) return "即将换班";
    char buf[32];
    std::snprintf(buf, sizeof(buf), "%d分后换班", mins);
    return buf;
}

void preference(bool save) {
    const auto pref = settingsPath();
    auto value = [&](LPCWSTR name, DWORD defVal, DWORD high) {
        DWORD n = defVal, len = sizeof(n);
        if (save) {
            RegSetKeyValueW(HKEY_CURRENT_USER, pref, name, REG_DWORD, &n, len);
            return n;
        }
        if (RegGetValueW(HKEY_CURRENT_USER, pref, name, RRF_RT_REG_DWORD, nullptr, &n, &len) != ERROR_SUCCESS)
            return defVal;
        return n <= high ? n : defVal;
    };
    autoGlasses = value(L"FocusGlasses", autoGlasses, 1) != 0;
    for (int pet = 0; pet < 3; ++pet) {
        const auto name = L"Outfit" + std::to_wstring(pet);
        auto& look = outfits[pet];
        const DWORD packed = DWORD(look[0] | (look[1] << 5) | (look[2] << 10) | (look[3] << 15));
        const DWORD code = value(name.c_str(), packed, (1u << 20) - 1);
        if (!save) {
            WardrobeItems candidate{};
            for (int i = 0; i < 4; ++i) candidate[i] = int((code >> (5 * i)) & 31);
            if (isValidOutfit(candidate)) look = candidate;
        }
    }
    if (save) {
        value(L"RosterMask", DWORD(anim.effectiveMask()), 7);
        value(L"Corner", DWORD(anim.corner), 2);
        value(L"Size", DWORD(anim.size), 2);
        value(L"Tempo", DWORD(anim.tempo), 2);
        value(L"Keyboard", DWORD(anim.keyboard ? 1 : 0), 1);
        value(L"Quiet", DWORD(quiet ? 1 : 0), 1);
        value(L"AllowSpin", DWORD(anim.allowSpin ? 1 : 0), 1);
        value(L"bridgeInteractive", bridgeInteractive, 1);
        value(L"bridgeControls", bridgeControls, 1);
        value(L"bridgeCodex", bridgeCodex, 1);
        value(L"inputBuddy", inputBuddy, 1);
        value(L"localRules",localRules,1);
        value(L"shareInput", shareInput, 1);
        value(L"bridgeQuiet", bridgeQuiet, 1);
        value(L"HighFrameRate", highFrameRate, 1);
        value(L"ExpandedMotion", expandedMotion, 1);
        value(L"BridgeEnabled", bridgeEnabled, 1);
        value(L"Outlined", DWORD(outlined ? 1 : 0), 1);
        value(L"OptionTouch", DWORD(optionTouch ? 1 : 0), 1);
        value(L"PawCursorEnabled", DWORD(pawCursorEnabled), 1);
        value(L"DesktopHidden", DWORD(paused ? 1 : 0), 1);
        value(L"SkyMode", DWORD(skyMode), 2);
        value(L"ShiftStyle", DWORD(shiftStyle), 3);
        value(L"ShiftAutoMinutes", DWORD(shiftAutoMinutes), 180);
        value(L"ShiftAnimateOnSwitch", DWORD(shiftAnimateOnSwitch ? 1 : 0), 1);
        value(L"ShiftSoundEnabled", DWORD(shiftSoundEnabled ? 1 : 0), 1);
    } else {
        DWORD mask = value(L"RosterMask", 7, 7);
        if (mask == 0) mask = 7;
        anim.setRosterMask(int(mask));
        anim.corner = int(value(L"Corner", 0, 2));
        anim.size = int(value(L"Size", 0, 2));
        anim.tempo = int(value(L"Tempo", 0, 2));
        anim.keyboard = value(L"Keyboard", 0, 1) != 0;
        quiet = value(L"Quiet", 1, 1) != 0;
        anim.allowSpin = value(L"AllowSpin", 1, 1) != 0;
        bridgeInteractive = value(L"bridgeInteractive", 1, 1)!=0;
        bridgeControls = value(L"bridgeControls", 0, 1)!=0;
        bridgeCodex = value(L"bridgeCodex", 0, 1)!=0;
        inputBuddy = value(L"inputBuddy", 0, 1)!=0;
        localRules = value(L"localRules",0,1)!=0;
        shareInput = value(L"shareInput", 0, 1)!=0;
        bridgeQuiet = value(L"bridgeQuiet", 0, 1)!=0;
        highFrameRate = value(L"HighFrameRate", 1, 1)!=0;
        expandedMotion = value(L"ExpandedMotion", 0, 1)!=0;
        bridgeEnabled = value(L"BridgeEnabled", 0, 1)!=0;
        outlined = value(L"Outlined", 0, 1) != 0;
        optionTouch = value(L"OptionTouch", 1, 1) != 0;
        pawCursorEnabled = value(L"PawCursorEnabled", 0, 1) != 0;
        paused = value(L"DesktopHidden", 0, 1) != 0;
        skyMode = int(value(L"SkyMode", 0, 2));
        shiftStyle = int(value(L"ShiftStyle", 0, 3));
        shiftAutoMinutes = int(value(L"ShiftAutoMinutes", 0, 180));
        shiftAnimateOnSwitch = value(L"ShiftAnimateOnSwitch", 1, 1) != 0;
        shiftSoundEnabled = value(L"ShiftSoundEnabled", 1, 1) != 0;
        rescheduleAutoShift();
    }
}

void updateTrayTip() {
    std::wstring tip = trayTitle;
    if (journal.hasFocus()) {
        int64_t t = Journal::nowEpoch();
        std::wstring clk = ConsoleWindow::toWide(journal.focus.clockText(t));
        tip = journal.focus.paused ? (L"爪爪 · 专注已暂停 " + clk) : (L"爪爪 · 一起专注 " + clk);
    }
    icon.uFlags = NIF_TIP;
    lstrcpynW(icon.szTip, tip.c_str(), 128);
    Shell_NotifyIconW(NIM_MODIFY, &icon);
}

void showBreakNotification(int minutes) {
    wchar_t title[64]{};
    swprintf(title, 64, L"一起专注了 %d 分钟", minutes);
    icon.uFlags = NIF_INFO;
    lstrcpynW(icon.szInfoTitle, title, 64);
    lstrcpynW(icon.szInfo, L"和桌宠一起伸个懒腰，休息一会儿吧。", 256);
    icon.dwInfoFlags = NIIF_INFO;
    Shell_NotifyIconW(NIM_MODIFY, &icon);
}

std::string buildStateJson(const std::string& toast = "") {
    int64_t epoch = Journal::nowEpoch();
    auto today = journal.today();
    auto week = journal.week();
    const char* toy = "none";
    if (anim.scene == Bubbles) toy = "bubbles";
    else if (anim.scene == Tease) toy = "feather";
    else if (anim.scene == Fetch) toy = "fetch";

    std::string j = "{";
    j += std::string("\"highFrameRate\":")+(highFrameRate?"true":"false")
        +",\"expandedMotion\":"+(expandedMotion?"true":"false")
        +",\"bridgeEnabled\":"+(bridgeEnabled?"true":"false")+",";
    j += std::string("\"bridgeInteractive\":")+(bridgeInteractive?"true,":"false,");
    j += std::string("\"bridgeControls\":")+(bridgeControls?"true,":"false,");
    j += std::string("\"bridgeCodex\":")+(bridgeCodex?"true,":"false,");
    j += std::string("\"inputBuddy\":")+(inputBuddy?"true,":"false,");
    j += std::string("\"shareInput\":")+(shareInput?"true,":"false,");
    j += std::string("\"bridgeQuiet\":")+(bridgeQuiet?"true,":"false,");
    std::string cli=ConsoleWindow::toUtf8(LocalLink::executable().c_str());
    j+="\"cliPath\":\"";
    for(char c:cli){if(c=='\\'||c=='"')j+='\\';j+=c;}
    j+="\",";
    char buf[768];
    std::snprintf(buf, sizeof(buf),
        "\"rosterMask\":%d,\"corner\":%d,\"size\":%d,\"tempo\":%d,"
        "\"keyboard\":%s,\"quiet\":%s,\"allowSpin\":%s,\"outlined\":%s,"
        "\"optionTouch\":%s,\"pawCursorEnabled\":%s,\"autostart\":%s,\"desktopHidden\":%s,"
        "\"skyMode\":%d,\"activeToy\":\"%s\","
        "\"shiftStyle\":%d,\"shiftAutoMinutes\":%d,\"shiftAnimateOnSwitch\":%s,"
        "\"shiftSoundEnabled\":%s,\"isShifting\":%s,\"shiftNextText\":\"%s\",",
        anim.effectiveMask(), anim.corner, anim.size, anim.tempo,
        anim.keyboard ? "true" : "false",
        quiet ? "true" : "false",
        anim.allowSpin ? "true" : "false",
        outlined ? "true" : "false",
        optionTouch ? "true" : "false",
        pawCursorEnabled ? "true" : "false",
        getAutostart() ? "true" : "false",
        paused ? "true" : "false",
        skyMode, toy,
        shiftStyle, shiftAutoMinutes,
        shiftAnimateOnSwitch ? "true" : "false",
        shiftSoundEnabled ? "true" : "false",
        shift.active ? "true" : "false",
        shiftCountdownText().c_str());
    j += buf;

    j += std::string("\"portable\":") + (portable ? "true" : "false");
    j += std::string(",\"autoGlasses\":") + (autoGlasses ? "true" : "false");
    j += ",\"looks\":[";
    for (int p = 0; p < 3; ++p) {
        const auto& a = outfits[p];
        std::snprintf(buf, sizeof(buf), "%s[%d,%d,%d,%d]", p ? "," : "", a[0], a[1], a[2], a[3]);
        j += buf;
    }
    j += "],";
    if (journal.hasFocus()) {
        std::snprintf(buf, sizeof(buf),
            "\"focus\":{\"active\":true,\"paused\":%s,\"minutes\":%d,\"remaining\":%.1f,\"progress\":%.4f,\"clock\":\"%s\"},",
            journal.focus.paused ? "true" : "false",
            journal.focus.minutes,
            journal.focus.remaining(epoch),
            journal.focus.progress(epoch),
            journal.focus.clockText(epoch).c_str());
    } else {
        std::snprintf(buf, sizeof(buf),
            "\"focus\":{\"active\":false,\"paused\":false,\"minutes\":25,\"remaining\":0,\"progress\":0,\"clock\":\"25:00\"},");
    }
    j += buf;

    std::snprintf(buf, sizeof(buf),
        "\"today\":{\"minutes\":%d,\"rounds\":%d,\"catches\":%d,\"pets\":%d,\"snacks\":%d,\"playCount\":%d},",
        today.minutes, today.rounds, today.catches, today.pets, today.snacks, today.playCount());
    j += buf;

    j += "\"week\":[";
    for (size_t i = 0; i < week.size(); ++i) {
        if (i) j += ",";
        const auto& w = week[i];
        std::snprintf(buf, sizeof(buf),
            "{\"date\":\"%s\",\"label\":\"%s\",\"shortDate\":\"%s\",\"isToday\":%s,\"minutes\":%d,\"playCount\":%d}",
            w.rec.date.c_str(), w.label.c_str(), w.shortDate.c_str(),
            w.isToday ? "true" : "false", w.rec.minutes, w.rec.playCount());
        j += buf;
    }
    j += "],";

    j += "\"voices\":[";
    for (int i = 0; i < 3; ++i) {
        if (i) j += ",";
        auto bars = sounds.waveformBars(i, 28);
        std::snprintf(buf, sizeof(buf), "{\"custom\":%s,\"duration\":%.2f,\"bars\":[",
                      sounds.hasCustom(i) ? "true" : "false", sounds.durationSeconds(i));
        j += buf;
        for (size_t k = 0; k < bars.size(); ++k) {
            if (k) j += ",";
            j += std::to_string(bars[k]);
        }
        j += "]}";
    }
    j += "]";

    if (!toast.empty()) {
        j += ",\"toast\":\"";
        for (char c : toast) {
            if (c == '"' || c == '\\') j += '\\';
            j += c;
        }
        j += "\"";
    }
    j += "}";
    return j;
}

void pushState(const std::string& toast = "") {
    const bool dressed = syncOutfits();
    if (console.ready) console.postState(buildStateJson(dressed ? toast : "穿搭加载失败，请重新选择"));
}

void greet(double t) {
    static int voice = -1;
    if (anim.scene != Bubbles && anim.scene != Tease && anim.scene != Fetch)
        anim.setScene(Follow, t);
    anim.greet = anim.tap = t;
    anim.both = true;
    int nextV = anim.single() ? anim.first() : anim.nextActive(voice < 0 ? 2 : voice);
    anim.voice = nextV;
    voice = nextV;
    anim.callDuration = quiet ? .82 : sounds.play(voice);
}

void reset();

void startShift(int targetPet = -1) {
    double t = now();
    if (paused) { paused = false; preference(true); }
    fetch.clear();
    playDock.hide();
    anim.setScene(Follow, t);

    int outPet = anim.first();
    int inPet = (targetPet >= 0 && targetPet < 3 && targetPet != outPet)
        ? targetPet
        : (outPet + 1) % 3;

    // Ensure desk/dpi initialized
    POINT cur{};
    GetCursorPos(&cur);
    HMONITOR m = (anim.corner != 0) ? MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY) : monitor({double(cur.x), double(cur.y)});
    anim.desk = area(m);
    anim.dpi = scale(m);
    anim.zoom = anim.dpi * sizes[anim.size];

    Pt spot = anim.a[outPet].placed ? anim.a[outPet].pos : anim.desk.mid();
    if (anim.corner == 1) spot = {anim.desk.l + 115 * anim.dpi, anim.desk.b - 78 * anim.zoom * ratio[outPet]};
    else if (anim.corner == 2) spot = {anim.desk.r - 115 * anim.dpi, anim.desk.b - 78 * anim.zoom * ratio[outPet]};

    ShiftScenario scen = ShiftSession::resolveScenario(shiftStyle, lastShiftScenario, anim.rng);
    lastShiftScenario = int(scen);
    shift.begin(outPet, inPet, scen, spot, anim.desk, anim.side, anim.zoom, t, anim.rng);
    for (auto& l : layers) l.hide();
    rescheduleAutoShift();
    static const char* names[] = {"小白", "66", "饭团"};
    static const char* scenTitles[] = {"对峙吵架", "碰鼻交接", "拍醒催班"};
    char msg[128];
    std::snprintf(msg, sizeof(msg), "换班小剧场 · %s → %s（%s）", names[outPet], names[inPet], scenTitles[int(scen)]);
    pushState(msg);
}

void toggleToyByCode(int code) {
    double t = now();
    shift.active = false;
    if (paused && code != 0) { paused = false; reset(); preference(true); }
    fetch.clear();
    if (code == 0) anim.setScene(Follow, t);
    else if (code == 1) anim.setScene(anim.scene == Bubbles ? Follow : Bubbles, t);
    else if (code == 2) anim.setScene(anim.scene == Tease ? Follow : Tease, t);
    else if (code == 3) anim.setScene(anim.scene == Fetch ? Follow : Fetch, t);
    if (activeToyCode() == 0) playDock.hide();
    pushState();
}

void triggerQuickAction(int id) {
    double t = now();
    if (id >= 1 && id <= 3) {
        toggleToyByCode(id);
    } else if (id == 4) {
        if (paused) { paused = false; reset(); preference(true); }
        anim.triggerActivity(6, t, -1);
        journal.recordPetting();
        pushState();
    } else if (id == 5) {
        if (paused) { paused = false; reset(); preference(true); }
        anim.triggerActivity(5, t, -1);
        journal.recordSnack();
        pushState();
    } else if (id == 6) {
        if (paused) { paused = false; reset(); preference(true); }
        anim.triggerActivity(2, t, -1);
        pushState();
    } else if (id == 7) {
        startShift(-1);
    }
}

void openAltPetMenu(int hitPet, POINT pt) {
    menuOpen = true;
    HMENU m = CreatePopupMenu();
    AppendMenuW(m, MF_STRING, 1, L"换下一位上场（换班交接）");
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    const wchar_t* petNames[] = {L"小白", L"66", L"饭团"};
    for (int i = 0; i < 3; ++i) {
        if (i == hitPet && anim.single()) continue;
        std::wstring lbl = std::wstring(L"换班给 ") + petNames[i];
        AppendMenuW(m, MF_STRING, 10 + i, lbl.c_str());
    }
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(m, MF_STRING, 20, L"摸摸头");
    AppendMenuW(m, MF_STRING, 21, L"喂零食");
    AppendMenuW(m, MF_STRING, 22, L"伸懒腰");
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(m, MF_STRING | (anim.scene == Bubbles ? MF_CHECKED : 0), 31, L"扑泡泡");
    AppendMenuW(m, MF_STRING | (anim.scene == Tease ? MF_CHECKED : 0), 32, L"挥羽毛");
    AppendMenuW(m, MF_STRING | (anim.scene == Fetch ? MF_CHECKED : 0), 33, L"抛接球");
    AppendMenuW(m, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(m, MF_STRING, 40, L"打开爪爪控制台");

    SetForegroundWindow(control);
    int id = TrackPopupMenu(m, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, pt.x, pt.y, 0, control, nullptr);
    PostMessageW(control, WM_NULL, 0, 0);
    DestroyMenu(m);
    menuOpen = false;
    pressed = 0; key = wheel = false;

    double t = now();
    if (id == 1) startShift(-1);
    else if (id >= 10 && id <= 12) startShift(id - 10);
    else if (id == 20) { anim.triggerActivity(6, t, hitPet); journal.recordPetting(); pushState(); }
    else if (id == 21) { anim.triggerActivity(5, t, hitPet); journal.recordSnack(); pushState(); }
    else if (id == 22) { anim.triggerActivity(2, t, hitPet); pushState(); }
    else if (id >= 31 && id <= 33) toggleToyByCode(id - 30);
    else if (id == 40) console.show();
}

struct Volume {
    IMMDeviceEnumerator* devices = nullptr;
    IAudioEndpointVolume* output = nullptr;
    float previous = -1;
    BOOL muted = FALSE;
    double checked = -100;
    void close() {
        if (output) output->Release(); output = nullptr;
        if (devices) devices->Release(); devices = nullptr;
    }
    void sample(double t) {
        if (t - checked > 3.0) {
            checked = t;
            if (!devices) CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                           __uuidof(IMMDeviceEnumerator), reinterpret_cast<void**>(&devices));
            IMMDevice* dev = nullptr;
            if (devices && SUCCEEDED(devices->GetDefaultAudioEndpoint(eRender, eMultimedia, &dev))) {
                IAudioEndpointVolume* next = nullptr;
                if (SUCCEEDED(dev->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(&next)))) {
                    if (output) output->Release();
                    output = next;
                }
                dev->Release();
            }
        }
        float level = 0; BOOL silent = FALSE;
        if (!output || FAILED(output->GetMasterVolumeLevelScalar(&level)) || FAILED(output->GetMute(&silent))) {
            previous = -1;
            return;
        }
        if (previous >= 0 && (previous != level || muted != silent) && !silent && level > 0 && !paused && !quiet && !shift.active &&
            t - anim.greet > max(.95, anim.callDuration))
            greet(t);
        previous = level;
        muted = silent;
    }
} volume;

struct FocusTracker {
    HWND clicked = nullptr;
    double clickTime = -100, checked = -100;
    Pt click;
    bool composing = false;
    std::vector<Box> panels;
    bool candidate(Pt p) { for (auto q : panels) if (q.has(p)) return true; return false; }
    void update(double t) {
        checked = t;
        HWND front = GetForegroundWindow();
        Pt nearPoint = clicked == front && t - clickTime < 45 ? click : anim.keyboardOrigin;
        Box field, caret;
        GUITHREADINFO info{}; info.cbSize = sizeof(info);
        if (front && GetGUIThreadInfo(GetWindowThreadProcessId(front, nullptr), &info)) {
            RECT frame{};
            if (info.hwndFocus && GetWindowRect(info.hwndFocus, &frame)) field = rect(frame);
            if (info.hwndCaret && info.rcCaret.bottom > info.rcCaret.top) {
                RECT r = info.rcCaret;
                MapWindowPoints(info.hwndCaret, nullptr, reinterpret_cast<POINT*>(&r), 2);
                caret = rect(r).plus(1);
                nearPoint = caret.mid();
            } else if (field.valid() && !field.has(nearPoint)) nearPoint = field.mid();
        }
        Box desktop = area(monitor(nearPoint));
        Region freeSpace{desktop, nearPoint, {}};
        if (field.valid() && field.h() < desktop.h() * .54 && field.hits(desktop))
            freeSpace.blocks.push_back(field.plus(10 * anim.dpi));
        else
            freeSpace.blocks.push_back(centered(nearPoint, {desktop.w(), max(caret.h() / 2 + 18 * anim.dpi, (caret.valid() ? 34. : 66.) * anim.dpi)}));
        if (caret.valid()) freeSpace.blocks.push_back(caret.plus(14 * anim.dpi));
        panels.clear(); composing = false;
        EnumWindows([](HWND h, LPARAM ref) -> BOOL {
            auto& self = *reinterpret_cast<FocusTracker*>(ref);
            if (h == GetForegroundWindow() || self.panels.size() >= 26) return FALSE;
            if (!IsWindowVisible(h)) return TRUE;
            DWORD pid = 0; GetWindowThreadProcessId(h, &pid);
            RECT r;
            if (pid == GetCurrentProcessId() || !GetWindowRect(h, &r)) return TRUE;
            Box b = rect(r);
            if (b.w() > 42 && b.h() > 19 && b.w() < 1150 * anim.dpi && b.h() < 520 * anim.dpi)
                self.panels.push_back(b.plus(9 * anim.dpi));
            return TRUE;
        }, reinterpret_cast<LPARAM>(this));
        for (auto q : panels) if (q.hits(desktop)) {
            freeSpace.blocks.push_back(q);
            if (q.hits(centered(nearPoint, {150 * anim.dpi, 120 * anim.dpi}))) composing = true;
        }
        anim.park(freeSpace, t);
    }
} focus;

double lastFrame = -100;
struct FrameClock : AnimationRate {
    HMONITOR display=nullptr;
    void update(HMONITOR m,double t,bool fast,bool resting,bool asleep){
        if(m!=display || t>=nextCheck){
            display=m; nextCheck=t+3;
            MONITORINFOEXW mi{}; mi.cbSize=sizeof(mi);
            DEVMODEW mode{}; mode.dmSize=sizeof(mode);
            BOOL animations=TRUE;
            SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&animations,0);
            SYSTEM_POWER_STATUS battery{};
            GetSystemPowerStatus(&battery);
            ceiling=60;
            if(animations && !battery.SystemStatusFlag && GetMonitorInfoW(m,&mi)
               && EnumDisplaySettingsW(mi.szDevice,ENUM_CURRENT_SETTINGS,&mode) && mode.dmDisplayFrequency>1)
                ceiling=min(120.,double(mode.dmDisplayFrequency));
        }
        tick(t,fast,resting,asleep,highFrameRate);
    }
} cadence;
HMONITOR screen = nullptr;

void reset() {
    fetch.clear();
    shift.active = false;
    playDock.hide();
    anim.reset(now());
    key = wheel = false;
    pressed = 0;
    screen = nullptr;
    for (auto& l : layers) l.hide();
    PlaySoundW(nullptr, nullptr, 0);
}

void frame(double t) {
    if (!pawCursor.update(instance, pawCursorEnabled && !paused ? anim.first() : -1)) {
        if (pawCursorEnabled) {
            pawCursorEnabled = false;
            pawCursor.restore();
            preference(true);
        }
        pushState(pawCursor.message());
    }
    // Native file and voice pickers run nested message loops with a disabled owner.
    if (paused || menuOpen || (console.hwnd && !IsWindowEnabled(console.hwnd))) {
        cadence.rate=12;
        for (auto& l : layers) l.hide();
        playDock.hide();
        key = wheel = false;
        pressed = 0;
        return;
    }

    // Active ShiftChange handover sequence takes priority on desktop layers!
    if (shift.active) {
        cadence.rate=60;
        playDock.hide();
        layers[3].hide();
        auto due = shift.consumeVoiceCues(t);
        if (shiftSoundEnabled && !journal.isFocusing()) {
            for (int vp : due) sounds.play(vp);
        }
        ShiftFrame sf = shift.sample(t);
        int minCanvas = int(std::ceil(240 * anim.dpi));
        for (int i = 0; i < 3; ++i) {
            if (i != sf.outgoing.pet && i != sf.incoming.pet) layers[i].hide();
        }
        if (sf.outgoing.alpha > 0.01 && layers[sf.outgoing.pet].begin(sf.outgoing.factor, minCanvas)) {
            layers[sf.outgoing.pet].renderShift(sf.outgoing, t, anim.dpi, outlined, expandedMotion);
            layers[sf.outgoing.pet].show(sf.outgoing.pos, sf.outgoing.alpha);
        } else {
            layers[sf.outgoing.pet].hide();
        }
        if (sf.incoming.alpha > 0.01 && layers[sf.incoming.pet].begin(sf.incoming.factor, minCanvas)) {
            layers[sf.incoming.pet].renderShift(sf.incoming, t, anim.dpi, outlined, expandedMotion);
            layers[sf.incoming.pet].show(sf.incoming.pos, sf.incoming.alpha);
            layers[sf.incoming.pet].stackAfter(HWND_TOPMOST);
        } else {
            layers[sf.incoming.pet].hide();
        }
        if (sf.finished) {
            int nextPet = shift.incomingPet;
            Pt finalPos = shift.deskSpot;
            shift.active = false;
            anim.setRosterMask(1 << nextPet);
            anim.reset(t);
            anim.a[nextPet].pos = finalPos;
            anim.a[nextPet].placed = true;
            preference(true);
            pushState();
        }
        key = wheel = false; pressed = 0;
        return;
    }

    double dt = limit(t - lastFrame, .001, .08);
    lastFrame = t;
    POINT cursor{};
    if (!GetCursorPos(&cursor)) return;
    Pt p{double(cursor.x), double(cursor.y)};
    bool moved = (p - anim.pointer).length() > 0;
    anim.pointer = p;

    // Quick toy dismiss via Esc key or desktop right-click (when not holding Alt or clicking PlayDock)
    int toyCode = activeToyCode();
    bool escNow = (GetAsyncKeyState(VK_ESCAPE) & 0x8000) != 0;
    if (toyCode != 0 && escNow && !escDownPrev && !quickPlay.visible && GetForegroundWindow() != console.hwnd) {
        escDownPrev = escNow;
        toggleToyByCode(0);
        return;
    }
    escDownPrev = escNow;
    bool altDown = (GetAsyncKeyState(VK_MENU) & 0x8000) != 0;
    if (toyCode != 0 && pressed == 2 && !altDown && !playDock.containsScreenPoint(cursor)) {
        pressed = 0;
        toggleToyByCode(0);
        return;
    }

    // Alt + Left-Click -> pet (摸摸头); Alt + Right-Click -> ShiftChange & Quick Menu!
    if (optionTouch && altDown && (pressed == 1 || pressed == 2)) {
        int hitPet = -1;
        for (int i : {1, 2, 0}) {
            if (!anim.active(i) || !anim.a[i].placed) continue;
            double rad = 64.0 * anim.zoom * ratio[i];
            if ((p - anim.a[i].pos).length() <= rad) { hitPet = i; break; }
        }
        if (hitPet >= 0) {
            int btn = pressed;
            pressed = 0;
            if (btn == 1) {
                anim.triggerActivity(6, t, hitPet);
                journal.recordPetting();
                pushState();
            } else {
                openAltPetMenu(hitPet, cursor);
                return;
            }
        }
    }

    HWND front = GetForegroundWindow();
    Box panel{};
    RECT bounds{};
    if (front && front == console.hwnd && !IsIconic(front) &&
        GetWindowRect(front, &bounds) && PtInRect(&bounds, cursor)) {
        panel = rect(bounds);
    }
    bool selecting = anim.scene == Writing && focus.candidate(p);
    if (pressed == 1 && !selecting) { focus.click = p; focus.clickTime = t; focus.clicked = front; }

    const bool fixedCorner = anim.corner != 0 && anim.scene == Follow;
    HMONITOR pointerScreen = !fixedCorner || pawCursorEnabled ? monitor(p) : nullptr;
    if (pawCursorEnabled) pawCursor.pointingAt(pointerScreen);
    HMONITOR m = fixedCorner ? MonitorFromPoint({0, 0}, MONITOR_DEFAULTTOPRIMARY) : pointerScreen;
    if (m != screen) {
        fetch.clear();
        screen = m;
        anim.desk = area(m);
        anim.dpi = scale(m);
        anim.zoom = anim.dpi * sizes[anim.size];
        if (anim.scene == Writing) { anim.cast(); focus.checked = -100; }
    }

    // Sync Floating Active Toy Dock on the current monitor
    playDock.sync(activeToyCode(), anim.desk, anim.dpi);

    bool down = (GetAsyncKeyState(VK_LBUTTON) | GetAsyncKeyState(VK_RBUTTON) | GetAsyncKeyState(VK_MBUTTON)) & 0x8000;
    if (key && anim.keyboard && t - anim.greet > .24 && front != console.hwnd) {
        if (anim.scene != Writing) focus.checked = -100;
        anim.hit(t);
    }
    if (anim.scene == Writing) {
        if (pressed && !selecting) { anim.keyboardOrigin = p; focus.checked = -100; }
        if (t - focus.checked > .10) focus.update(t);
        double age = t - anim.lastKey;
        if (age > (focus.composing ? 9 : 3.45) || (age > .85 && !selecting && (pressed || (!focus.composing && (anim.keyboardOrigin - p).length() > 100 * anim.dpi))))
            anim.setScene(Follow, t);
    }
    anim.input(t, moved, pressed, wheel, down);
    key = wheel = false;
    pressed = 0;

    bool hasActivity = false;
    for (int i = 0; i < 3; ++i) if (anim.active(i) && anim.a[i].activity) hasActivity = true;
    bool sleep = !hasActivity && ((anim.scene == Sleep && t - anim.start > 5.9) ||
                 ((anim.single() || anim.corner != 0 || anim.focusCalm) && anim.scene == Follow && t - anim.lastMove > 7.7));
    bool resting=!hasActivity && ((anim.scene==Writing && t-anim.lastKey>2.05) ||
        (anim.scene==Follow && t-anim.lastMove>2.5 && t-anim.greet>2.5));
    cadence.update(m,t,moved && anim.scene==Follow && !anim.corner,resting,sleep);
    bool paint=cadence.paint(t);

    if (anim.scene == Fetch) fetch.step(anim, t, dt, expandedMotion);
    else {
        fetch.clear();
        anim.advance(t, dt, down, panel);
        if (anim.bubbleJustPopped) {
            journal.recordCatch();
            pushState();
        }
    }

    for (int i : {0, 2, 1}) {
        Layer& l = layers[i];
        if (!anim.active(i) || anim.alpha < .002) { l.hide(); continue; }
        if (!paint && l.visible) { l.move(anim.a[i].pos); continue; }
        if (l.begin(anim.zoom * ratio[i])) {
            l.render(anim.a[i], i, t, anim.scene == Fetch && fetch.holder == i, outlined, expandedMotion, fetch.carry.angle);
            l.show(anim.a[i].pos, anim.alpha);
        }
    }
    Layer& toy = layers[3];
    if (anim.toyAlpha > .002 && toy.begin(anim.zoom)) {
        if (anim.scene == Bubbles) {
            toy.bubble(t, anim.bubblePopped, anim.bubbleBorn, anim.bubblePopTime);
        } else {
            bool fetching = anim.scene == Fetch;
            toy.toy(anim.toyAngle, t, anim.scene == Ball || fetching, fetching ? fetch.ballScale : 1, fetching ? fetch.height : 0);
        }
        toy.show(anim.toy, anim.toyAlpha);
        toy.stackAfter(HWND_TOPMOST);
    } else toy.hide();
}

std::string jsonStr(const std::string& json, const char* key) {
    std::string pat = std::string("\"") + key + "\":\"";
    size_t p = json.find(pat);
    if (p == std::string::npos) return {};
    p += pat.size();
    size_t e = json.find('"', p);
    return e == std::string::npos ? std::string{} : json.substr(p, e - p);
}

int jsonInt(const std::string& json, const char* key, int fallback = 0) {
    std::string pat = std::string("\"") + key + "\":";
    size_t p = json.find(pat);
    if (p == std::string::npos) return fallback;
    p += pat.size();
    return std::atoi(json.c_str() + p);
}

// Pass only the executable basename, layout language and a typing pulse.
void pluginSignals(){
    if(!link.localFlags)return;
    HWND front=GetForegroundWindow();
    DWORD pid=0;
    DWORD tid=GetWindowThreadProcessId(front,&pid);
    std::string app,lang,layoutName;
    if(link.localFlags&1){
        wchar_t code[16]{};
        LANGID layout=LOWORD(GetKeyboardLayout(tid));
        if(GetLocaleInfoW(MAKELCID(layout,SORT_DEFAULT),LOCALE_SISO639LANGNAME,code,16))
            lang=ConsoleWindow::toUtf8(code);
        else lang="other";
        wchar_t name[128]{};
        if(GetLocaleInfoW(MAKELCID(layout,SORT_DEFAULT),LOCALE_SLOCALIZEDDISPLAYNAME,name,128))
            layoutName=ConsoleWindow::toUtf8(name);
    }
    if((link.localFlags&2)&&pid&&pid!=GetCurrentProcessId()){
        HANDLE process=OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid);
        if(process){
            wchar_t file[1024]{};
            DWORD size=1024;
            if(QueryFullProcessImageNameW(process,0,file,&size)){
                const wchar_t* name=wcsrchr(file,L'\\');
                if(name)app=ConsoleWindow::toUtf8(name+1);
            }
            CloseHandle(process);
        }
    }
    if(app.find_first_of("\"\\\r\n\t")!=std::string::npos)app.clear();
    if(layoutName.find_first_of("\"\\\r\n\t")!=std::string::npos)layoutName.clear();
    link.signal="{\"type\":\"signal\",\"layout\":\""+layoutName+"\",\"language\":\""+lang+"\",\"app\":\""+app+"\",\"typing\":"+(pluginKey?"true}":"false}");
    pluginKey=false;
}

void bridgeTick(){
    if(!link.process)return;
    bool silent=bridgeQuiet||paused||anim.focusCalm||anim.scene==Writing||shift.active||menuOpen;
    WORD lang=0;
    if(shareInput){
        DWORD thread=GetWindowThreadProcessId(GetForegroundWindow(),nullptr);
        lang=PRIMARYLANGID(LOWORD(GetKeyboardLayout(thread)));
    }
    pluginSignals();
    auto flag=[](bool v){return v?"true":"false";};
    std::string roster="[";
    for(int i=0;i<3;i++)if(anim.active(i)){
        if(roster.size()>1)roster+=",";
        roster+=i==0?"\"bai\"":i==1?"\"liu\"":"\"fan\"";
    }
    roster+="]";
    char state[768];
    std::snprintf(state,sizeof(state),
        "{\"type\":\"settings\",\"quiet\":%s,\"controls\":%s,\"interactive\":%s,"
        "\"focusing\":%s,\"hidden\":%s,\"codex\":%s,\"input\":%s,\"roster\":%s,\"corner\":%d,\"size\":%d%s}",
        flag(silent),flag(bridgeControls),flag(bridgeInteractive),flag(anim.focusCalm),flag(paused),flag(bridgeCodex),
        flag(inputBuddy),roster.c_str(),anim.corner,anim.size,
        !shareInput?"":lang==LANG_CHINESE?",\"imeLanguage\":\"zh\"":lang==LANG_ENGLISH?",\"imeLanguage\":\"en\"":",\"imeLanguage\":\"other\"");
    std::string line;
    if(!link.poll(state,line)){
        link.stop();bridgeEnabled=false;console.postState("{\"bridgeCards\":[]}");
        pushState("本机连接已中断，请重新开启");return;
    }
    if(!line.empty()){
        auto a=line.find('\t'),b=line.find('\t',a+1);
        if(a==line.npos||b==line.npos)return;
        auto snapshot=line.substr(b+1);
        if(console.ready && snapshot!=link.lastCards){link.lastCards=snapshot;console.postState(snapshot);}
        link.caption=ConsoleWindow::toWide(line.substr(a+1,b-a-1));
        int action=0,pet=-1,value=0;
        int flags=0;
        if(std::sscanf(line.c_str(),"%d %d %d %d",&action,&pet,&value,&flags)!=4||pet < -1||pet>2)return;
        link.localFlags=flags&3;
        if(localRules!=(link.localFlags!=0)){localRules=link.localFlags!=0;preference(true);}
        if(action==20&&!silent)anim.hit(now());
        if(action==21&&!silent)anim.thinkAt=now();
        if(action>0&&action<10&&!silent){
            if(action<=6)anim.triggerActivity(action,now(),pet);
            else if(action==7)greet(now());
            else anim.setScene(action==8?Sleep:Chase,now());
        }
        if(action>=10&&action<=19&&bridgeControls){
            if(action<=13)toggleToyByCode(action==13?0:action-9);
            if(action==14||action==15){paused=action==15;reset();}
            if(action==16&&value>=0&&value<=2){anim.corner=value;screen=nullptr;}
            if(action==17&&value>=1&&value<=180)journal.startFocus(value);
            if(action==18)journal.endFocus();
            if(action==19&&pet>=0){anim.setRosterMask(1<<pet);reset();}
            anim.focusCalm=journal.isFocusing();preference(true);updateTrayTip();pushState();
        }
    }
    int i=anim.first();
    link.place(control,anim.a[i].pos,anim.desk,anim.dpi,silent||!layers[i].visible);
}

void handleUiCommand(const std::string& msg) {
    std::string cmd = jsonStr(msg, "cmd");
    double t = now();
    if (cmd == "voicePlay" || cmd == "voiceImport" || cmd == "voiceReset") {
        int pet = jsonInt(msg, "pet", -1);
        if (pet < 0 || pet > 2) return;
    }
    if (cmd=="market"){
        if(!link.process&&!link.start(false)){pushState("无法打开插件市场，请检查 paw.exe");return;}
        if(msg.size()<8192&&link.replies.size()<16)link.replies.push_back(msg);
        else pushState("操作频繁，请稍后重试");
        return;
    }
    if (cmd=="bridgeReply"){
        if(bridgeEnabled && msg.size()<8192 && link.replies.size()<16)link.replies.push_back(msg);
        else pushState("连接忙，请稍后重试");
        return;
    }
    if (cmd == "ready" || cmd == "sync") {
        link.lastCards.clear();
        if (cmd == "ready") console.ready = true;
        pushState();
        console.flushPage();
        return;
    }
    if (cmd == "hideWindow") { console.hide(); return; }
    if (cmd == "quitApp") { PostMessageW(control, WM_CLOSE, 0, 0); return; }
    if (cmd == "setLook") {
        const int pet = jsonInt(msg, "pet", -1);
        const WardrobeItems look{jsonInt(msg,"outfit",-1),jsonInt(msg,"neck",-1),
                                 jsonInt(msg,"eyes",-1),jsonInt(msg,"hat",-1)};
        if (pet < 0 || pet > 2 || !isValidOutfit(look)) return;
        const auto previous = outfits[pet];
        outfits[pet] = look;
        if (!syncOutfits()) {
            outfits[pet] = previous;
            syncOutfits();
            pushState("穿搭加载失败，已保留上次搭配");
        } else {
            preference(true);
            pushState();
        }
        return;
    }
    if (cmd == "sticker") {
        const int ticket = jsonInt(msg, "ticket", -1);
        auto status = StickerOutput::deliver(console.hwnd, jsonStr(msg,"action"),
                                             jsonStr(msg,"format"), jsonStr(msg,"data"));
        console.postState("{\"stickerResult\":" + std::to_string(ticket) + ",\"status\":\"" + status + "\"}");
        return;
    }
    if (cmd == "setRosterMask") {
        int m = jsonInt(msg, "value", 7);
        if (m < 1 || m > 7) return;
        int oldMask = anim.effectiveMask();
        bool oldSingle = (oldMask == 1 || oldMask == 2 || oldMask == 4);
        bool newSingle = (m == 1 || m == 2 || m == 4);
        if (shiftAnimateOnSwitch && !paused && oldSingle && newSingle && oldMask != m) {
            int target = (m == 1) ? 0 : (m == 2 ? 1 : 2);
            startShift(target);
            return;
        }
        shift.active = false;
        anim.setRosterMask(m);
        paused = false;
        reset();
        preference(true);
        pushState();
    } else if (cmd == "shiftNext") {
        startShift(-1);
    } else if (cmd == "shiftTo") {
        startShift(jsonInt(msg, "pet", -1));
    } else if (cmd == "setShiftStyle") {
        shiftStyle = int(limit(jsonInt(msg, "value", 0), 0, 3));
        preference(true);
        pushState();
    } else if (cmd == "setShiftAutoMinutes") {
        shiftAutoMinutes = int(limit(jsonInt(msg, "value", 0), 0, 180));
        rescheduleAutoShift();
        preference(true);
        pushState();
    } else if (cmd == "setCorner") {
        anim.corner = int(limit(jsonInt(msg, "value", 0), 0, 2));
        screen = nullptr;
        preference(true);
        pushState();
    } else if (cmd == "setSize") {
        anim.size = int(limit(jsonInt(msg, "value", 0), 0, 2));
        screen = nullptr;
        preference(true);
        pushState();
    } else if (cmd == "setTempo") {
        anim.tempo = int(limit(jsonInt(msg, "value", 0), 0, 2));
        preference(true);
        pushState();
    } else if (cmd == "setSky") {
        skyMode = int(limit(jsonInt(msg, "value", 0), 0, 2));
        preference(true);
        pushState();
    } else if (cmd == "toggleHidden") {
        paused = !paused;
        reset();
        preference(true);
        pushState();
    } else if (cmd == "toggleOption") {
        std::string opt = jsonStr(msg, "name");
        if (opt == "keyboard") anim.keyboard = !anim.keyboard;
        else if (opt == "quiet") { quiet = !quiet; if (quiet) PlaySoundW(nullptr, nullptr, 0); }
        else if (opt == "allowSpin") anim.allowSpin = !anim.allowSpin;
        else if (opt == "bridgeInteractive") bridgeInteractive = !bridgeInteractive;
        else if (opt == "bridgeControls") bridgeControls = !bridgeControls;
        else if (opt == "bridgeCodex") bridgeCodex = !bridgeCodex;
        else if (opt == "inputBuddy"){
            if(!inputBuddy&&!link.process&&!link.start(false)){pushState("输入法插件启动失败");return;}
            inputBuddy=!inputBuddy;
        }
        else if (opt == "shareInput") shareInput = !shareInput;
        else if (opt == "bridgeQuiet") bridgeQuiet = !bridgeQuiet;
        else if (opt=="bridgeEnabled"){
            if(bridgeEnabled){
                link.stop();bridgeEnabled=false;console.postState("{\"bridgeCards\":[]}");
                if(!link.start(false))pushState("插件服务启动失败");
            }
            else if(!(bridgeEnabled=link.start())){pushState("无法启动本机连接，请检查 paw.exe");return;}
        }
        else if (opt == "highFrameRate") highFrameRate = !highFrameRate;
        else if (opt == "expandedMotion") expandedMotion = !expandedMotion;
        else if (opt == "outlined") outlined = !outlined;
        else if (opt == "optionTouch") optionTouch = !optionTouch;
        else if (opt == "pawCursorEnabled") pawCursorEnabled = !pawCursorEnabled;
        else if (opt == "autostart") setAutostart(!getAutostart());
        else if (opt == "autoGlasses") autoGlasses = !autoGlasses;
        else if (opt == "shiftAnimateOnSwitch") shiftAnimateOnSwitch = !shiftAnimateOnSwitch;
        else if (opt == "shiftSoundEnabled") shiftSoundEnabled = !shiftSoundEnabled;
        preference(true);
        pushState();
    } else if (cmd == "toggleToy") {
        std::string toy = jsonStr(msg, "name");
        if (toy == "bubbles") toggleToyByCode(1);
        else if (toy == "feather") toggleToyByCode(2);
        else if (toy == "fetch") toggleToyByCode(3);
        else toggleToyByCode(0);
    } else if (cmd == "triggerActivity") {
        int act = jsonInt(msg, "activity", 0);
        int pet = jsonInt(msg, "pet", -1);
        if (!paused && !shift.active) anim.triggerActivity(act, t, pet);
        if (act == 5) journal.recordSnack();
        else if (act == 6) journal.recordPetting();
        pushState();
    } else if (cmd == "greet") {
        if (paused) { paused = false; reset(); preference(true); }
        greet(t);
        pushState();
    } else if (cmd == "startFocus") {
        int mins = jsonInt(msg, "minutes", 25);
        journal.startFocus(mins);
        anim.focusCalm = journal.isFocusing();
        updateTrayTip();
        pushState("已开启安静陪工专注模式");
    } else if (cmd == "toggleFocus") {
        journal.toggleFocus();
        anim.focusCalm = journal.isFocusing();
        updateTrayTip();
        pushState();
    } else if (cmd == "endFocus") {
        journal.endFocus();
        anim.focusCalm = false;
        updateTrayTip();
        pushState("已结束本轮专注");
    } else if (cmd == "voicePlay") {
        sounds.play(jsonInt(msg, "pet", 0), console.hwnd);
    } else if (cmd == "voiceImport") {
        if (sounds.importFor(console.hwnd, jsonInt(msg, "pet", 0))) {
            volume.previous = -1;
            pushState("已保存自定义叫声");
        }
    } else if (cmd == "voiceReset") {
        if (sounds.resetFor(console.hwnd, jsonInt(msg, "pet", 0))) {
            pushState("已恢复默认叫声");
        }
    }
}

void menu() {
    menuOpen = true;
    HMENU root = CreatePopupMenu(), subSize = CreatePopupMenu(), subCorner = CreatePopupMenu(), subFocus = CreatePopupMenu();
    auto add = [&](UINT id, const wchar_t* label, bool checked = false) {
        AppendMenuW(root, MF_STRING | (checked ? MF_CHECKED : 0), id, label);
    };
    auto sep = [&]() { AppendMenuW(root, MF_SEPARATOR, 0, nullptr); };

    add(100, L"打开爪爪");
    add(102, L"衣橱");
    add(103, L"做表情");
    add(101, L"换班交接（小剧场）");
    sep();

    int m = anim.effectiveMask();
    add(1, L"三只一起走", m == 7);
    add(2, L"小白　萨摩耶 ♀", m == 1);
    add(3, L"66　孟加拉豹猫 ♀", m == 2);
    add(4, L"饭团　暹罗猫 ♀", m == 4);
    sep();

    const wchar_t* cornerText[] = {L"跟随鼠标", L"左下角停靠", L"右下角停靠"};
    for (int i = 0; i < 3; ++i)
        AppendMenuW(subCorner, MF_STRING | (anim.corner == i ? MF_CHECKED : 0), 60 + i, cornerText[i]);
    AppendMenuW(root, MF_POPUP, reinterpret_cast<UINT_PTR>(subCorner), L"桌面方位");

    const wchar_t* sizesText[] = {L"适中", L"迷你", L"放大"};
    for (int i = 0; i < 3; ++i)
        AppendMenuW(subSize, MF_STRING | (anim.size == i ? MF_CHECKED : 0), 10 + i, sizesText[i]);
    AppendMenuW(root, MF_POPUP, reinterpret_cast<UINT_PTR>(subSize), L"宠物大小");

    sounds.menu(root);
    add(15, L"打字时拍键盘", anim.keyboard);
    add(16, L"调音量时叫一声", !quiet);
    add(80, L"高帧率跟随", highFrameRate);
    add(81, L"动作扩帧", expandedMotion);
    add(82, L"AI 互联");
    add(17, L"白色贴纸描边", outlined);
    add(18, L"爪爪指针", pawCursorEnabled);
    sep();

    add(29, anim.scene == Bubbles ? L"收起泡泡" : L"吹泡泡玩", anim.scene == Bubbles);
    add(20, anim.scene == Tease ? L"收起羽毛" : L"逗猫羽毛", anim.scene == Tease);
    add(28, anim.scene == Fetch ? L"收起小球" : L"甩球给她们", anim.scene == Fetch);
    if (!anim.single()) {
        add(21, L"玩一会儿");
        add(22, L"满屏追逐");
        add(25, L"一起睡觉");
    }
    add(26, L"打个招呼");
    sep();

    if (journal.hasFocus()) {
        AppendMenuW(subFocus, MF_STRING, 70, journal.focus.paused ? L"继续专注" : L"暂停专注");
        AppendMenuW(subFocus, MF_STRING, 71, L"结束本轮");
    } else {
        AppendMenuW(subFocus, MF_STRING, 72, L"专注 15 分钟");
        AppendMenuW(subFocus, MF_STRING, 73, L"专注 25 分钟");
        AppendMenuW(subFocus, MF_STRING, 74, L"专注 45 分钟");
    }
    AppendMenuW(root, MF_POPUP, reinterpret_cast<UINT_PTR>(subFocus), L"一起专注");

    add(27, paused ? L"显示桌面宠物" : L"暂时隐藏桌宠");
    sep();
    add(30, L"退出爪爪");

    POINT p;
    GetCursorPos(&p);
    SetForegroundWindow(control);
    int id = TrackPopupMenu(root, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, p.x, p.y, 0, control, nullptr);
    PostMessageW(control, WM_NULL, 0, 0);
    DestroyMenu(root);

    if (id >= int(PetVoices::baseID) && id < int(PetVoices::baseID) + 9) {
        for (auto& l : layers) l.hide();
        sounds.select(control, UINT(id));
        volume.previous = -1;
        pushState();
    }
    key = wheel = false;
    pressed = 0;
    menuOpen = false;

    if (id == 30) { DestroyWindow(control); return; }
    if (id == 100) { console.show(); return; }
    if (id == 101) { startShift(-1); return; }
    if (id == 102 || id == 103) { console.show(id == 102 ? "wardrobe" : "stickers"); return; }
    if (id == 1) { anim.setRosterMask(7); paused = false; reset(); }
    else if (id >= 2 && id <= 4) {
        int nextPet = id - 2;
        if (shiftAnimateOnSwitch && !paused && anim.single() && anim.first() != nextPet) {
            startShift(nextPet);
            return;
        }
        anim.setRosterMask(1 << nextPet); paused = false; reset();
    }
    else if (id >= 10 && id <= 12) { anim.size = id - 10; reset(); }
    else if (id >= 60 && id <= 62) { anim.corner = id - 60; screen = nullptr; }
    else if (id == 15) anim.keyboard = !anim.keyboard;
    else if (id == 16) { quiet = !quiet; if (quiet) PlaySoundW(nullptr, nullptr, 0); }
    else if (id == 80) highFrameRate = !highFrameRate;
    else if (id == 81) expandedMotion = !expandedMotion;
    else if (id == 82) { console.show("bridge"); return; }
    else if (id == 17) outlined = !outlined;
    else if (id == 18) pawCursorEnabled = !pawCursorEnabled;
    else if (id == 27) { paused = !paused; reset(); }
    else if (id == 70) { journal.toggleFocus(); anim.focusCalm = journal.isFocusing(); updateTrayTip(); }
    else if (id == 71) { journal.endFocus(); anim.focusCalm = false; updateTrayTip(); }
    else if (id == 72) { journal.startFocus(15); anim.focusCalm = true; updateTrayTip(); }
    else if (id == 73) { journal.startFocus(25); anim.focusCalm = true; updateTrayTip(); }
    else if (id == 74) { journal.startFocus(45); anim.focusCalm = true; updateTrayTip(); }
    else if ((id >= 20 && id <= 26) || id == 28 || id == 29) {
        if (paused) { paused = false; reset(); }
        fetch.clear();
        if (id == 26) greet(now());
        else if (id == 28) toggleToyByCode(3);
        else if (id == 29) toggleToyByCode(1);
        else if (id == 20) toggleToyByCode(2);
        else anim.setScene(Scene(Tease + id - 20), now());
    }
    if ((id >= 1 && id <= 18) || (id >= 60 && id <= 62) || id == 27 || id == 80 || id == 81) preference(true);
    pushState();
}

void listen(HRAWINPUT event) {
    // Request keyboard device headers only. No keyboard payload, hook or key log.
    RAWINPUTHEADER header{}; UINT bytes = sizeof(header);
    if (GetRawInputData(event, RID_HEADER, &header, &bytes, sizeof(header)) == UINT(-1)) return;
    if (header.dwType == RIM_TYPEKEYBOARD) { key = true; if(link.localFlags&2)pluginKey=true; return; }
    if (header.dwType != RIM_TYPEMOUSE) return;
    RAWINPUT raw{}; bytes = sizeof(raw);
    if (GetRawInputData(event, RID_INPUT, &raw, &bytes, sizeof(header)) == UINT(-1)) return;
    USHORT flags = raw.data.mouse.usButtonFlags;
    if (flags & RI_MOUSE_LEFT_BUTTON_DOWN) pressed = 1;
    if (flags & (RI_MOUSE_RIGHT_BUTTON_DOWN | RI_MOUSE_MIDDLE_BUTTON_DOWN)) pressed = 2;
    if (flags & (RI_MOUSE_WHEEL | RI_MOUSE_HWHEEL | RI_MOUSE_MIDDLE_BUTTON_DOWN)) wheel = true;
}

LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (hwnd == control) {
        if (msg == UI_DIALOG) {
            if (dialogQueue.empty()) return 0;
            auto request = std::move(dialogQueue.front());
            dialogQueue.pop_front();
            handleUiCommand(request);
            return 0;
        }
        if (msg == taskbar && taskbar) {
            icon.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
            Shell_NotifyIconW(NIM_ADD, &icon);
            return 0;
        }
        switch (msg) {
        case SHOW_CONSOLE:
            console.show();
            return 0;
        case WM_HOTKEY:
            if (wp == HOTKEY_QUICKPLAY) {
                POINT cur{}; GetCursorPos(&cur);
                HMONITOR m = monitor({double(cur.x), double(cur.y)});
                quickPlay.toggle(cur, area(m), scale(m), activeToyCode());
            }
            return 0;
        case WM_COMMAND:
            if(link.bubble && HWND(lp)==link.bubble){console.show("bridge");return 0;}
            break;
        case WM_TIMER:
            if(wp==4){bridgeTick();return 0;}
            if (wp == 1 && !menuOpen) frame(now());
            else if (wp == 2 && !menuOpen) volume.sample(now());
            else if (wp == 3) {
                int finished = journal.settle();
                anim.focusCalm = journal.isFocusing();
                if (finished > 0) {
                    showBreakNotification(finished);
                    if (!quiet && !paused) greet(now());
                    updateTrayTip();
                    pushState("太棒了！本轮专注已完成，起来伸个懒腰吧");
                } else if (journal.hasFocus()) {
                    updateTrayTip();
                    if (console.hwnd && IsWindowVisible(console.hwnd) && !IsIconic(console.hwnd)) pushState();
                }
                // Auto-rotation ShiftChange timer
                if (shiftAutoMinutes > 0 && nextAutoShiftEpoch > 0 && !paused && !shift.active &&
                    !journal.isFocusing() && activeToyCode() == 0) {
                    if (Journal::nowEpoch() >= nextAutoShiftEpoch) {
                        startShift(-1);
                    } else if (console.hwnd && IsWindowVisible(console.hwnd) && (Journal::nowEpoch() % 30 == 0)) {
                        pushState();
                    }
                }
            }
            return 0;
        case WM_INPUT:
            if (!paused && !menuOpen) listen(reinterpret_cast<HRAWINPUT>(lp));
            break;
        case WM_SETTINGCHANGE:
            if (wp == SPI_SETCURSORS || wp == SPI_SETCLIENTAREAANIMATION) pawCursor.invalidate();
            [[fallthrough]];
        case WM_POWERBROADCAST: cadence.nextCheck=0; break;
        case WM_DISPLAYCHANGE:
            pawCursor.invalidate();
            cadence.nextCheck=0;
            screen = nullptr;
            break;
        case TRAY:
            if (!menuOpen) {
                if (lp == WM_LBUTTONUP || lp == WM_LBUTTONDBLCLK) console.show();
                else if (lp == WM_RBUTTONUP) menu();
            }
            return 0;
        case WM_ENDSESSION:
            if (wp) pawCursor.restore();
            return 0;
        case WM_DESTROY:
            link.stop();
            pawCursor.restore();
            UnregisterHotKey(control, HOTKEY_QUICKPLAY);
            Shell_NotifyIconW(NIM_DELETE, &icon);
            playDock.destroy();
            quickPlay.destroy();
            console.destroy();
            PostQuitMessage(0);
            return 0;
        }
    } else {
        if (msg == WM_NCHITTEST) return HTTRANSPARENT;
        if (msg == WM_MOUSEACTIVATE) return MA_NOACTIVATE;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int run(bool startMinimized) {
    auto setDpi = reinterpret_cast<BOOL(WINAPI*)(HANDLE)>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetProcessDpiAwarenessContext"));
    if (!setDpi || !setDpi(reinterpret_cast<HANDLE>(-4))) SetProcessDPIAware();
    if (!portraits.load(instance)) {
        MessageBoxW(nullptr, L"无法载入宠物动作图。请重新安装完整的爪爪客户端。", L"爪爪", MB_OK | MB_ICONERROR);
        return 7;
    }
    WNDCLASSW wc{};
    wc.lpfnWndProc = proc;
    wc.hInstance = instance;
    wc.lpszClassName = wn;
    if (!RegisterClassW(&wc)) return 2;
    control = CreateWindowExW(WS_EX_TOOLWINDOW, wn, controlTitle(), WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, instance, nullptr);
    if (!control) return 3;
    for (int i : {0, 2, 1, 3}) {
        auto flags = WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
        layers[i].hwnd = CreateWindowExW(flags, wn, L"", WS_POPUP, 0, 0, 2, 2, nullptr, nullptr, instance, nullptr);
        if (!layers[i].hwnd) return 4;
    }
    RAWINPUTDEVICE inputs[] = {{1, 2, RIDEV_INPUTSINK, control}, {1, 6, RIDEV_INPUTSINK, control}};
    if (!RegisterRawInputDevices(inputs, 2, sizeof(RAWINPUTDEVICE))) return 5;
    RegisterHotKey(control, HOTKEY_QUICKPLAY, MOD_ALT, 'P');

    taskbar = RegisterWindowMessageW(L"TaskbarCreated");
    icon.cbSize = sizeof(icon);
    icon.hWnd = control;
    icon.uID = 1;
    icon.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
    icon.uCallbackMessage = TRAY;
    icon.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(101));
    if (!icon.hIcon) icon.hIcon = LoadIconW(nullptr, IDI_APPLICATION);
    lstrcpynW(icon.szTip, trayTitle, 128);
    if (!Shell_NotifyIconW(NIM_ADD, &icon)) return 6;

    playDock.create(instance);
    playDock.onSelectToy = [](int code) { toggleToyByCode(code); };
    quickPlay.create(instance);
    quickPlay.onAction = [](int id) { triggerQuickAction(id); };

    sounds.load(instance);
    journal.init();
    preference(false);
    syncOutfits();
    anim.focusCalm = journal.isFocusing();
    anim.rng = unsigned(GetTickCount64()) | 1;
    reset();
    updateTrayTip();

    console.onMessage = [](const std::string& message) {
        // A native file picker must open outside a WebView2 event callback.
        if (message.size() > 24 * 1024 * 1024) return;
        const auto cmd = jsonStr(message, "cmd");
        if (cmd == "sticker" || cmd == "voiceImport" || cmd == "voiceReset" || cmd == "voicePlay") {
            if (dialogQueue.size() < 4) {
                dialogQueue.emplace_back(message);
                if (PostMessageW(control, UI_DIALOG, 0, 0)) return;
                dialogQueue.pop_back();
            }
            if (cmd == "sticker") {
                const int ticket = jsonInt(message, "ticket", -1);
                console.postState("{\"stickerResult\":" + std::to_string(ticket) + ",\"status\":\"write\"}");
            } else pushState("声音操作正忙，请稍后重试");
            return;
        }
        handleUiCommand(message);
    };
    console.onRequestState = []() { return buildStateJson(); };
    console.create(instance, !startMinimized);

    HANDLE timer=CreateWaitableTimerExW(nullptr,nullptr,0x2,TIMER_ALL_ACCESS);
    if(!timer)timer=CreateWaitableTimerW(nullptr,FALSE,nullptr);
    if(!timer)SetTimer(control,1,16,nullptr);
    if((bridgeEnabled||inputBuddy||localRules)&&!link.start(bridgeEnabled)){bridgeEnabled=false;pushState("本机服务启动失败");}
    SetTimer(control,4,100,nullptr);
    SetTimer(control, 2, 225, nullptr);
    SetTimer(control, 3, 1000, nullptr);
    MSG message{};
    double next=now();
    while(message.message!=WM_QUIT){
        for(int i=0;i<64 && PeekMessageW(&message,nullptr,0,0,PM_REMOVE);++i){
            if(message.message==WM_QUIT)break;
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
        if(message.message==WM_QUIT)break;
        if(!timer){MsgWaitForMultipleObjectsEx(0,nullptr,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);continue;}
        double t=now();
        if(t>=next){
            if(!menuOpen)frame(t);
            double interval=1./cadence.rate;
            next+=interval;
            if(next<=t)next=t+interval;
        }
        LARGE_INTEGER due{};
        due.QuadPart=-LONGLONG(max(1.,(next-now())*1e7));
        if(!SetWaitableTimer(timer,&due,0,nullptr,nullptr,FALSE)){
            CloseHandle(timer); timer=nullptr; SetTimer(control,1,16,nullptr);continue;
        }
        MsgWaitForMultipleObjectsEx(1,&timer,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
    }
    if(timer)CloseHandle(timer);
    PlaySoundW(nullptr, nullptr, 0);
    volume.close();
    for (auto& l : layers) DestroyWindow(l.hwnd);
    return 0;
}
} // namespace paws

int WINAPI wWinMain(HINSTANCE handle, HINSTANCE, LPWSTR cmdLine, int) {
    if (int result = paws::PawCursor::runOwner(handle, cmdLine); result >= 0) return result;
    HANDLE lock = CreateMutexW(nullptr, FALSE, paws::portable ? L"Local\\PawTrioGlass" : L"Local\\PawTrioDesktopPet");
    if (lock && GetLastError() == ERROR_ALREADY_EXISTS) {
        HWND existing = FindWindowW(paws::wn, paws::controlTitle());
        if (existing) PostMessageW(existing, paws::SHOW_CONSOLE, 0, 0);
        CloseHandle(lock);
        return 0;
    }
    bool startMinimized = cmdLine && wcsstr(cmdLine, L"--minimized") != nullptr;
    paws::instance = handle;
    HRESULT co = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    int result = paws::run(startMinimized);
    if (SUCCEEDED(co)) CoUninitialize();
    if (lock) CloseHandle(lock);
    return result;
}
