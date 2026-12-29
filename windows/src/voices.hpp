#pragma once
#include "profile.hpp"
#include <commctrl.h>
#include <commdlg.h>
#include <shlobj.h>
#include <initguid.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <wrl/client.h>
#include <algorithm>
#include <cmath>
#include <cstring>
#include <string>
#include <vector>
#include "../../voice/Rate.hpp"

namespace paws {
using Microsoft::WRL::ComPtr;

struct VoiceChoices {
    std::vector<BYTE> clips = std::vector<BYTE>(PAW_VOICE_MAX_BYTES * PAW_VOICE_CHOICES);
    int size[PAW_VOICE_CHOICES]{}, offset[PAW_VOICE_CHOICES]{};
    int count=0, choice=0;

    BYTE* current() { return clips.data()+choice*PAW_VOICE_MAX_BYTES; }
    static HRESULT CALLBACK action(HWND window, UINT msg, WPARAM button, LPARAM, LONG_PTR context) {
        auto& t=*reinterpret_cast<VoiceChoices*>(context);
        if (msg==TDN_RADIO_BUTTON_CLICKED && button>=200 && button<200+unsigned(t.count)) {
            PlaySoundW(nullptr,nullptr,0);
            t.choice=int(button)-200;
        }
        if (msg==TDN_BUTTON_CLICKED && button==101) {
            if(!PlaySoundW(reinterpret_cast<LPCWSTR>(t.current()),nullptr,SND_MEMORY|SND_ASYNC|SND_NODEFAULT))
                MessageBoxW(window,L"播放失败，请检查系统音频输出。",L"爪爪",MB_OK|MB_ICONWARNING);
            return S_FALSE; // Keep the audition window open.
        }
        return S_OK;
    }
    bool confirm(HWND owner, const std::wstring& name) {
        const TASKDIALOG_BUTTON buttons[]={{101,L"试听"},{102,L"使用这段"},{IDCANCEL,L"取消"}};
        TASKDIALOG_BUTTON options[PAW_VOICE_CHOICES]{};
        wchar_t labels[PAW_VOICE_CHOICES][80]{};
        for(int i=0;i<count;++i){
            double start=double(offset[i])/PAW_VOICE_RATE;
            double end=start+double(size[i]-44)/(2*PAW_VOICE_RATE);
            swprintf(labels[i],80,L"%ls    %.2f – %.2f 秒",i==0 ? L"推荐" : i==1 ? L"片段 2" : L"片段 3",start,end);
            options[i]={200+i,labels[i]};
        }
        TASKDIALOGCONFIG dialog{};
        dialog.cbSize=sizeof(dialog);
        dialog.hwndParent=owner;
        dialog.dwFlags=TDF_ALLOW_DIALOG_CANCELLATION;
        dialog.pszWindowTitle=L"爪爪 · 宠物叫声";
        std::wstring title=L"为"+name+L"选择叫声";
        dialog.pszMainInstruction=title.c_str();
        dialog.pszContent=L"已在本机自动选段、降噪并调整音量。";
        dialog.pButtons=buttons;dialog.cButtons=3;dialog.nDefaultButton=101;
        dialog.pRadioButtons=options;dialog.cRadioButtons=count;dialog.nDefaultRadioButton=200;
        dialog.pfCallback=action;dialog.lpCallbackData=reinterpret_cast<LONG_PTR>(this);
        int button=0;
        HRESULT result=TaskDialogIndirect(&dialog,&button,nullptr,nullptr);
        PlaySoundW(nullptr,nullptr,0);
        if(FAILED(result))MessageBoxW(owner,L"无法打开试听窗口，原叫声已保留。",L"爪爪",MB_OK|MB_ICONERROR);
        return button==102 && SUCCEEDED(result);
    }
};

// Load the system decoders only during import. Machines without the
// Windows Media Feature Pack can still play every installed voice.
struct VoiceDecoder {
    HMODULE platform=LoadLibraryExW(L"mfplat.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
    HMODULE readers=LoadLibraryExW(L"mfreadwrite.dll",nullptr,LOAD_LIBRARY_SEARCH_SYSTEM32);
    decltype(&MFShutdown) shutdown=nullptr;
    ~VoiceDecoder(){
        if(shutdown)shutdown();
        if(readers)FreeLibrary(readers);
        if(platform)FreeLibrary(platform);
    }

    LPCWSTR decode(const wchar_t* path, VoiceChoices& result) {
        const auto missing=L"需要 Windows 媒体功能包才能导入录音。";
        const auto error=L"音频读取失败，请换用 WAV、MP3 或 M4A 文件。";
        if(!platform || !readers)return missing;
        auto startup=reinterpret_cast<decltype(&MFStartup)>(GetProcAddress(platform,"MFStartup"));
        auto stop=reinterpret_cast<decltype(&MFShutdown)>(GetProcAddress(platform,"MFShutdown"));
        auto mediaType=reinterpret_cast<decltype(&MFCreateMediaType)>(GetProcAddress(platform,"MFCreateMediaType"));
        auto open=reinterpret_cast<decltype(&MFCreateSourceReaderFromURL)>(GetProcAddress(readers,"MFCreateSourceReaderFromURL"));
        if(!startup || !stop || !mediaType || !open || FAILED(startup(MF_VERSION,MFSTARTUP_LITE)))return missing;
        shutdown=stop;
        ComPtr<IMFSourceReader> reader;
        ComPtr<IMFMediaType> requested,actual;
        constexpr DWORD audio=MF_SOURCE_READER_FIRST_AUDIO_STREAM;
        if(FAILED(open(path,nullptr,&reader)) ||
            FAILED(reader->SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS,FALSE)) ||
            FAILED(reader->SetStreamSelection(audio,TRUE)) ||
            FAILED(mediaType(&requested)) ||
            FAILED(requested->SetGUID(MF_MT_MAJOR_TYPE,MFMediaType_Audio)) ||
            FAILED(requested->SetGUID(MF_MT_SUBTYPE,MFAudioFormat_PCM)) ||
            FAILED(reader->SetCurrentMediaType(audio,nullptr,requested.Get())) ||
            FAILED(reader->GetCurrentMediaType(audio,&actual))) return error;
        UINT32 hz=0,channels=0,bits=0;
        if(FAILED(actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND,&hz)) || hz<8000 || hz>192000 ||
           FAILED(actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS,&channels)) || channels<1 || channels>2 ||
           FAILED(actual->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE,&bits)) ||
           (bits!=8 && bits!=16 && bits!=24 && bits!=32)) return error;
        const unsigned width=bits/8;
        std::vector<float> values;
        int empty=0;
        for(;;){
            DWORD flags=0;
            ComPtr<IMFSample> sample;
            if(FAILED(reader->ReadSample(audio,0,nullptr,&flags,nullptr,&sample)) ||
               (flags&(MF_SOURCE_READERF_ERROR|MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED)))return error;
            if(sample){
                ComPtr<IMFMediaBuffer> buffer;
                BYTE* data=nullptr;
                DWORD length=0;
                if(FAILED(sample->ConvertToContiguousBuffer(&buffer)) || FAILED(buffer->Lock(&data,nullptr,&length)))return error;
                if(length%(width*channels)){buffer->Unlock();return error;}
                if(values.size()+length/width>hz*channels*PAW_VOICE_INPUT_SECONDS){
                    buffer->Unlock();return L"录音超过 2 分钟，请先截取包含叫声的部分。";
                }
                for(DWORD i=0;i<length;i+=width){
                    if(width==1){values.push_back((data[i]-128)/128.f);continue;}
                    uint32_t word=0;
                    std::memcpy(&word,data+i,width);
                    values.push_back(int32_t(word<<(32-bits))/2147483648.f);
                }
                buffer->Unlock();
                empty=length ? 0 : empty+1;
            }else ++empty;
            if(flags&MF_SOURCE_READERF_ENDOFSTREAM)break;
            if(empty>256)return error;
        }
        auto pcm=voiceResample(values,int(hz),int(channels));
        result.count=pawVoicePrepare(pcm.data(),int(pcm.size()/channels),int(channels),
            result.clips.data(),int(result.clips.size()),result.size,result.offset);
        return result.count ? nullptr : L"声音太短或太轻，请换一段叫声清楚的录音。";
    }
};

