#pragma once
#include "profile.hpp"
#include <windows.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <wrl/client.h>
#include <atomic>
#include <functional>
#include <string>
#include "WebView2.h"

namespace paws {

// Exact IIDs from official Microsoft.Web.WebView2 WebView2.h
inline constexpr GUID kIID_EnvCompleted = {0x4e8a3389,0xc9d8,0x4bd2,{0xb6,0xb5,0x12,0x4f,0xee,0x6c,0xc1,0x4d}};
inline constexpr GUID kIID_CtrlCompleted = {0x6c4819f3,0xc9b7,0x4260,{0x81,0x27,0xc9,0xf5,0xbd,0xe7,0xf6,0x8c}};
inline constexpr GUID kIID_WebMsgReceived = {0x57213f19,0x00e6,0x49fa,{0x8e,0x07,0x89,0x8e,0xa0,0x1e,0xcb,0xd2}};
inline constexpr GUID kIID_WebResRequested = {0xab00b74c,0x15f1,0x4646,{0x80,0xe8,0xe7,0x63,0x41,0xd2,0x5d,0x71}};
inline constexpr GUID kIID_NavStarting = {0x9adbe429,0xf36d,0x432b,{0x9d,0xdc,0xf8,0x88,0x1f,0xbd,0x76,0xe3}};

// Minimal ref-counted COM callback adapter for WebView2 async handlers
template <typename Interface, typename Fn>
class WebCallback : public Interface {
    std::atomic<ULONG> refs{1};
    GUID ifaceId;
    Fn fn;
public:
    WebCallback(const GUID& iid, Fn f) : ifaceId(iid), fn(std::move(f)) {}
    virtual ~WebCallback() = default;
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
        if (!ppv) return E_POINTER;
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, ifaceId)) {
            *ppv = static_cast<Interface*>(this);
            AddRef();
            return S_OK;
        }
        *ppv = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++refs; }
    ULONG STDMETHODCALLTYPE Release() override {
        ULONG r = --refs;
        if (r == 0) delete this;
        return r;
    }
    template <typename... Args>
    HRESULT invokeImpl(Args&&... args) { return fn(std::forward<Args>(args)...); }
};

template <typename Fn>
struct EnvHandler : WebCallback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, Fn> {
    explicit EnvHandler(Fn f) : WebCallback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, Fn>(kIID_EnvCompleted, std::move(f)) {}
    HRESULT STDMETHODCALLTYPE Invoke(HRESULT hr, ICoreWebView2Environment* env) override {
        return this->invokeImpl(hr, env);
    }
};

template <typename Fn>
struct CtrlHandler : WebCallback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler, Fn> {
    explicit CtrlHandler(Fn f) : WebCallback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler, Fn>(kIID_CtrlCompleted, std::move(f)) {}
    HRESULT STDMETHODCALLTYPE Invoke(HRESULT hr, ICoreWebView2Controller* ctrl) override {
        return this->invokeImpl(hr, ctrl);
    }
};

template <typename Fn>
struct MsgHandler : WebCallback<ICoreWebView2WebMessageReceivedEventHandler, Fn> {
    explicit MsgHandler(Fn f) : WebCallback<ICoreWebView2WebMessageReceivedEventHandler, Fn>(kIID_WebMsgReceived, std::move(f)) {}
    HRESULT STDMETHODCALLTYPE Invoke(ICoreWebView2* sender, ICoreWebView2WebMessageReceivedEventArgs* args) override {
        return this->invokeImpl(sender, args);
    }
};

template <typename Fn>
struct ResHandler : WebCallback<ICoreWebView2WebResourceRequestedEventHandler, Fn> {
    explicit ResHandler(Fn f) : WebCallback<ICoreWebView2WebResourceRequestedEventHandler, Fn>(kIID_WebResRequested, std::move(f)) {}
    HRESULT STDMETHODCALLTYPE Invoke(ICoreWebView2* sender, ICoreWebView2WebResourceRequestedEventArgs* args) override {
        return this->invokeImpl(sender, args);
    }
};

