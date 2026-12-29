#pragma once
#include <windows.h>
#include <algorithm>
#include <cmath>
#include <functional>
#include <string>
#include <vector>
#include "engine.hpp"

namespace paws {

// Reusable crisp premultiplied-BGRA Liquid Glass surface for native floating HUD panels.
struct GlassCanvas {
    HDC dc = nullptr;
    HBITMAP bmp = nullptr;
    HGDIOBJ oldBmp = nullptr;
    unsigned* px = nullptr;
    int w = 0, h = 0;

    ~GlassCanvas() { release(); }
    void release() {
        if (dc) {
            SelectObject(dc, oldBmp);
            DeleteObject(bmp);
            DeleteDC(dc);
            dc = nullptr; bmp = nullptr; oldBmp = nullptr; px = nullptr; w = h = 0;
        }
    }
    bool resize(int nw, int nh) {
        if (nw <= 0 || nh <= 0) return false;
        if (w == nw && h == nh && px) {
            std::fill_n(px, w * h, 0u);
            return true;
        }
        release();
        dc = CreateCompatibleDC(nullptr);
        BITMAPINFO bi{};
        bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bi.bmiHeader.biWidth = nw;
        bi.bmiHeader.biHeight = -nh;
        bi.bmiHeader.biPlanes = 1;
        bi.bmiHeader.biBitCount = 32;
        bmp = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, reinterpret_cast<void**>(&px), nullptr, 0);
        if (!bmp) { DeleteDC(dc); dc = nullptr; return false; }
        oldBmp = SelectObject(dc, bmp);
        w = nw; h = nh;
        std::fill_n(px, w * h, 0u);
        return true;
    }

    static void blendPixel(unsigned& v, unsigned rgb, int a) {
        if (a <= 0) return;
        unsigned r = (rgb >> 16) & 255, g = (rgb >> 8) & 255, b = rgb & 255;
        unsigned pr = (r * a + 127) / 255, pg = (g * a + 127) / 255, pb = (b * a + 127) / 255;
        unsigned inv = 255 - a;
        unsigned va = v >> 24, vr = (v >> 16) & 255, vg = (v >> 8) & 255, vb = v & 255;
        unsigned oa = a + (va * inv + 127) / 255;
        unsigned or_ = pr + (vr * inv + 127) / 255;
        unsigned og = pg + (vg * inv + 127) / 255;
        unsigned ob = pb + (vb * inv + 127) / 255;
        v = (std::min(255u, oa) << 24) | (std::min(255u, or_) << 16) | (std::min(255u, og) << 8) | std::min(255u, ob);
    }

    void roundRect(double x0, double y0, double rw, double rh, double rad,
                   unsigned fillRgb, double fillA,
                   unsigned borderRgb = 0, double borderW = 0, double borderA = 0) {
        if (!px) return;
        rad = std::min(rad, std::min(rw * 0.5, rh * 0.5));
        int ix0 = std::max(0, int(std::floor(x0 - borderW - 2)));
        int ix1 = std::min(w - 1, int(std::ceil(x0 + rw + borderW + 2)));
        int iy0 = std::max(0, int(std::floor(y0 - borderW - 2)));
        int iy1 = std::min(h - 1, int(std::ceil(y0 + rh + borderW + 2)));
        double cx = x0 + rw * 0.5, cy = y0 + rh * 0.5, hx = rw * 0.5 - rad, hy = rh * 0.5 - rad;
        for (int y = iy0; y <= iy1; ++y) {
            double dy = std::fabs((y + 0.5) - cy) - hy;
            for (int x = ix0; x <= ix1; ++x) {
                double dx = std::fabs((x + 0.5) - cx) - hx;
                double dist = std::hypot(std::max(dx, 0.0), std::max(dy, 0.0)) + std::min(std::max(dx, dy), 0.0) - rad;
                if (dist < 1.0 && fillA > 0.002) {
                    double cov = limit(0.5 - dist, 0.0, 1.0);
                    blendPixel(px[y * w + x], fillRgb, int(std::round(255 * fillA * cov)));
                }
                if (borderW > 0 && borderA > 0.002) {
                    double bd = std::fabs(dist) - borderW * 0.5;
                    if (bd < 1.0) {
                        double bc = limit(0.5 - bd, 0.0, 1.0);
                        blendPixel(px[y * w + x], borderRgb, int(std::round(255 * borderA * bc)));
                    }
                }
            }
        }
    }