struct PetVoices {
    static constexpr UINT baseID=40;
    const wchar_t* names[3]={L"小白",L"66",L"饭团"};
    const wchar_t* files[3]={L"bai.wav",L"liu.wav",L"fan.wav"};
    std::wstring directory;
    std::vector<BYTE> saved[3];
    const BYTE* stockPtr[3]{};
    DWORD stockSize[3]{};
    HINSTANCE module=nullptr;
    void load(HINSTANCE instance) {
        module=instance;
        const auto root = localData();
        if (!root.empty()) directory = root + L"\\Voices\\";
        for(int i=0;i<3;++i){
            auto asset=FindResourceW(instance,MAKEINTRESOURCEW(102+i),L"WAVE");
            if(asset){
                stockSize[i]=SizeofResource(instance,asset);
                stockPtr[i]=static_cast<const BYTE*>(LockResource(LoadResource(instance,asset)));
            }
            if(directory.empty())continue;
            HANDLE f=CreateFileW((directory+files[i]).c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,0,nullptr);
            if(f==INVALID_HANDLE_VALUE)continue;
            LARGE_INTEGER len{};
            if(GetFileSizeEx(f,&len) && len.QuadPart>=44 && len.QuadPart<=PAW_VOICE_MAX_BYTES){
                DWORD bytes=0;
                saved[i].resize(len.LowPart);
                if(!ReadFile(f,saved[i].data(),len.LowPart,&bytes,nullptr) || bytes!=len.LowPart ||
                   !pawVoiceValid(saved[i].data(),int(bytes)))saved[i].clear();
            }
            CloseHandle(f);
        }
    }
    bool hasCustom(int index) const {
        return index>=0 && index<3 && !saved[index].empty();
    }
    double durationSeconds(int index) const {
        if(index<0||index>=3)return .82;
        double sz=saved[index].empty()?double(stockSize[index]):double(saved[index].size());
        return std::max(.45,(sz-44.0)/(2.0*PAW_VOICE_RATE));
    }
    std::vector<int> waveformBars(int index, int count=28) const {
        std::vector<int> out(count, 18);
        if(index<0||index>=3)return out;
        const BYTE* ptr=saved[index].empty()?stockPtr[index]:saved[index].data();
        DWORD sz=saved[index].empty()?stockSize[index]:DWORD(saved[index].size());
        if(!ptr||sz<=44)return out;
        const int samples=int((sz-44)/2);
        const int16_t* pcm=reinterpret_cast<const int16_t*>(ptr+44);
        std::vector<double> rms(count,0.0);
        double peak=1e-6;
        for(int b=0;b<count;++b){
            int a0=(b*samples)/count, a1=((b+1)*samples)/count;
            double sum=0;
            int n=std::max(1,a1-a0);
            for(int k=a0;k<a1;++k){double v=pcm[k]/32768.0;sum+=v*v;}
            rms[b]=std::sqrt(sum/n);
            if(rms[b]>peak)peak=rms[b];
        }
        for(int b=0;b<count;++b){
            double norm=std::pow(rms[b]/peak,0.65);
            out[b]=std::max(12,std::min(100,int(std::lround(12+88*norm))));
        }
        return out;
    }
    double play(int index, HWND preview=nullptr) {
        if(index<0||index>=3)return .82;
        const auto& clip=saved[index];
        BOOL started=clip.empty() ?
            PlaySoundW(MAKEINTRESOURCEW(102+index),module,SND_ASYNC|SND_NODEFAULT|SND_RESOURCE) :
            PlaySoundW(reinterpret_cast<LPCWSTR>(clip.data()),nullptr,SND_ASYNC|SND_NODEFAULT|SND_MEMORY);
        if(!started && preview)MessageBoxW(preview,L"播放失败，请检查系统音频输出。",L"爪爪",MB_OK|MB_ICONWARNING);
        return durationSeconds(index);
    }
    void menu(HMENU parent) const {
        HMENU root=CreatePopupMenu();
        for(int i=0;i<3;++i){
            HMENU sub=CreatePopupMenu();
            UINT id=baseID+3*i;
            AppendMenuW(sub,MF_STRING,id,L"试听叫声");
            AppendMenuW(sub,MF_STRING,id+1,L"导入声音…");
            AppendMenuW(sub,MF_STRING|(saved[i].empty()?MF_GRAYED:0),id+2,L"恢复默认…");
            std::wstring label=names[i];
            if(!saved[i].empty())label+=L"　自定义";
            AppendMenuW(root,MF_POPUP,reinterpret_cast<UINT_PTR>(sub),label.c_str());
        }
        AppendMenuW(parent,MF_POPUP,reinterpret_cast<UINT_PTR>(root),L"宠物叫声");
    }
    bool write(int pet, VoiceChoices& result) {
        if(directory.empty())return false;
        SHCreateDirectoryExW(nullptr,directory.c_str(),nullptr);
        auto target=directory+files[pet], temporary=target+L".tmp";
        HANDLE file=CreateFileW(temporary.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
        if(file==INVALID_HANDLE_VALUE)return false;
        DWORD bytes=0,size=result.size[result.choice];
        bool ok=WriteFile(file,result.current(),size,&bytes,nullptr) && bytes==size && FlushFileBuffers(file);
        CloseHandle(file);
        if(!ok || !MoveFileExW(temporary.c_str(),target.c_str(),MOVEFILE_REPLACE_EXISTING|MOVEFILE_WRITE_THROUGH)){
            DeleteFileW(temporary.c_str());return false;
        }
        saved[pet].assign(result.current(),result.current()+size);
        return true;
    }
    bool importFor(HWND owner, int pet) {
        if(pet<0||pet>=3)return false;
        PlaySoundW(nullptr,nullptr,0);
        std::wstring title=std::wstring(names[pet])+L"的叫声";
        wchar_t path[32768]{};
        OPENFILENAMEW picker{};
        picker.lStructSize=sizeof(picker);picker.hwndOwner=owner;
        picker.lpstrTitle=L"选择录音（最长 2 分钟）";
        picker.lpstrFile=path;picker.nMaxFile=32768;
        picker.lpstrFilter=L"录音 (WAV、MP3、M4A、AAC、FLAC、WMA)\0*.wav;*.mp3;*.m4a;*.aac;*.flac;*.wma\0";
        picker.Flags=OFN_FILEMUSTEXIST|OFN_PATHMUSTEXIST|OFN_NOCHANGEDIR|OFN_EXPLORER;
        if(!GetOpenFileNameW(&picker))return false;
        VoiceChoices result;
        if(auto failure=VoiceDecoder().decode(path,result)){
            MessageBoxW(owner,failure,title.c_str(),MB_OK|MB_ICONWARNING);
            return false;
        }
        if(result.confirm(owner,names[pet])){
            if(write(pet,result))return true;
            MessageBoxW(owner,L"保存失败，原叫声已保留。请检查本机可用空间。",title.c_str(),MB_OK|MB_ICONERROR);
        }
        return false;
    }
    bool resetFor(HWND owner, int pet) {
        if(pet<0||pet>=3||saved[pet].empty())return false;
        PlaySoundW(nullptr,nullptr,0);
        std::wstring title=std::wstring(names[pet])+L"的叫声";
        if(MessageBoxW(owner,L"恢复默认叫声并移除这只宠物的自定义录音？",
            title.c_str(),MB_OKCANCEL|MB_DEFBUTTON2|MB_ICONQUESTION)!=IDOK)return false;
        if(DeleteFileW((directory+files[pet]).c_str()) || GetLastError()==ERROR_FILE_NOT_FOUND){
            saved[pet].clear();
            return true;
        }
        MessageBoxW(owner,L"恢复失败，原叫声已保留。",title.c_str(),MB_OK|MB_ICONERROR);
        return false;
    }
    void select(HWND owner,UINT id) {
        int pet=(id-baseID)/3,command=(id-baseID)%3;
        PlaySoundW(nullptr,nullptr,0);
        if(command==0){play(pet,owner);return;}
        if(command==2){resetFor(owner,pet);return;}
        importFor(owner,pet);
    }
};
}
