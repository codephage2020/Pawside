#pragma once
#include "profile.hpp"
#include <deque>
#include <vector>

namespace paws {
// The child owns the loopback endpoint. Only these inherited handles carry
// UI replies. Keep at most one request in flight, smaller than the pipe buffer.
struct LocalLink {
    HANDLE process=nullptr,input=nullptr,output=nullptr;
    HWND bubble=nullptr;
    std::string pending,lastCards,settings;
    std::deque<std::string> replies;
    std::wstring caption,shown;
    HFONT font=nullptr;
    int fontSize=0;
    bool waiting=false;
    int localFlags=0;
    std::string signal;

    static std::wstring executable(){
        wchar_t path[32768]{};
        DWORD n=GetModuleFileNameW(nullptr,path,32768);
        if(!n||n>=32768)return {};
        std::wstring file(path,n);
        return file.substr(0,file.find_last_of(L"\\/")+1)+L"paw.exe";
    }
    static void release(HANDLE& h){if(h){CloseHandle(h);h=nullptr;}}
    void stop(){
        release(input);release(output);
        if(process && WaitForSingleObject(process,500)==WAIT_TIMEOUT)TerminateProcess(process,1);
        release(process);
        if(bubble){DestroyWindow(bubble);bubble=nullptr;}
        if(font){DeleteObject(font);font=nullptr;fontSize=0;}
        localFlags=0;signal.clear();caption.clear();shown.clear();lastCards.clear();pending.clear();settings.clear();replies.clear();waiting=false;
    }
    bool start(bool connected=true){
        stop();
        SECURITY_ATTRIBUTES sa{sizeof(sa),nullptr,TRUE};
        HANDLE read=nullptr,write=nullptr;
        auto exe=executable();
        std::wstring cmd=L"\""+exe+(connected?L"\" serve":L"\" market-host");
        STARTUPINFOEXW info{};
        info.StartupInfo.cb=sizeof(info);
        info.StartupInfo.dwFlags=STARTF_USESTDHANDLES;
        PROCESS_INFORMATION pi{};
        SIZE_T bytes=0;
        InitializeProcThreadAttributeList(nullptr,1,0,&bytes);
        std::vector<BYTE> storage(bytes);
        info.lpAttributeList=reinterpret_cast<LPPROC_THREAD_ATTRIBUTE_LIST>(storage.data());
        if(!InitializeProcThreadAttributeList(info.lpAttributeList,1,0,&bytes))return false;
        if(CreatePipe(&read,&input,&sa,65536)&&CreatePipe(&output,&write,&sa,65536)&&
           SetHandleInformation(input,HANDLE_FLAG_INHERIT,0)&&SetHandleInformation(output,HANDLE_FLAG_INHERIT,0)){
            info.StartupInfo.hStdInput=read;
            info.StartupInfo.hStdOutput=write;
            info.StartupInfo.hStdError=write;
            HANDLE handles[]={read,write};
            if(UpdateProcThreadAttribute(info.lpAttributeList,0,PROC_THREAD_ATTRIBUTE_HANDLE_LIST,
                    handles,sizeof(handles),nullptr,nullptr) &&
               CreateProcessW(exe.c_str(),cmd.data(),nullptr,nullptr,TRUE,CREATE_NO_WINDOW|EXTENDED_STARTUPINFO_PRESENT,
                    nullptr,nullptr,&info.StartupInfo,&pi)){
                process=pi.hProcess;CloseHandle(pi.hThread);
            }
        }
        DeleteProcThreadAttributeList(info.lpAttributeList);
        release(read);release(write);
        if(!process)stop();
        return process!=nullptr;
    }
    bool poll(const std::string& state,std::string& line){
        if(!process||WaitForSingleObject(process,0)!=WAIT_TIMEOUT)return false;
        if(waiting){
            DWORD available=0,read=0;
            if(!PeekNamedPipe(output,nullptr,0,nullptr,&available,nullptr))return false;
            if(!available)return true;
            char buf[65536];
            if(!ReadFile(output,buf,std::min<DWORD>(available,sizeof(buf)),&read,nullptr))return false;
            pending.append(buf,read);
            if(pending.size()>2*1024*1024)return false;
            if(pending.back()!='\n')return true;
            pending.pop_back();line.swap(pending);waiting=false;
        }
        std::string request;
        if(state!=settings){settings=state;request=state+"\n";}
        if(!signal.empty()){request+=signal+"\n";signal.clear();}
        if(!replies.empty()){request+=replies.front()+"\n";replies.pop_front();}
        request+="{\"type\":\"poll\"}\n";
        DWORD sent=0;
        waiting=WriteFile(input,request.data(),DWORD(request.size()),&sent,nullptr)&&sent==request.size();
        return waiting;
    }
    void place(HWND owner,const Pt& p,const Box& desk,double dpi,bool quiet){
        if(quiet||caption.empty()){if(bubble)ShowWindow(bubble,SW_HIDE);return;}
        if(!bubble){
            bubble=CreateWindowExW(WS_EX_NOACTIVATE|WS_EX_TOOLWINDOW|WS_EX_TOPMOST,L"STATIC",L"",
                WS_POPUP|SS_CENTER|SS_CENTERIMAGE|SS_NOTIFY|SS_ENDELLIPSIS|SS_NOPREFIX,0,0,0,0,owner,nullptr,GetModuleHandleW(nullptr),nullptr);
        }
        if(int(14*dpi)!=fontSize){
            fontSize=int(14*dpi);
            HFONT next=CreateFontW(-fontSize,0,0,0,FW_MEDIUM,FALSE,FALSE,FALSE,DEFAULT_CHARSET,
                OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,CLEARTYPE_QUALITY,DEFAULT_PITCH,L"Microsoft YaHei UI");
            SendMessageW(bubble,WM_SETFONT,WPARAM(next),TRUE);
            if(font)DeleteObject(font);
            font=next;
        }
        int w=int(278*dpi),h=int(34*dpi);
        int x=int(limit(p.x-w*.5,desk.l,desk.r-w));
        int y=int(limit(p.y-112*dpi,desk.t,desk.b-h));
        if(shown!=caption){SetWindowTextW(bubble,caption.c_str());shown=caption;}
        SetWindowPos(bubble,HWND_TOPMOST,x,y,w,h,SWP_NOACTIVATE|SWP_SHOWWINDOW);
    }
};
} // namespace paws