template <typename Fn>
struct NavHandler : WebCallback<ICoreWebView2NavigationStartingEventHandler, Fn> {
    explicit NavHandler(Fn f) : WebCallback<ICoreWebView2NavigationStartingEventHandler, Fn>(kIID_NavStarting, std::move(f)) {}
    HRESULT STDMETHODCALLTYPE Invoke(ICoreWebView2* sender, ICoreWebView2NavigationStartingEventArgs* args) override {
        return this->invokeImpl(sender, args);
    }
};

using CreateEnvFn = HRESULT(STDAPICALLTYPE*)(
    PCWSTR browserExecutableFolder,
    PCWSTR userDataFolder,
    ICoreWebView2EnvironmentOptions* environmentOptions,
    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler* environmentCreatedHandler);

struct ConsoleWindow {
    static constexpr wchar_t className[] = L"PawTrioConsoleWindow";
    HINSTANCE instance = nullptr;
    HWND hwnd = nullptr;
    HMODULE loaderDll = nullptr;
    HBRUSH bgBrush = nullptr;
    Microsoft::WRL::ComPtr<ICoreWebView2Environment> env;
    Microsoft::WRL::ComPtr<ICoreWebView2Controller> controller;
    Microsoft::WRL::ComPtr<ICoreWebView2> webview;
    bool ready = false;
    bool failed = false;
    std::string pageToShow;
    std::function<void(const std::string&)> onMessage;
    std::function<std::string()> onRequestState;

    static std::string toUtf8(const wchar_t* w) {
        if (!w || !*w) return {};
        int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
        if (n <= 1) return {};
        std::string s(n, '\0');
        WideCharToMultiByte(CP_UTF8, 0, w, -1, s.data(), n, nullptr, nullptr);
        s.resize(n - 1);
        return s;
    }