    void drawText(const std::wstring& txt, int x, int y, int rw, int rh, int fontPx,
                  unsigned rgb, double alpha = 1.0, bool bold = true, UINT align = DT_CENTER) {
        if (!px || txt.empty() || rw <= 0 || rh <= 0 || alpha <= 0.01) return;
        HDC tdc = CreateCompatibleDC(nullptr);
        BITMAPINFO bi{};
        bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bi.bmiHeader.biWidth = rw;
        bi.bmiHeader.biHeight = -rh;
        bi.bmiHeader.biPlanes = 1;
        bi.bmiHeader.biBitCount = 32;
        unsigned* tpx = nullptr;
        HBITMAP tbmp = CreateDIBSection(tdc, &bi, DIB_RGB_COLORS, reinterpret_cast<void**>(&tpx), nullptr, 0);
        if (!tbmp) { DeleteDC(tdc); return; }
        HGDIOBJ ob = SelectObject(tdc, tbmp);
        std::fill_n(tpx, rw * rh, 0u);
        HFONT font = CreateFontW(-fontPx, 0, 0, 0, bold ? FW_BOLD : FW_MEDIUM, FALSE, FALSE, FALSE,
                                 DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                                 ANTIALIASED_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Microsoft YaHei UI");
        HGDIOBJ of = SelectObject(tdc, font);
        SetBkMode(tdc, TRANSPARENT);
        SetTextColor(tdc, RGB(255, 255, 255));
        RECT tr{0, 0, rw, rh};
        DrawTextW(tdc, txt.c_str(), int(txt.size()), &tr, align | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
        for (int iy = 0; iy < rh; ++iy) {
            int dy = y + iy; if (dy < 0 || dy >= h) continue;
            for (int ix = 0; ix < rw; ++ix) {
                int dx = x + ix; if (dx < 0 || dx >= w) continue;
                unsigned mask = tpx[iy * rw + ix] & 255;
                if (!mask) continue;
                blendPixel(px[dy * w + dx], rgb, int(std::round(mask * alpha)));
            }
        }
        SelectObject(tdc, of); DeleteObject(font);
        SelectObject(tdc, ob); DeleteObject(tbmp); DeleteDC(tdc);
    }

    void present(HWND hwnd, int x, int y, BYTE opacity = 255) const {
        if (!hwnd || !dc) return;
        BLENDFUNCTION bf{AC_SRC_OVER, 0, opacity, AC_SRC_ALPHA};
        POINT src{0, 0}, dst{x, y};
        SIZE sz{w, h};
        UpdateLayeredWindow(hwnd, nullptr, &dst, &sz, dc, &src, 0, &bf, ULW_ALPHA);
    }
};

struct HudButton {
    RECT rc{};
    int id = 0;
};

// 1. Floating Active Toy Dock (appears at bottom-center while Bubbles / Feather / Fetch is active)
struct PlayDockHud {
    static constexpr wchar_t className[] = L"PawTrioPlayDock";
    HWND hwnd = nullptr;
    GlassCanvas canvas;
    std::vector<HudButton> buttons;
    int activeToy = 0; // 0=none, 1=bubbles, 2=feather, 3=fetch
    int hoverId = 0;
    double dpi = 1.0;
    bool visible = false;
    RECT lastWinRect{};
    std::function<void(int)> onSelectToy; // 1=bubbles, 2=feather, 3=fetch, 0=stop

    bool containsScreenPoint(POINT pt) const {
        if (!visible || !hwnd) return false;
        RECT r{};
        if (!GetWindowRect(hwnd, &r)) return false;
        return PtInRect(&r, pt) != 0;
    }

    void create(HINSTANCE inst) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = wndProc;
        wc.hInstance = inst;
        wc.lpszClassName = className;
        wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
        RegisterClassExW(&wc);
        hwnd = CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            className, L"", WS_POPUP, 0, 0, 2, 2, nullptr, nullptr, inst, this);
    }

    void destroy() {
        if (hwnd) { DestroyWindow(hwnd); hwnd = nullptr; }
        visible = false;
    }

    void hide() {
        if (visible && hwnd) ShowWindow(hwnd, SW_HIDE);
        visible = false;
        activeToy = 0;
        hoverId = 0;
    }

    void sync(int toy, Box workArea, double monDpi) {
        if (toy == 0) { hide(); return; }
        dpi = monDpi;
        int pw = int(std::round(360 * dpi));
        int ph = int(std::round(76 * dpi));
        int wx = int(std::round((workArea.l + workArea.r) * 0.5 - pw * 0.5));
        int wy = int(std::round(workArea.b - ph - 16 * dpi));
        bool needDraw = (!visible || activeToy != toy ||
                         lastWinRect.left != wx || lastWinRect.top != wy ||
                         lastWinRect.right != pw || lastWinRect.bottom != ph);
        activeToy = toy;
        lastWinRect = {wx, wy, pw, ph};
        if (needDraw) redraw();
        if (!visible && hwnd) {
            ShowWindow(hwnd, SW_SHOWNOACTIVATE);
            visible = true;
        }
    }

