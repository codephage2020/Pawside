#pragma once
#include <windows.h>
#include <wincrypt.h>
#include <commdlg.h>
#include <shlobj.h>
#include <wincodec.h>
#include <wrl/client.h>
#include <cstdint>
#include <string>
#include <vector>
#include "profile.hpp"

namespace paws {
// The web UI only supplies image bytes and a requested action. Both a file path
// and the clipboard are exclusively managed by the local Windows host.
struct StickerOutput {
    using Data = std::vector<BYTE>;
    static bool decode(const std::string& src, bool gif, Data& bytes, Data* dib) {
        using Microsoft::WRL::ComPtr;
        if (src.empty() || src.size() > 22 * 1024 * 1024) return false;
        DWORD size = DWORD(src.size());
        bytes.resize(size);
        if (!CryptStringToBinaryA(src.data(), size, CRYPT_STRING_BASE64, bytes.data(), &size, nullptr, nullptr)
            || size < 16) return false;
        bytes.resize(size);
        ComPtr<IWICImagingFactory> f;
        ComPtr<IWICStream> stream;
        ComPtr<IWICBitmapDecoder> decoder;
        ComPtr<IWICBitmapFrameDecode> frame;
        UINT w = 0, h = 0;
        GUID type{};
        if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                                    IID_IWICImagingFactory, reinterpret_cast<void**>(f.GetAddressOf()))) ||
            FAILED(f->CreateStream(stream.GetAddressOf())) ||
            FAILED(stream->InitializeFromMemory(bytes.data(), size)) ||
            FAILED(f->CreateDecoderFromStream(stream.Get(), nullptr, WICDecodeMetadataCacheOnDemand, decoder.GetAddressOf())) ||
            FAILED(decoder->GetContainerFormat(&type)) ||
            !IsEqualGUID(type, gif ? GUID_ContainerFormatGif : GUID_ContainerFormatJpeg) ||
            FAILED(decoder->GetFrame(0, frame.GetAddressOf())) ||
            FAILED(frame->GetSize(&w,&h)) || w < 1 || h < 1 || w > 4096 || h > 4096) return false;
        if (gif || !dib) return true;

        ComPtr<IWICFormatConverter> rgb;
        if (FAILED(f->CreateFormatConverter(rgb.GetAddressOf())) ||
            FAILED(rgb->Initialize(frame.Get(), GUID_WICPixelFormat32bppBGR, WICBitmapDitherTypeNone,
                                   nullptr, 0, WICBitmapPaletteTypeCustom))) return false;
        BITMAPINFOHEADER header{};
        header.biSize = sizeof(header);
        header.biWidth = LONG(w);
        header.biHeight = -LONG(h);
        header.biPlanes = 1;
        header.biBitCount = 32;
        header.biCompression = BI_RGB;
        header.biSizeImage = w*h*4;
        dib->resize(sizeof(header) + header.biSizeImage);
        memcpy(dib->data(), &header, sizeof(header));
        return SUCCEEDED(rgb->CopyPixels(nullptr, w*4, header.biSizeImage, dib->data() + sizeof(header)));
    }

    static bool writeNew(const std::wstring& path, const Data& bytes) {
        HANDLE out = CreateFileW(path.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (out == INVALID_HANDLE_VALUE) return false;
        DWORD n = 0;
        bool ok = WriteFile(out, bytes.data(), DWORD(bytes.size()), &n, nullptr) && n == bytes.size() && FlushFileBuffers(out);
        CloseHandle(out);
        if (!ok) DeleteFileW(path.c_str());
        return ok;
    }
    static std::wstring uniqueName() {
        GUID guid{};
        wchar_t id[40]{};
        if (FAILED(CoCreateGuid(&guid)) || !StringFromGUID2(guid,id,40)) return {};
        return std::wstring(L"Paw-") + id;
    }
    static std::string save(HWND owner, bool gif, const Data& bytes) {
        wchar_t path[2048]{};
        SYSTEMTIME date{};
        GetLocalTime(&date);
        swprintf(path, 2048, L"爪爪-%04d%02d%02d-%02d%02d%02d.%ls", date.wYear, date.wMonth, date.wDay,
            date.wHour, date.wMinute, date.wSecond, gif ? L"gif" : L"jpg");
        OPENFILENAMEW info{};
        info.lStructSize = sizeof(info);
        info.hwndOwner = owner;
        info.lpstrFile = path;
        info.nMaxFile = 2048;
        info.lpstrTitle = gif ? L"保存动图" : L"保存图片";
        info.lpstrFilter = gif ? L"GIF 动图 (*.gif)\0*.gif\0" : L"JPEG 图片 (*.jpg, *.jpeg)\0*.jpg;*.jpeg\0";
        info.lpstrDefExt = gif ? L"gif" : L"jpg";
        info.Flags = OFN_PATHMUSTEXIST | OFN_OVERWRITEPROMPT | OFN_NOCHANGEDIR | OFN_EXPLORER;
        if (!GetSaveFileNameW(&info)) return CommDlgExtendedError() ? "write" : "cancel";
        const wchar_t* ext = wcsrchr(path, L'.');
        if (!ext || (gif ? _wcsicmp(ext, L".gif") :
                     (_wcsicmp(ext, L".jpg") && _wcsicmp(ext, L".jpeg")))) return "extension";
        // Write beside the destination first so an interrupted save keeps the previous file.
        const std::wstring name = uniqueName();
        if (name.empty()) return "write";
        const auto temp = std::wstring(path, info.nFileOffset) + name + L".tmp";
        if (!writeNew(temp, bytes)) return "write";
        if (MoveFileExW(temp.c_str(), path, MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return "ok";
        DeleteFileW(temp.c_str());
        return "write";
    }
    static HGLOBAL block(const void* data, size_t size) {
        HGLOBAL h = GlobalAlloc(GMEM_MOVEABLE, size);
        if (h) {
            void* p = GlobalLock(h);
            if (!p) { GlobalFree(h); return nullptr; }
            memcpy(p,data,size);
            GlobalUnlock(h);
        }
        return h;
    }
    static void discardExpiredCopies(const std::wstring& dir) {
        WIN32_FIND_DATAW f{};
        HANDLE search = FindFirstFileW((dir+L"Paw-{*}.gif").c_str(),&f);
        if (search == INVALID_HANDLE_VALUE) return;
        FILETIME time{};
        GetSystemTimeAsFileTime(&time);
        const auto ticks = [](const FILETIME& ft) { return (uint64_t(ft.dwHighDateTime) << 32) | ft.dwLowDateTime; };
        const uint64_t expiry = ticks(time) - 7ULL*86400*10000000;
        do {
            GUID id{};
            std::wstring file(f.cFileName);
            if (!(f.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT))
                && file.size()==46 && ticks(f.ftLastWriteTime)<expiry
                && SUCCEEDED(CLSIDFromString(file.substr(4,38).c_str(),&id))) {
                DeleteFileW((dir + file).c_str());
            }
        } while (FindNextFileW(search,&f));
        FindClose(search);
    }
    static std::string copy(HWND owner, bool gif, const Data& bytes, const Data& dib) {
        std::wstring file;
        Data payload;
        if (gif) {
            const auto root = localData(), leaf = uniqueName();
            if (root.empty() || leaf.empty()) return "write";
            const auto dir = root + L"\\StickerCopies\\";
            SHCreateDirectoryExW(nullptr,dir.c_str(),nullptr);
            file = dir + leaf + L".gif";
            if (!writeNew(file, bytes)) return "write";
            discardExpiredCopies(dir);
            DROPFILES drop{};
            drop.pFiles = sizeof(drop);
            drop.fWide = TRUE;
            payload.resize(sizeof(drop) + sizeof(wchar_t)*(file.size()+2), 0);
            memcpy(payload.data(), &drop, sizeof(drop));
            memcpy(payload.data()+sizeof(drop), file.c_str(), file.size()*sizeof(wchar_t));
        }
        // A GIF file drop preserves every frame in clients that flatten image data.
        const Data& primary = gif ? payload : dib;
        HGLOBAL h = block(primary.data(),primary.size());
        bool ok = false;
        if (h && OpenClipboard(owner)) {
            ok = EmptyClipboard() && SetClipboardData(gif ? CF_HDROP : CF_DIB, h);
            if (ok) {
                UINT format = RegisterClipboardFormatW(gif ? L"GIF" : L"JFIF");
                HGLOBAL raw = block(bytes.data(),bytes.size());
                if (raw && (!format || !SetClipboardData(format,raw))) GlobalFree(raw);
            }
            CloseClipboard();
        }
        if (!ok) {
            if (h) GlobalFree(h);
            if (!file.empty()) DeleteFileW(file.c_str());
        }
        return ok ? "ok" : "clipboard";
    }
    static std::string deliver(HWND owner, const std::string& action, const std::string& format,
                               const std::string& data) {
        if ((action != "copy" && action != "save") || (format != "gif" && format != "jpg")) return "invalid";
        bool gif = format == "gif";
        Data bytes, dib;
        if (!decode(data, gif, bytes, action == "copy" ? &dib : nullptr)) return "invalid";
        return action == "copy" ? copy(owner, gif, bytes, dib) : save(owner, gif, bytes);
    }
};
} // namespace paws
