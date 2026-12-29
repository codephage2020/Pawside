#pragma once
#include "profile.hpp"
#include <windows.h>
#include <shlobj.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <string>
#include <vector>

namespace paws {

struct DayRecord {
    std::string date; // YYYY-MM-DD (local date)
    int pets = 0;
    int snacks = 0;
    int catches = 0;
    int rounds = 0;
    int minutes = 0;
    int playCount() const { return pets + snacks + catches; }
};

struct FocusSession {
    bool active = false;
    bool paused = false;
    bool credited = false;
    int minutes = 25;
    int64_t deadlineEpoch = 0; // Unix epoch seconds when active & unpaused
    double frozenSec = 0;      // Remaining seconds when paused

    double remaining(int64_t nowEpoch) const {
        if (!active || credited) return 0;
        double raw = paused ? frozenSec : double(deadlineEpoch - nowEpoch);
        return std::max(0.0, std::min(raw, double(minutes * 60)));
    }
    std::string clockText(int64_t nowEpoch) const {
        int sec = int(std::ceil(remaining(nowEpoch)));
        char buf[16];
        std::snprintf(buf, sizeof(buf), "%02d:%02d", sec / 60, sec % 60);
        return buf;
    }
    double progress(int64_t nowEpoch) const {
        if (!active || minutes <= 0) return 0;
        return std::max(0.0, std::min(1.0, 1.0 - remaining(nowEpoch) / double(minutes * 60)));
    }
};

struct Journal {
    std::vector<DayRecord> days;
    FocusSession focus;
    std::wstring filePath;

    static std::string dateKey(std::time_t ts) {
        std::tm local{};
        localtime_s(&local, &ts);
        char buf[16];
        std::snprintf(buf, sizeof(buf), "%04d-%02d-%02d", local.tm_year + 1900, local.tm_mon + 1, local.tm_mday);
        return buf;
    }
    static std::string todayKey() { return dateKey(std::time(nullptr)); }
    static int64_t nowEpoch() { return int64_t(std::time(nullptr)); }

    static std::string dayShortLabel(std::time_t ts, bool isToday) {
        if (isToday) return "今天";
        std::tm local{};
        localtime_s(&local, &ts);
        static const char* names[] = {"周日", "周一", "周二", "周三", "周四", "周五", "周六"};
        return names[(local.tm_wday >= 0 && local.tm_wday < 7) ? local.tm_wday : 0];
    }

    static std::string dayMonthDate(std::time_t ts) {
        std::tm local{};
        localtime_s(&local, &ts);
        char buf[32];
        std::snprintf(buf, sizeof(buf), "%d月%d日", local.tm_mon + 1, local.tm_mday);
        return buf;
    }

    void init() {
        std::wstring dir = localData();
        if (!dir.empty()) {
            SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
            filePath = dir + L"\\journal.txt";
        }
        load();
    }