    static std::wstring toWide(const std::string& s) {
        if (s.empty()) return {};
        int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), int(s.size()), nullptr, 0);
        if (n <= 0) return {};
        std::wstring w(n, L'\0');
        MultiByteToWideChar(CP_UTF8, 0, s.c_str(), int(s.size()), w.data(), n);
        return w;
    }

    static int resourceIdForPath(const std::wstring& path, const wchar_t*& mimeOut) {
        if (path == L"/" || path == L"/index.html") {
            mimeOut = L"text/html; charset=utf-8";
            return 401;
        }
        static const wchar_t* const files[] = {
            L"/house.css", L"/icons.js", L"/stage.js", L"/house.js",
            L"/wardrobe.css", L"/wardrobe.js", L"/stickers.css", L"/gif.js", L"/stickers.js", L"/bridge.js", L"/bridge.css"
        };
        for (int i = 0; i < int(sizeof(files)/sizeof(files[0])); ++i) {
            if (path == files[i]) {
                mimeOut = path.compare(path.size() - 4, 4, L".css") == 0
                    ? L"text/css; charset=utf-8" : L"text/javascript; charset=utf-8";
                return 402 + i;
            }
        }
        mimeOut = L"image/png";
        if (path.rfind(L"/looks/", 0) == 0 && (path.size() == 14 || path.size() == 15)) {
            const int pet = path[7] - L'0';
            int item = path[9] - L'0';
            if (path.size() == 15) item = 10 * item + (path[10] - L'0');
            if (pet >= 0 && pet < 3 && item >= 1 && item <= 24 &&
                path == L"/looks/" + std::to_wstring(pet) + L"-" + std::to_wstring(item) + L".png")
                return 600 + 32 * pet + item;
            return 0;
        }
        if (path == L"/meadow/Day.png") return 301;
        if (path == L"/meadow/Night.png") return 302;
        if (path == L"/portraits/bai-paw.png") return 501;
        if (path == L"/portraits/liu-paw.png") return 502;
        if (path == L"/portraits/fan-paw.png") return 503;
        static const wchar_t* const sheetPaths[17] = {
            L"/portraits/bai.png", L"/portraits/bai-motion.png", L"/portraits/bai-hunt.png", L"/portraits/bai-flow.png",
            L"/portraits/liu.png", L"/portraits/liu-motion.png", L"/portraits/liu-hunt.png", L"/portraits/liu-flow.png",
            L"/portraits/fan.png", L"/portraits/fan-motion.png", L"/portraits/fan-hunt.png", L"/portraits/fan-flow.png",
            L"/portraits/bai-back-sleep.png", L"/portraits/bai-side-sleep.png",
            L"/portraits/bai-between.png", L"/portraits/liu-between.png", L"/portraits/fan-between.png",
        };
        for (int i = 0; i < 17; ++i) {
            if (path == sheetPaths[i]) return 201 + i;
        }
        return 0;
    }

    void resizeWebView() {
        if (!controller || !hwnd) return;
        RECT rc{};
        GetClientRect(hwnd, &rc);
        controller->put_Bounds(rc);
    }

    HRESULT failView() {
        ready = false;
        failed = true;
        if (controller) controller->put_IsVisible(FALSE);
        if (hwnd) InvalidateRect(hwnd, nullptr, TRUE);
        return S_OK;
    }

    void postState(const std::string& json) {
        if (ready && webview) webview->PostWebMessageAsJson(toWide(json).c_str());
    }

    void flushPage() {
        if (!ready || pageToShow.empty()) return;
        postState("{\"openPage\":\"" + pageToShow + "\"}");
        pageToShow.clear();
    }

    void show(const std::string& page = {}) {
        if (!hwnd) return;
        if (!page.empty()) pageToShow = page;
        if (IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
        ShowWindow(hwnd, SW_SHOW);
        SetForegroundWindow(hwnd);
        if (controller && !failed) controller->put_IsVisible(TRUE);
        resizeWebView();
        if (onRequestState && ready) postState(onRequestState());
        flushPage();
    }

    void hide() {
        if (!hwnd) return;
        ShowWindow(hwnd, SW_HIDE);
        if (controller) controller->put_IsVisible(FALSE);
    }

    void destroy() {
        ready = false;
        if (controller) {
            controller->Close();
            controller.Reset();
        }
        webview.Reset();
        env.Reset();
        if (hwnd) {
            DestroyWindow(hwnd);
            hwnd = nullptr;
        }
        if (bgBrush) {
            DeleteObject(bgBrush);
            bgBrush = nullptr;
        }
        if (loaderDll) {
            FreeLibrary(loaderDll);
            loaderDll = nullptr;
        }
    }

    static LRESULT CALLBACK wndProc(HWND h, UINT msg, WPARAM wp, LPARAM lp) {
        ConsoleWindow* self = reinterpret_cast<ConsoleWindow*>(GetWindowLongPtrW(h, GWLP_USERDATA));
        if (msg == WM_NCCREATE) {
            auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
            self = reinterpret_cast<ConsoleWindow*>(cs->lpCreateParams);
            SetWindowLongPtrW(h, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(self));
            // Let Windows initialize the non-client area, including the title.
            return DefWindowProcW(h, msg, wp, lp);
        }
        if (!self) return DefWindowProcW(h, msg, wp, lp);
        switch (msg) {
        case WM_SIZE:
            if (self->controller && !self->failed) {
                self->controller->put_IsVisible(wp != SIZE_MINIMIZED && IsWindowVisible(h));
                if (wp != SIZE_MINIMIZED) self->resizeWebView();
            }
            return 0;
        case WM_DPICHANGED: {
            auto* suggested = reinterpret_cast<RECT*>(lp);
            SetWindowPos(h, nullptr, suggested->left, suggested->top, suggested->right-suggested->left,
                         suggested->bottom-suggested->top, SWP_NOACTIVATE | SWP_NOZORDER);
            self->resizeWebView();
            return 0;
        }
        case WM_SETFOCUS:
            if (self->controller && !self->failed)
                self->controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
            return 0;
        case WM_GETMINMAXINFO: {
            auto* mmi = reinterpret_cast<MINMAXINFO*>(lp);
            UINT dpi = 96;
            using GetDpiWin = UINT(WINAPI*)(HWND);
            static auto fn = reinterpret_cast<GetDpiWin>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
            if (fn) dpi = std::max(96u, fn(h));
            MONITORINFO screen{sizeof(screen)};
            if (GetMonitorInfoW(MonitorFromWindow(h, MONITOR_DEFAULTTONEAREST), &screen)) {
                const auto& r = screen.rcWork;
                mmi->ptMinTrackSize.x = std::min<LONG>(MulDiv(856, dpi, 96), r.right - r.left);
                mmi->ptMinTrackSize.y = std::min<LONG>(MulDiv(582, dpi, 96), r.bottom - r.top);
            }
            return 0;
        }
        case WM_CLOSE:
            self->hide();
            return 0;
        case WM_PAINT:
            if (self->failed) {
                PAINTSTRUCT ps{};
                HDC dc = BeginPaint(h, &ps);
                RECT rc{};
                GetClientRect(h, &rc);
                FillRect(dc, &rc, self->bgBrush);
                SetBkMode(dc, TRANSPARENT);
                SetTextColor(dc, RGB(0x33, 0x22, 0x18));
                const wchar_t* msgTxt = L"爪爪桌面宠物已在后台运行。\r\n\r\n未能打开主界面，请确认应用目录有 WebView2Loader.dll，并已安装 Microsoft Edge WebView2 运行时。\r\n您仍可点击任务栏右下角爪印图标控制小白、66 和饭团。";
                RECT box = rc;
                InflateRect(&box, -48, -48);
                DrawTextW(dc, msgTxt, -1, &box, DT_CENTER | DT_VCENTER | DT_WORDBREAK);
                EndPaint(h, &ps);
                return 0;
            }
            break;
        }
        return DefWindowProcW(h, msg, wp, lp);
    }

    bool create(HINSTANCE inst, bool showInitially = true) {
        instance = inst;
        bgBrush = CreateSolidBrush(RGB(0xEC, 0xE7, 0xDF));
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = wndProc;
        wc.hInstance = inst;
        wc.lpszClassName = className;
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.hbrBackground = bgBrush;
        wc.hIcon = LoadIconW(inst, MAKEINTRESOURCEW(101));
        wc.hIconSm = wc.hIcon;
        RegisterClassExW(&wc);

        RECT work{0,0,GetSystemMetrics(SM_CXSCREEN),GetSystemMetrics(SM_CYSCREEN)};
        SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
        using GetDpiSystem = UINT(WINAPI*)();
        auto dpiFn = reinterpret_cast<GetDpiSystem>(GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForSystem"));
        const int dpi = dpiFn ? int(dpiFn()) : 96;
        const int w = std::min<int>(MulDiv(1016, dpi, 96), work.right-work.left);
        const int h = std::min<int>(MulDiv(700, dpi, 96), work.bottom-work.top);
        const int x = work.left + (work.right-work.left-w)/2;
        const int y = work.top + (work.bottom-work.top-h)/2;

        hwnd = CreateWindowExW(
            0, className, controlTitle(),
            WS_OVERLAPPEDWINDOW,
            x, y, w, h,
            nullptr, nullptr, inst, this);
        if (!hwnd) return false;
        if (showInitially) ShowWindow(hwnd, SW_SHOW);
        initWebView();
        return true;
    }

    void initWebView() {
        wchar_t exePath[32768]{};
        const auto pathLength = GetModuleFileNameW(nullptr, exePath, 32768);
        if (!pathLength || pathLength >= 32768) { failView(); return; }
        std::wstring dir(exePath);
        size_t slash = dir.find_last_of(L"\\/");
        if (slash != std::wstring::npos) dir.resize(slash);

        std::wstring localDll = dir + L"\\WebView2Loader.dll";
        loaderDll = LoadLibraryW(localDll.c_str());
        if (!loaderDll) {
            failed = true;
            InvalidateRect(hwnd, nullptr, TRUE);
            return;
        }
        auto createEnv = reinterpret_cast<CreateEnvFn>(GetProcAddress(loaderDll, "CreateCoreWebView2EnvironmentWithOptions"));
        if (!createEnv) {
            failed = true;
            InvalidateRect(hwnd, nullptr, TRUE);
            return;
        }

        std::wstring userData = localData();
        if (userData.empty()) { failView(); return; }
        CreateDirectoryW(userData.c_str(), nullptr);
        userData += L"\\WebView2";

        auto* envHandler = new EnvHandler([this](HRESULT hr, ICoreWebView2Environment* createdEnv) -> HRESULT {
            if (FAILED(hr) || !createdEnv || !hwnd) {
                failed = true;
                if (hwnd) InvalidateRect(hwnd, nullptr, TRUE);
                return S_OK;
            }
            env = createdEnv;
            auto* ctrlHandler = new CtrlHandler([this](HRESULT chr, ICoreWebView2Controller* createdCtrl) -> HRESULT {
                if (FAILED(chr) || !createdCtrl || !hwnd) {
                    failed = true;
                    if (hwnd) InvalidateRect(hwnd, nullptr, TRUE);
                    return S_OK;
                }
                controller = createdCtrl;
                controller->get_CoreWebView2(webview.GetAddressOf());
                if (!webview) { failed = true; InvalidateRect(hwnd, nullptr, TRUE); return S_OK; }

                Microsoft::WRL::ComPtr<ICoreWebView2Settings> settings;
                if (SUCCEEDED(webview->get_Settings(settings.GetAddressOf())) && settings) {
                    settings->put_AreDefaultContextMenusEnabled(FALSE);
                    settings->put_AreDevToolsEnabled(FALSE);
                    settings->put_IsStatusBarEnabled(FALSE);
                    settings->put_IsZoomControlEnabled(FALSE);
                    settings->put_IsBuiltInErrorPageEnabled(FALSE);
                }

                // Serve all UI & image assets directly from embedded PE resources (100% offline)
                if (FAILED(webview->AddWebResourceRequestedFilter(L"https://paw.local/*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL)))
                    return failView();
                EventRegistrationToken resTok{};
                auto* resHandler = new ResHandler([this](ICoreWebView2*, ICoreWebView2WebResourceRequestedEventArgs* args) -> HRESULT {
                    Microsoft::WRL::ComPtr<ICoreWebView2WebResourceRequest> req;
                    if (FAILED(args->get_Request(req.GetAddressOf())) || !req) return S_OK;
                    LPWSTR uriRaw = nullptr;
                    if (FAILED(req->get_Uri(&uriRaw)) || !uriRaw) return S_OK;
                    std::wstring uri(uriRaw);
                    CoTaskMemFree(uriRaw);

                    const std::wstring prefix = L"https://paw.local";
                    if (uri.rfind(prefix, 0) != 0) return S_OK;
                    std::wstring path = uri.substr(prefix.size());
                    size_t q = path.find(L'?');
                    if (q != std::wstring::npos) path.resize(q);

                    const wchar_t* mime = nullptr;
                    int resId = resourceIdForPath(path, mime);
                    const auto unavailable = [&]() -> HRESULT {
                        Microsoft::WRL::ComPtr<ICoreWebView2WebResourceResponse> notFound;
                        if (SUCCEEDED(env->CreateWebResourceResponse(nullptr, 404, L"Not Found", L"", notFound.GetAddressOf())))
                            args->put_Response(notFound.Get());
                        return S_OK;
                    };
                    if (!resId) return unavailable();
                    bool cursor = resId >= 501 && resId <= 503;
                    HRSRC rsrc = FindResourceW(instance, MAKEINTRESOURCEW(resId), cursor ? RT_CURSOR : RT_RCDATA);
                    if (!rsrc) return unavailable();
                    DWORD len = SizeofResource(instance, rsrc);
                    const BYTE* ptr = static_cast<const BYTE*>(LockResource(LoadResource(instance, rsrc)));
                    if (!ptr || !len) return unavailable();
                    if (cursor) {
                        if (len <= 4) return unavailable();
                        ptr += 4; len -= 4; // Skip the RT_CURSOR hotspot.
                    }

                    Microsoft::WRL::ComPtr<IStream> stream;
                    stream.Attach(SHCreateMemStream(ptr, len));
                    if (!stream) return unavailable();
                    // Reopening after an upgrade must never serve an old UI from the profile.
                    std::wstring headers = std::wstring(L"Content-Type: ") + mime +
                        L"\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff";
                    Microsoft::WRL::ComPtr<ICoreWebView2WebResourceResponse> resp;
                    if (SUCCEEDED(env->CreateWebResourceResponse(stream.Get(), 200, L"OK", headers.c_str(), resp.GetAddressOf())))
                        args->put_Response(resp.Get());
                    return S_OK;
                });
                HRESULT code = webview->add_WebResourceRequested(resHandler, &resTok);
                resHandler->Release();
                if (FAILED(code)) return failView();

                // Block any navigation outside https://paw.local/
                EventRegistrationToken navTok{};
                auto* navHandler = new NavHandler([](ICoreWebView2*, ICoreWebView2NavigationStartingEventArgs* args) -> HRESULT {
                    LPWSTR uriRaw = nullptr;
                    if (SUCCEEDED(args->get_Uri(&uriRaw)) && uriRaw) {
                        std::wstring uri(uriRaw);
                        CoTaskMemFree(uriRaw);
                        if (uri.rfind(L"https://paw.local/", 0) != 0) {
                            args->put_Cancel(TRUE);
                        }
                    }
                    return S_OK;
                });
                code = webview->add_NavigationStarting(navHandler, &navTok);
                navHandler->Release();
                if (FAILED(code)) return failView();

                // Receive commands from JS
                EventRegistrationToken msgTok{};
                auto* msgHandler = new MsgHandler([this](ICoreWebView2*, ICoreWebView2WebMessageReceivedEventArgs* args) -> HRESULT {
                    LPWSTR source = nullptr;
                    if (FAILED(args->get_Source(&source)) || !source) return S_OK;
                    const bool allowed = std::wstring(source).rfind(L"https://paw.local/", 0) == 0;
                    CoTaskMemFree(source);
                    if (!allowed) return S_OK;
                    LPWSTR jsonRaw = nullptr;
                    if (SUCCEEDED(args->TryGetWebMessageAsString(&jsonRaw)) && jsonRaw) {
                        std::string msg = toUtf8(jsonRaw);
                        CoTaskMemFree(jsonRaw);
                        if (onMessage) onMessage(msg);
                    }
                    return S_OK;
                });
                code = webview->add_WebMessageReceived(msgHandler, &msgTok);
                msgHandler->Release();
                if (FAILED(code)) return failView();

                resizeWebView();
                controller->put_IsVisible(IsWindowVisible(hwnd) ? TRUE : FALSE);
                // The page sends "ready" after registering the WebView2 message listener.
                if (FAILED(webview->Navigate(L"https://paw.local/index.html?glass"))) return failView();
                return S_OK;
            });
            const auto code = env->CreateCoreWebView2Controller(hwnd, ctrlHandler);
            ctrlHandler->Release();
            if (FAILED(code)) return failView();
            return S_OK;
        });
        HRESULT hr = createEnv(nullptr, userData.empty() ? nullptr : userData.c_str(), nullptr, envHandler);
        envHandler->Release();
        if (FAILED(hr)) {
            failed = true;
            InvalidateRect(hwnd, nullptr, TRUE);
        }
    }
};

} // namespace paws