    void redraw() {
        int pw = lastWinRect.right, ph = lastWinRect.bottom;
        if (!canvas.resize(pw, ph)) return;
        buttons.clear();

        double d = dpi;
        double barW = 326 * d, barH = 40 * d;
        double bx = (pw - barW) * 0.5, by = 4 * d;
        // Soft cast shadow + Liquid Glass capsule
        canvas.roundRect(bx, by + 3 * d, barW, barH, barH * 0.5, 0x221812, 0.14);
        canvas.roundRect(bx, by, barW, barH, barH * 0.5, 0xf7f3ec, 0.92, 0xffffff, 1.5 * d, 0.95);
        canvas.roundRect(bx + 1, by + 1, barW - 2, barH - 2, barH * 0.5 - 1, 0, 0, 0xb8ac9b, 1.0 * d, 0.35);

        struct Item { int id; const wchar_t* label; unsigned tint; };
        Item items[] = {
            {1, L"泡泡", 0x168e76},
            {2, L"羽毛", 0xcc4e18},
            {3, L"抛球", 0xc97d10},
            {0, L"× 收起", 0xbd3126},
        };
        double x = bx + 8 * d;
        int fontPx = std::max(12, int(std::round(13.5 * d)));
        for (int i = 0; i < 4; ++i) {
            if (i == 3) {
                // Hairline divider
                canvas.roundRect(x + 2 * d, by + 11 * d, 1.5 * d, 18 * d, 1, 0x332218, 0.18);
                x += 9 * d;
            }
            double iw = (i == 3 ? 76 : 70) * d;
            double ih = 28 * d;
            double iy = by + (barH - ih) * 0.5;
            bool isAct = (items[i].id != 0 && items[i].id == activeToy);
            bool isHov = (hoverId == items[i].id + 10);
            if (isAct) {
                canvas.roundRect(x, iy, iw, ih, ih * 0.5, items[i].tint, 0.96);
            } else if (i == 3) {
                canvas.roundRect(x, iy, iw, ih, ih * 0.5, 0xbd3126, isHov ? 0.22 : 0.12);
            } else if (isHov) {
                canvas.roundRect(x, iy, iw, ih, ih * 0.5, 0x332218, 0.08);
            }
            unsigned txtColor = isAct ? 0xffffff : (i == 3 ? 0xbd3126 : 0x281910);
            canvas.drawText(items[i].label, int(x), int(iy), int(iw), int(ih), fontPx, txtColor, 1.0, true);
            buttons.push_back({RECT{LONG(x), LONG(iy), LONG(x + iw), LONG(iy + ih)}, items[i].id});
            x += iw + 6 * d;
        }

        // Hint capsule underneath
        double hw = 282 * d, hh = 21 * d, hx = (pw - hw) * 0.5, hy = by + barH + 5 * d;
        canvas.roundRect(hx, hy, hw, hh, hh * 0.5, 0xece7df, 0.85, 0xffffff, 1.0 * d, 0.6);
        canvas.drawText(L"按 Esc 或 右键任意位置 收起 · Alt+P 快捷玩耍",
                        int(hx), int(hy), int(hw), int(hh),
                        std::max(10, int(std::round(11.0 * d))), 0x4a382c, 0.92, false);

        canvas.present(hwnd, lastWinRect.left, lastWinRect.top);
    }