    void load() {
        days.clear();
        focus = FocusSession{};
        if (filePath.empty()) return;
        HANDLE f = CreateFileW(filePath.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
        if (f == INVALID_HANDLE_VALUE) return;
        LARGE_INTEGER len{};
        if (!GetFileSizeEx(f, &len) || len.QuadPart <= 0 || len.QuadPart > 65536) {
            CloseHandle(f);
            return;
        }
        std::string content(size_t(len.QuadPart), '\0');
        DWORD readBytes = 0;
        ReadFile(f, content.data(), DWORD(len.QuadPart), &readBytes, nullptr);
        CloseHandle(f);
        content.resize(readBytes);

        size_t pos = 0;
        while (pos < content.size()) {
            size_t end = content.find('\n', pos);
            if (end == std::string::npos) end = content.size();
            std::string line = content.substr(pos, end - pos);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            pos = end + 1;
            if (line.rfind("D ", 0) == 0) {
                DayRecord d;
                char dstr[32]{};
                if (std::sscanf(line.c_str(), "D %31s %d %d %d %d %d",
                                dstr, &d.pets, &d.snacks, &d.catches, &d.rounds, &d.minutes) == 6) {
                    d.date = dstr;
                    days.push_back(d);
                }
            } else if (line.rfind("F ", 0) == 0) {
                int act = 0, pau = 0, cred = 0, mins = 25;
                long long dead = 0;
                double froz = 0;
                if (std::sscanf(line.c_str(), "F %d %d %d %d %lld %lf",
                                &act, &pau, &cred, &mins, &dead, &froz) == 6) {
                    focus.active = act != 0;
                    focus.paused = pau != 0;
                    focus.credited = cred != 0;
                    focus.minutes = std::max(1, std::min(180, mins));
                    focus.deadlineEpoch = int64_t(dead);
                    focus.frozenSec = froz;
                }
            }
        }
        prune();
    }

    void save() const {
        if (filePath.empty()) return;
        std::string out;
        char buf[256];
        std::snprintf(buf, sizeof(buf), "F %d %d %d %d %lld %.2f\n",
                      focus.active ? 1 : 0, focus.paused ? 1 : 0, focus.credited ? 1 : 0,
                      focus.minutes, (long long)focus.deadlineEpoch, focus.frozenSec);
        out += buf;
        for (const auto& d : days) {
            std::snprintf(buf, sizeof(buf), "D %s %d %d %d %d %d\n",
                          d.date.c_str(), d.pets, d.snacks, d.catches, d.rounds, d.minutes);
            out += buf;
        }
        std::wstring tmp = filePath + L".tmp";
        HANDLE f = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (f == INVALID_HANDLE_VALUE) return;
        DWORD written = 0;
        bool ok = WriteFile(f, out.data(), DWORD(out.size()), &written, nullptr) && written == out.size();
        FlushFileBuffers(f);
        CloseHandle(f);
        if (ok) MoveFileExW(tmp.c_str(), filePath.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
        else DeleteFileW(tmp.c_str());
    }

    void prune() {
        std::sort(days.begin(), days.end(), [](const DayRecord& a, const DayRecord& b) {
            return a.date > b.date;
        });
        if (days.size() > 14) days.resize(14);
    }

    DayRecord& ensureDay(const std::string& key) {
        for (auto& d : days) if (d.date == key) return d;
        days.push_back(DayRecord{key});
        prune();
        for (auto& d : days) if (d.date == key) return d;
        return days.front();
    }

    DayRecord getDay(const std::string& key) const {
        for (const auto& d : days) if (d.date == key) return d;
        return DayRecord{key};
    }

    DayRecord today() const { return getDay(todayKey()); }

    struct WeekSlot {
        DayRecord rec;
        std::string label;
        std::string shortDate;
        bool isToday = false;
    };

    std::vector<WeekSlot> week() const {
        std::vector<WeekSlot> res;
        std::time_t now = std::time(nullptr);
        std::tm base{};
        localtime_s(&base, &now);
        base.tm_hour = 12;
        base.tm_min = 0;
        base.tm_sec = 0;
        std::time_t noon = std::mktime(&base);
        for (int delta = -6; delta <= 0; ++delta) {
            std::time_t t = noon + delta * 86400;
            std::string key = dateKey(t);
            WeekSlot s;
            s.rec = getDay(key);
            s.isToday = (delta == 0);
            s.label = dayShortLabel(t, s.isToday);
            s.shortDate = dayMonthDate(t);
            res.push_back(s);
        }
        return res;
    }

    void recordPetting() {
        ensureDay(todayKey()).pets++;
        save();
    }
    void recordSnack() {
        ensureDay(todayKey()).snacks++;
        save();
    }
    void recordCatch() {
        ensureDay(todayKey()).catches++;
        save();
    }

    // Returns completed focus minutes (>0) if a session just completed.
    int settle() {
        int64_t now = nowEpoch();
        if (!focus.active || focus.credited || focus.paused) return 0;
        if (focus.deadlineEpoch <= now) {
            std::string key = dateKey(std::time_t(focus.deadlineEpoch));
            auto& d = ensureDay(key);
            d.rounds += 1;
            d.minutes += focus.minutes;
            focus.credited = true;
            focus.active = false;
            save();
            return focus.minutes;
        }
        return 0;
    }

    void startFocus(int mins) {
        settle();
        int m = std::max(5, std::min(180, mins));
        focus.active = true;
        focus.paused = false;
        focus.credited = false;
        focus.minutes = m;
        focus.deadlineEpoch = nowEpoch() + int64_t(m) * 60;
        focus.frozenSec = 0;
        save();
    }

    void toggleFocus() {
        settle();
        if (!focus.active || focus.credited) return;
        int64_t now = nowEpoch();
        if (focus.paused) {
            focus.deadlineEpoch = now + int64_t(std::ceil(focus.frozenSec));
            focus.paused = false;
        } else {
            focus.frozenSec = focus.remaining(now);
            focus.paused = true;
        }
        save();
    }

    void endFocus() {
        settle();
        focus = FocusSession{};
        save();
    }

    bool isFocusing() const { return focus.active && !focus.credited && !focus.paused; }
    bool hasFocus() const { return focus.active && !focus.credited; }
};

} // namespace paws