    static LRESULT CALLBACK wndProc(HWND h, UINT msg, WPARAM wp, LPARAM lp) {
        auto* self = reinterpret_cast<PlayDockHud*>(GetWindowLongPtrW(h, GWLP_USERDATA));
        if (msg == WM_NCCREATE) {
            auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
            self = reinterpret_cast<PlayDockHud*>(cs->lpCreateParams);
            SetWindowLongPtrW(h, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
            return TRUE;
        }
        if (!self) return DefWindowProcW(h, msg, wp, lp);
        switch (msg) {
        case WM_MOUSEACTIVATE:
            return MA_NOACTIVATE;
        case WM_MOUSEMOVE: {
            POINT pt{LOWORD(lp), HIWORD(lp)};
            int nextHov = 0;
            for (const auto& b : self->buttons) if (PtInRect(&b.rc, pt)) nextHov = b.id + 10;
            if (nextHov != self->hoverId) {
                self->hoverId = nextHov;
                self->redraw();
                TRACKMOUSEEVENT tme{sizeof(tme), TME_LEAVE, h, 0};
                TrackMouseEvent(&tme);
            }
            return 0;
        }
        case WM_MOUSELEAVE:
            if (self->hoverId) { self->hoverId = 0; self->redraw(); }
            return 0;
        case WM_LBUTTONUP: {
            POINT pt{LOWORD(lp), HIWORD(lp)};
            for (const auto& b : self->buttons) {
                if (PtInRect(&b.rc, pt)) {
                    if (self->onSelectToy) self->onSelectToy(b.id);
                    return 0;
                }
            }
            return 0;
        }
        }
        return DefWindowProcW(h, msg, wp, lp);
    }
};

// 2. Quick Play Launcher Panel (summoned at cursor via Alt+P, supports 1-7 keys & Esc)
struct QuickPlayHud {
    static constexpr wchar_t className[] = L"PawTrioQuickPlay";
    HWND hwnd = nullptr;
    GlassCanvas canvas;
    std::vector<HudButton> buttons;
    int activeToy = 0;
    int hoverId = 0;
    double dpi = 1.0;
    bool visible = false;
    RECT winRect{};
    std::function<void(int)> onAction; // 1=bubbles,2=feather,3=fetch,4=petting,5=snack,6=stretch,7=shift

    void create(HINSTANCE inst) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = wndProc;
        wc.hInstance = inst;
        wc.lpszClassName = className;
        wc.hCursor = LoadCursorW(nullptr, IDC_HAND);
        RegisterClassExW(&wc);
        hwnd = CreateWindowExW(
            WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
            className, L"快捷玩耍", WS_POPUP, 0, 0, 2, 2, nullptr, nullptr, inst, this);
    }

    void destroy() {
        if (hwnd) { DestroyWindow(hwnd); hwnd = nullptr; }
        visible = false;
    }

    void hide() {
        if (visible && hwnd) ShowWindow(hwnd, SW_HIDE);
        visible = false;
        hoverId = 0;
    }

    void toggle(POINT cursor, Box workArea, double monDpi, int toy) {
        if (visible) { hide(); return; }
        dpi = monDpi;
        activeToy = toy;
        hoverId = 0;
        int pw = int(std::round(344 * dpi));
        int ph = int(std::round(168 * dpi));
        int wx = int(limit(cursor.x - pw * 0.5, workArea.l + 8, workArea.r - pw - 8));
        int wy = int(limit(cursor.y - ph - 12 * dpi, workArea.t + 8, workArea.b - ph - 8));
        winRect = {wx, wy, pw, ph};
        redraw();
        ShowWindow(hwnd, SW_SHOW);
        SetForegroundWindow(hwnd);
        SetFocus(hwnd);
        visible = true;
    }

    void redraw() {
        int pw = winRect.right, ph = winRect.bottom;
        if (!canvas.resize(pw, ph)) return;
        buttons.clear();
        double d = dpi;

        // Outer Liquid Glass Panel
        double pad = 8 * d, rw = pw - pad * 2, rh = ph - pad * 2;
        canvas.roundRect(pad, pad + 4 * d, rw, rh, 20 * d, 0x221812, 0.16);
        canvas.roundRect(pad, pad, rw, rh, 20 * d, 0xf6f2eb, 0.95, 0xffffff, 1.5 * d, 0.96);
        canvas.roundRect(pad + 1, pad + 1, rw - 2, rh - 2, 19 * d, 0, 0, 0xb8ac9b, 1.0 * d, 0.35);

        // Header
        canvas.drawText(L"✦ 快捷玩耍", int(pad + 14 * d), int(pad + 10 * d), int(120 * d), int(22 * d),
                        std::max(12, int(std::round(13.5 * d))), 0x281910, 1.0, true, DT_LEFT);
        canvas.drawText(L"数字键 1–7 · Esc 取消", int(pad + rw - 170 * d), int(pad + 10 * d), int(156 * d), int(22 * d),
                        std::max(10, int(std::round(11.0 * d))), 0x6b5445, 0.9, false, DT_RIGHT);

        // Row 1: 3 Toy tiles (1..3)
        struct Tile { int id; const wchar_t* num; const wchar_t* title; unsigned tint; };
        Tile tiles[] = {
            {1, L"1", L"扑泡泡", 0x168e76},
            {2, L"2", L"挥羽毛", 0xcc4e18},
            {3, L"3", L"抛接球", 0xc97d10},
        };
        double innerX = pad + 14 * d;
        double innerW = rw - 28 * d;
        double gap = 8 * d;
        double tw = (innerW - gap * 2) / 3.0;
        double th = 58 * d;
        double ty = pad + 38 * d;
        for (int i = 0; i < 3; ++i) {
            double tx = innerX + i * (tw + gap);
            bool act = (activeToy == tiles[i].id);
            bool hov = (hoverId == tiles[i].id);
            unsigned fill = act ? tiles[i].tint : (hov ? 0xffffff : 0xefeae2);
            canvas.roundRect(tx, ty, tw, th, 13 * d, fill, act ? 0.96 : 0.92,
                             act ? tiles[i].tint : 0xc8bcac, 1.0 * d, act ? 0.6 : 0.45);
            canvas.drawText(tiles[i].num, int(tx + 8 * d), int(ty + 5 * d), int(18 * d), int(16 * d),
                            std::max(10, int(std::round(11 * d))), act ? 0xffffff : 0x826c5d, 0.85, true, DT_LEFT);
            std::wstring lbl = act ? L"收起" : tiles[i].title;
            canvas.drawText(lbl, int(tx), int(ty + 22 * d), int(tw), int(26 * d),
                            std::max(12, int(std::round(14 * d))), act ? 0xffffff : 0x281910, 1.0, true);
            buttons.push_back({RECT{LONG(tx), LONG(ty), LONG(tx + tw), LONG(ty + th)}, tiles[i].id});
        }

        // Row 2: 4 Instant Bonding + Shift chips (4..7)
        struct Chip { int id; const wchar_t* label; unsigned tint; };
        Chip chips[] = {
            {4, L"4 摸摸头", 0xcc4e18},
            {5, L"5 喂零食", 0xc97d10},
            {6, L"6 伸懒腰", 0x168e76},
            {7, L"7 换班",   0xcc4e18},
        };
        double cGap = 6 * d;
        double cw = (innerW - cGap * 3) / 4.0;
        double ch = 34 * d;
        double cy = ty + th + 10 * d;
        for (int i = 0; i < 4; ++i) {
            double cx = innerX + i * (cw + cGap);
            bool hov = (hoverId == chips[i].id);
            canvas.roundRect(cx, cy, cw, ch, 10 * d, hov ? 0xffffff : 0xefeae2, 0.94,
                             0xc8bcac, 1.0 * d, 0.45);
            canvas.drawText(chips[i].label, int(cx), int(cy), int(cw), int(ch),
                            std::max(11, int(std::round(12.2 * d))), hov ? chips[i].tint : 0x281910, 1.0, true);
            buttons.push_back({RECT{LONG(cx), LONG(cy), LONG(cx + cw), LONG(cy + ch)}, chips[i].id});
        }

        canvas.present(hwnd, winRect.left, winRect.top);
    }

    static LRESULT CALLBACK wndProc(HWND h, UINT msg, WPARAM wp, LPARAM lp) {
        auto* self = reinterpret_cast<QuickPlayHud*>(GetWindowLongPtrW(h, GWLP_USERDATA));
        if (msg == WM_NCCREATE) {
            auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
            self = reinterpret_cast<QuickPlayHud*>(cs->lpCreateParams);
            SetWindowLongPtrW(h, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
            return TRUE;
        }
        if (!self) return DefWindowProcW(h, msg, wp, lp);
        switch (msg) {
        case WM_ACTIVATE:
            if (LOWORD(wp) == WA_INACTIVE) self->hide();
            return 0;
        case WM_KEYDOWN:
            if (wp == VK_ESCAPE) { self->hide(); return 0; }
            if (wp >= '1' && wp <= '7') {
                int act = int(wp - '0');
                self->hide();
                if (self->onAction) self->onAction(act);
                return 0;
            }
            return 0;
        case WM_MOUSEMOVE: {
            POINT pt{LOWORD(lp), HIWORD(lp)};
            int nextHov = 0;
            for (const auto& b : self->buttons) if (PtInRect(&b.rc, pt)) nextHov = b.id;
            if (nextHov != self->hoverId) {
                self->hoverId = nextHov;
                self->redraw();
                TRACKMOUSEEVENT tme{sizeof(tme), TME_LEAVE, h, 0};
                TrackMouseEvent(&tme);
            }
            return 0;
        }
        case WM_MOUSELEAVE:
            if (self->hoverId) { self->hoverId = 0; self->redraw(); }
            return 0;
        case WM_LBUTTONUP: {
            POINT pt{LOWORD(lp), HIWORD(lp)};
            for (const auto& b : self->buttons) {
                if (PtInRect(&b.rc, pt)) {
                    int id = b.id;
                    self->hide();
                    if (self->onAction) self->onAction(id);
                    return 0;
                }
            }
            return 0;
        }
        }
        return DefWindowProcW(h, msg, wp, lp);
    }
};

} // namespace paws
