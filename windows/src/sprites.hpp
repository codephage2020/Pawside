#pragma once
#include <wincodec.h>
#include <wrl/client.h>
#include <string>
#include "portraits.hpp"
#include "shift.hpp"

namespace paws {
inline Portraits portraits;

inline bool Portraits::load(HINSTANCE instance) {
    using Microsoft::WRL::ComPtr;
    ComPtr<IWICImagingFactory> factory;
    if(FAILED(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,
                              IID_IWICImagingFactory,reinterpret_cast<void**>(factory.GetAddressOf()))))return false;
    for(int i=0;i<17;++i){
        auto resource=FindResourceW(instance,MAKEINTRESOURCEW(201+i),RT_RCDATA);
        if(!resource)return false;
        const auto length=SizeofResource(instance,resource);
        auto bytes=static_cast<BYTE*>(LockResource(LoadResource(instance,resource)));
        ComPtr<IWICStream> stream;
        ComPtr<IWICBitmapDecoder> decoder;
        ComPtr<IWICBitmapFrameDecode> frame;
        ComPtr<IWICFormatConverter> bitmap;
        UINT width=0,height=0;
        if(!bytes||!length||
           FAILED(factory->CreateStream(stream.GetAddressOf()))||
           FAILED(stream->InitializeFromMemory(bytes,length))||
           FAILED(factory->CreateDecoderFromStream(stream.Get(),nullptr,WICDecodeMetadataCacheOnLoad,decoder.GetAddressOf()))||
           FAILED(decoder->GetFrame(0,frame.GetAddressOf()))||
           FAILED(frame->GetSize(&width,&height))||
           width!=(i<12||i>=14?1280u:320u)||height!=(i<12||i>=14?960u:320u)||
           FAILED(factory->CreateFormatConverter(bitmap.GetAddressOf()))||
           FAILED(bitmap->Initialize(frame.Get(),GUID_WICPixelFormat32bppPBGRA,WICBitmapDitherTypeNone,
                                     nullptr,0,WICBitmapPaletteTypeCustom)))return false;
        auto& pixels=sheets[i].level[0];
        pixels.resize(width*height);
        if(FAILED(bitmap->CopyPixels(nullptr,width*4,width*height*4,reinterpret_cast<BYTE*>(pixels.data()))))return false;
        sheets[i].reduce(width,height);
    }
    return true;
}

// One small, reusable premultiplied BGRA DIB per pet. No desktop-sized surface.
struct Layer{
    HWND hwnd=nullptr,stacked=nullptr;
    HDC dc=nullptr;
    HBITMAP bmp=nullptr;
    HGDIOBJ before=nullptr;
    unsigned* data=nullptr;
    int n=0;
    bool visible=false;
    double scale=1;
    ~Layer(){
        if(dc){SelectObject(dc,before);DeleteObject(bmp);DeleteDC(dc);}
    }
    Turn turn;
    void move(Pt p){
        if(visible)SetWindowPos(hwnd,nullptr,lround(p.x)-n/2,lround(p.y)-n/2,0,0,SWP_NOACTIVATE|SWP_NOSIZE|SWP_NOZORDER);
    }
    void hide(){turn={};if(visible){ShowWindow(hwnd,SW_HIDE);visible=false;stacked=nullptr;}}
    void stackAfter(HWND target){
        if(visible&&stacked!=target&&SetWindowPos(hwnd,target,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_NOOWNERZORDER))
            stacked=target;
    }
    bool begin(double f, int minSize = 0){
        scale=f;
        int size=max(minSize, 2*int(ceil(100*f)));
        if(size%2)++size;
        if(n!=size){
            if(!dc)dc=CreateCompatibleDC(nullptr);
            if(bmp){SelectObject(dc,before);DeleteObject(bmp);}
            BITMAPINFO info{};
            info.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
            info.bmiHeader.biWidth=size;info.bmiHeader.biHeight=-size;
            info.bmiHeader.biPlanes=1;info.bmiHeader.biBitCount=32;
            bmp=CreateDIBSection(dc,&info,DIB_RGB_COLORS,reinterpret_cast<void**>(&data),nullptr,0);
            if(!bmp){n=0;return false;}
            n=size;before=SelectObject(dc,bmp);
        }
        std::fill_n(data,n*n,0u);
        return true;
    }
    void show(Pt p,double opacity){
        if(opacity<.002){hide();return;}
        BLENDFUNCTION blend{AC_SRC_OVER,0,(BYTE)round(limit(opacity,0,1)*255),AC_SRC_ALPHA};
        POINT from{},to{lround(p.x)-n/2,lround(p.y)-n/2};SIZE size{n,n};
        if(UpdateLayeredWindow(hwnd,nullptr,&to,&size,dc,&from,0,&blend,ULW_ALPHA)&&!visible){
            ShowWindow(hwnd,SW_SHOWNOACTIVATE);visible=true;
        }
    }
    void dot(double x,double y,double r,unsigned color,double opacity=1){
        if(opacity<=.002||r<=.01)return;
        x=x*scale+n*.5-.5;y=y*scale+n*.5-.5;r*=scale;
        for(int j=max(0,int(y-r-1));j<=min(n-1,int(y+r+1));++j)
        for(int i=max(0,int(x-r-1));i<=min(n-1,int(x+r+1));++i){
            int a=int(255*opacity*limit(r+.5-sqrt((i-x)*(i-x)+(j-y)*(j-y)),0,1));
            if(a<=0)continue;
            unsigned& v=data[j*n+i];
            unsigned rb=(((color&0xff00ff)*a+(v&0xff00ff)*(256-a))>>8)&0xff00ff;
            unsigned g=(((color&0xff00)*a+(v&0xff00)*(256-a))>>8)&0xff00;
            v=rb|g|((a+((v>>24)*(255-a))/255)<<24);
        }
    }
    void ring(double x,double y,double r,double thick,unsigned color,double opacity=1){
        if(opacity<=.002||r<=.1)return;
        double cx=x*scale+n*.5-.5,cy=y*scale+n*.5-.5,rs=r*scale,hs=thick*.5*scale;
        for(int j=max(0,int(cy-rs-hs-1));j<=min(n-1,int(cy+rs+hs+1));++j)
        for(int i=max(0,int(cx-rs-hs-1));i<=min(n-1,int(cx+rs+hs+1));++i){
            double d=fabs(sqrt((i-cx)*(i-cx)+(j-cy)*(j-cy))-rs);
            int a=int(255*opacity*limit(hs+.5-d,0,1));
            if(a<=0)continue;
            unsigned& v=data[j*n+i];
            unsigned rb=(((color&0xff00ff)*a+(v&0xff00ff)*(256-a))>>8)&0xff00ff;
            unsigned g=(((color&0xff00)*a+(v&0xff00)*(256-a))>>8)&0xff00;
            v=rb|g|((a+((v>>24)*(255-a))/255)<<24);
        }
    }
    void line(Pt a,Pt b,double r,unsigned c,double opacity=1){
        int k=max(1,int((b-a).length()*scale));
        for(int j=0;j<=k;j++){Pt p=a+(b-a)*(double(j)/k);dot(p.x,p.y,r,c,opacity);}
    }
    void star(double x,double y,double r,double opacity){
        if(opacity<=.005||r<=.1)return;
        for(int j=-6;j<=6;++j){
            double q=j/6.,w=r*(.12+.29*(1-fabs(q)));
            dot(x+r*q,y,w,0xffb42d,opacity);dot(x,y+r*q,w,0xffb42d,opacity);
        }
        dot(x,y,r*.33,0xfffbd7,opacity);
    }
    void heart(double x,double y,double s,double opacity){
        if(opacity<=.005||s<=.05)return;
        for(int pass=0;pass<2;++pass){
            unsigned c=pass?0xf54c6b:0xffffff;
            double pad=pass?0:1.6;
            for(int k=0;k<=10;++k){
                double v=k*.1;
                for(int side:{-1,1})
                    dot(x+side*4.6*(1-v)*s,y-3.5*s+9.5*v*s,(5.2-4.2*v)*s+pad,c,opacity);
            }
        }
        dot(x-3.5*s,y-4.5*s,1.9*s,0xffe8e2,opacity);
    }
    // Iridescent soap bubble + pop burst (port of macOS BubblePlay.swift)
    void bubble(double t,bool popped,double born,double popTime){
        if(popped){
            double u=limit((t-popTime)/.55,0,1);
            double expn=1-pow(1-u,3);
            double fade=1-max(0.,(u-.55)/.45);
            constexpr unsigned cols[]={0x4bceda,0xff9ac0,0xffd56e,0xffffff};
            for(int i=0;i<10;++i){
                double th=i*PI/5.;
                double r=20+expn*(i%2==0?38:25);
                double d=r+(1-u)*9;
                line({cos(th)*r,sin(th)*r},{cos(th)*d,sin(th)*d},2.4*(1-u)+.6,cols[i%4],fade);
            }
            // Cute "+1" teal pill badge floating upward
            double py=-8-14*expn;
            line({-11,py},{11,py},10.5,0x14665d,.92*fade);
            // "+"
            line({-8,py},{-2,py},1.7,0xffffff,fade);
            line({-5,py-3},{-5,py+3},1.7,0xffffff,fade);
            // "1"
            line({4,py-4},{6,py-5.5},1.6,0xffffff,fade);
            line({6,py-5.5},{6,py+4},1.7,0xffffff,fade);
            line({3.5,py+4},{8.5,py+4},1.5,0xffffff,fade);
            return;
        }
        double age=max(0.,t-born);
        double r=27.*min(1.,.18+age*5.)+1.2*sin(5.*age);
        dot(0,0,r,0x47cadc,.42);
        dot(-r*.15,-r*.15,r*.78,0xd2afff,.36);
        dot(-r*.24,-r*.24,r*.52,0x8cefff,.34);
        ring(0,0,r,3.6,0xffffff,.95);
        ring(0,0,r*.86,2.0,0xffadd7,.55);
        dot(-r*.36,-r*.36,r*.19,0xffffff,.92);
        dot(-r*.14,-r*.52,r*.09,0xffffff,.85);
    }
    void toy(double angle,double t,bool ball,double ballScale=1,double height=0){
        auto at=[&](double x,double y){return Pt{x*cos(angle)-y*sin(angle),x*sin(angle)+y*cos(angle)};};
        if(ball){
            if(height>0&&height<96*scale){
                double y=height/scale,fade=1-ease((y-16)/80);
                line({-7,y},{7,y},3.5,0x59352d,.075*fade);
            }
            double original=scale;
            scale*=ballScale;
            dot(0,0,17,0xffffff);dot(0,0,15,0xc42f45);dot(-1,-2,13,0xff573d);dot(-4,-4,9,0xff8859);
            for(int j=-13;j<=13;++j){Pt p=at(j,4-.034*j*j);dot(p.x,p.y,2.5,0xffe8af);}
            dot(-5,-7,3,0xffffff);scale=original;return;
        }
        for(int i:{-1,1})for(int j=0;j<2;j++)for(int k=4;k<76;k++){
            Pt p=at(-k,i*k*.14+sin(.1*k-t*7)*k*.12);dot(p.x,p.y,j?1.8:3.5,j?(i<0?0xff5584:0x37baea):0xffffff);
        }
        for(int i:{-1,1,0}){
            double a=.42*i+.11*sin(t*7+i);
            auto plume=[&](double u){double x=-(i?49:58)*u;return at(-5+x*cos(a),x*sin(a)+4*sin(u*4));};
            for(int j=0;j<3;++j)for(int k=0;k<50;k++){
                double u=k/50.;Pt p=plume(u);
                double w=(i?8:10)*sin(PI*u)*(k==34?.67:1);
                dot(p.x,p.y,j==2?.75:w+(j?0:1.9),j==1?(i<0?0xab80f2:i?0xfa6087:0x1dc9b6):0xffffff,j==2?.33:1);
            }
        }
        dot(0,0,12,0xffffff);dot(0,0,10,0xd48219);dot(-1,-1,8.7,0xffd453);dot(-3,-4,2,0xffffff);dot(0,4,2,0x6c3925);
    }
    void drawActivityFX(int pet,int act,double u){
        if(u<=0||u>=1)return;
        double dir=pet==1?-1.:1.;
        if(act==5){ // 喂零食: bone/fish biscuit + crumbs + floating heart
            double mx=pet==0?7.5:(pet==1?-1.7:5.);
            double my=pet==0?-33.:-30.5;
            if(u<.47){
                double a=ease((u-.17)/.23), bite=ease((u-.40)/.07);
                double tx=mx+dir*(28*(1-a*a)+3*(1-bite));
                double ty=8+(my-8)*a-34*a*(1-a);
                double sz=ease(u/.08)*(1-bite)*(1-.21*a);
                double op=ease(u/.06);
                if(sz>.05){
                    if(pet==0){ // Bone biscuit
                        line({tx-7*sz,ty},{tx+7*sz,ty},5.2*sz,0xffffff,op);
                        for(double s:{-1.,1.})for(double e:{-1.,1.})dot(tx+s*8*sz,ty+e*3.2*sz,4.6*sz,0xffffff,op);
                        line({tx-7*sz,ty},{tx+7*sz,ty},3.6*sz,0xf2a54b,op);
                        for(double s:{-1.,1.})for(double e:{-1.,1.})dot(tx+s*8*sz,ty+e*3.2*sz,3.2*sz,0xffcf70,op);
                    }else{ // Fish cookie
                        line({tx-5*sz,ty},{tx+6*sz,ty},6.5*sz,0xffffff,op);
                        line({tx-5*sz,ty},{tx+6*sz,ty},4.8*sz,0xf2a54b,op);
                        dot(tx+dir*9*sz,ty-3*sz,3.5*sz,0xf2a54b,op);
                        dot(tx+dir*9*sz,ty+3*sz,3.5*sz,0xf2a54b,op);
                        dot(tx-dir*3*sz,ty-1*sz,1.5*sz,0x71350e,op);
                    }
                }
            }
            constexpr double vels[]={-25.,17.,26.,-14.};
            for(int i=0;i<4;++i){
                double ct=(u-.42-.014*i)/.225;
                if(ct>0&&ct<1){
                    double rise=(i%2==0)?8.:-13.;
                    dot(mx+vels[i]*ct,my+4+41*ct*ct-rise*ct,(i%2==0?3.4:2.5),0xffbc5f,ease((1-ct)*2));
                }
            }
            double ht=(u-.56)/.43;
            if(ht>0&&ht<1)heart(dir*20+dir*8*ht,-48-22*(1-(1-ht)*(1-ht)),1.05*ease(ht/.22),ease(ht/.16)*ease((1-ht)/.29));
            double gt=(u-.68)/.20;
            if(gt>0&&gt<1)star(dir*13,-60-5*gt,5.5*sin(gt*PI),sin(gt*PI));
        }else if(act==6){ // 摸摸头: soft paw pad + sparkles + hearts
            double x=pet==0?6.:(pet==1?-10.:8.);
            double y=pet==0?-48.:-50.;
            double t=limit((u-.095)/.75,0,1);
            double a=cos(2*PI*t), push=1-a*a;
            double show=ease(u/.14)*ease((.96-u)/.15);
            double px=x-dir*14*a, py=y-11+9*push-8*(1-show);
            if(show>.05){
                dot(px,py+2,8.5*show,0x8d604c,show);
                dot(px,py+2,7.2*show,0xfff3e4,show);
                for(int k=-1;k<=1;++k){
                    dot(px+k*6.2*show,py-(6.5-2.6*abs(k))*show,4.2*show,0x8d604c,show);
                    dot(px+k*6.2*show,py-(6.5-2.6*abs(k))*show,3.1*show,0xfff3e4,show);
                    dot(px+k*6.2*show,py-(6.2-2.6*abs(k))*show,2.0*show,0xffab9b,show);
                }
                dot(px,py+3*show,4.2*show,0xf65a79,show);
            }
            for(int k=0;k<2;++k){
                double side=k==0?dir:-dir;
                double age=u-k*.375;
                for(int j=0;j<3;++j){
                    double gt=(age-.157-.059*j)/.23;
                    if(gt>0&&gt<1)star(x+side*(j-1)*10,y-2+2*j-4*gt,(4.8-.8*j)*sin(gt*PI),sin(gt*PI));
                }
                double ht=(age-.214)/.408;
                if(ht>0&&ht<1)heart(x-side*17-side*8*ht,y+1-20*(1-(1-ht)*(1-ht)),(k==0?.9:1.1)*ease(ht/.22),ease(ht/.16)*ease((1-ht)/.29));
            }
        }
    }
    void fillRoundRectPx(double x0, double y0, double w, double h, double rad, unsigned fillRgb, double fillA, unsigned borderRgb = 0, double borderW = 0, double borderA = 0){
        if(fillA<=.002 && borderA<=.002)return;
        rad=min(rad,min(w*.5,h*.5));
        int ix0=max(0,int(floor(x0-borderW-2))), ix1=min(n-1,int(ceil(x0+w+borderW+2)));
        int iy0=max(0,int(floor(y0-borderW-2))), iy1=min(n-1,int(ceil(y0+h+borderW+2)));
        double cx=x0+w*.5, cy=y0+h*.5, hx=w*.5-rad, hy=h*.5-rad;
        auto blendPx=[&](unsigned& v, unsigned rgb, int a){
            if(a<=0)return;
            unsigned r=(rgb>>16)&255, g=(rgb>>8)&255, b=rgb&255;
            unsigned pr=(r*a+127)/255, pg=(g*a+127)/255, pb=(b*a+127)/255;
            unsigned inv=255-a;
            unsigned va=v>>24, vr=(v>>16)&255, vg=(v>>8)&255, vb=v&255;
            unsigned oa=a+(va*inv+127)/255;
            unsigned or_=pr+(vr*inv+127)/255;
            unsigned og=pg+(vg*inv+127)/255;
            unsigned ob=pb+(vb*inv+127)/255;
            v=(min(255u,oa)<<24)|(min(255u,or_)<<16)|(min(255u,og)<<8)|min(255u,ob);
        };
        for(int y=iy0;y<=iy1;++y){
            double dy=fabs((y+.5)-cy)-hy;
            for(int x=ix0;x<=ix1;++x){
                double dx=fabs((x+.5)-cx)-hx;
                double dist=hypot(max(dx,0.),max(dy,0.))+min(max(dx,dy),0.)-rad;
                if(dist<1.0){
                    double cov=limit(.5-dist,0.,1.);
                    if(fillA>.002)blendPx(data[y*n+x],fillRgb,int(round(255*fillA*cov)));
                }
                if(borderW>0&&borderA>.002){
                    double bdist=fabs(dist)-borderW*.5;
                    if(bdist<1.0){
                        double bcov=limit(.5-bdist,0.,1.);
                        blendPx(data[y*n+x],borderRgb,int(round(255*borderA*bcov)));
                    }
                }
            }
        }
    }
    void drawTextPx(const std::wstring& text, int x, int y, int w, int h, int fontPx, unsigned rgb, double alpha, bool bold=true){
        if(text.empty()||w<=0||h<=0||alpha<=.01)return;
        HDC tdc=CreateCompatibleDC(nullptr);
        BITMAPINFO bi{};
        bi.bmiHeader.biSize=sizeof(BITMAPINFOHEADER);
        bi.bmiHeader.biWidth=w;bi.bmiHeader.biHeight=-h;
        bi.bmiHeader.biPlanes=1;bi.bmiHeader.biBitCount=32;
        unsigned* tpx=nullptr;
        HBITMAP tbmp=CreateDIBSection(tdc,&bi,DIB_RGB_COLORS,reinterpret_cast<void**>(&tpx),nullptr,0);
        if(!tbmp){DeleteDC(tdc);return;}
        HGDIOBJ oldB=SelectObject(tdc,tbmp);
        std::fill_n(tpx,w*h,0u);
        HFONT font=CreateFontW(-fontPx,0,0,0,bold?FW_BOLD:FW_MEDIUM,FALSE,FALSE,FALSE,DEFAULT_CHARSET,
                               OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,DEFAULT_PITCH|FF_SWISS,L"Microsoft YaHei UI");
        HGDIOBJ oldF=SelectObject(tdc,font);
        SetBkMode(tdc,TRANSPARENT);
        SetTextColor(tdc,RGB(255,255,255));
        RECT tr{0,0,w,h};
        DrawTextW(tdc,text.c_str(),int(text.size()),&tr,DT_CENTER|DT_VCENTER|DT_SINGLELINE|DT_NOPREFIX);
        unsigned r=(rgb>>16)&255, g=(rgb>>8)&255, b=rgb&255;
        for(int iy=0;iy<h;++iy){
            int dy=y+iy; if(dy<0||dy>=n)continue;
            for(int ix=0;ix<w;++ix){
                int dx=x+ix; if(dx<0||dx>=n)continue;
                unsigned mask=tpx[iy*w+ix]&255;
                if(!mask)continue;
                unsigned a=unsigned(round(mask*alpha));
                if(!a)continue;
                unsigned& v=data[dy*n+dx];
                unsigned inv=255-a;
                unsigned pr=(r*a+127)/255, pg=(g*a+127)/255, pb=(b*a+127)/255;
                unsigned oa=a+((v>>24)*inv+127)/255;
                unsigned or_=pr+(((v>>16)&255)*inv+127)/255;
                unsigned og=pg+(((v>>8)&255)*inv+127)/255;
                unsigned ob=pb+((v&255)*inv+127)/255;
                v=(min(255u,oa)<<24)|(min(255u,or_)<<16)|(min(255u,og)<<8)|min(255u,ob);
            }
        }
        SelectObject(tdc,oldF);DeleteObject(font);
        SelectObject(tdc,oldB);DeleteObject(tbmp);DeleteDC(tdc);
    }
    void drawShiftMark(const ShiftVisual& vis, int pet){
        double a=vis.markAlpha;
        if(vis.mark==MarkNone||a<=.02)return;
        double s=vis.markSide>=0?1.:-1.;
        double bob=sin(vis.markPulse)*2.2;
        double pop=.88+.14*sin(vis.markPulse*1.1);
        if(vis.mark==MarkAnger){
            double cx=s*(pet==0?34.:30.), cy=(pet==0?-54.:-46.)+bob;
            for(int pass=0;pass<2;++pass){
                unsigned c=pass?0xe84855:0xffffff;
                double w=pass?1.6:3.2;
                for(int q=0;q<4;++q){
                    double ang=q*PI*.5+.28;
                    auto rot=[&](double lx,double ly){return Pt{cx+(lx*cos(ang)-ly*sin(ang))*pop,cy+(lx*sin(ang)+ly*cos(ang))*pop};};
                    line(rot(3.5,10.),rot(4.2,4.2),w,c,a);
                    line(rot(4.2,4.2),rot(10.,3.5),w,c,a);
                }
            }
        }else if(vis.mark==MarkHeart){
            heart(s*32.,-48.-4.*a+bob,pop*1.05,a);
        }else if(vis.mark==MarkExclaim){
            double cx=s*28., cy=-56.+bob;
            line({cx,cy-10*pop},{cx,cy+1*pop},4.5*pop,0xffffff,a);
            dot(cx,cy+7.5*pop,4.3*pop,0xffffff,a);
            line({cx,cy-10*pop},{cx,cy+1*pop},2.6*pop,0xffbf2f,a);
            dot(cx,cy+7.5*pop,2.5*pop,0xffbf2f,a);
        }else if(vis.mark==MarkSpark){
            double cx=s*(pet==0?46.:40.), cy=-8.+bob;
            for(int i=0;i<5;++i){
                double ang=i*2*PI/5.+vis.markPulse*.12;
                Pt p0{cx+cos(ang)*5*pop,cy+sin(ang)*5*pop}, p1{cx+cos(ang)*14*pop,cy+sin(ang)*14*pop};
                line(p0,p1,2.6,0xffffff,a);
                line(p0,p1,1.3,0xffb82e,a);
            }
        }else if(vis.mark==MarkSweat){
            double cx=s*32., cy=-44.+fabs(bob)*1.4;
            line({cx,cy-8},{cx,cy+3},4.8,0xffffff,a);
            dot(cx,cy+4,6.4,0xffffff,a);
            line({cx,cy-7},{cx,cy+3},3.0,0x7cc8ff,a);
            dot(cx,cy+4,4.6,0x7cc8ff,a);
        }
    }
    void drawShiftBubble(const ShiftVisual& vis, double dpi){
        if(vis.bubbleText.empty()||vis.bubbleAlpha<=.02)return;
        double a=vis.bubbleAlpha;
        int fontPx=max(13,int(round(14.5*dpi)));
        HDC tdc=CreateCompatibleDC(nullptr);
        HFONT font=CreateFontW(-fontPx,0,0,0,FW_BOLD,FALSE,FALSE,FALSE,DEFAULT_CHARSET,
                               OUT_DEFAULT_PRECIS,CLIP_DEFAULT_PRECIS,ANTIALIASED_QUALITY,DEFAULT_PITCH|FF_SWISS,L"Microsoft YaHei UI");
        HGDIOBJ oldF=SelectObject(tdc,font);
        SIZE sz{};
        GetTextExtentPoint32W(tdc,vis.bubbleText.c_str(),int(vis.bubbleText.size()),&sz);
        SelectObject(tdc,oldF);DeleteObject(font);DeleteDC(tdc);

        double padX=12*dpi, padY=6*dpi;
        double pillW=min(double(n-12), sz.cx+padX*2);
        double pillH=sz.cy+padY*2;
        double headTop=n*.5-56.*scale;
        double pillY=max(6., headTop-pillH-12.*dpi+(1.-a)*5.*dpi);
        double pillX=n*.5-pillW*.5;
        fillRoundRectPx(pillX,pillY,pillW,pillH,pillH*.5,0xfffbf4,.96*a,0x35242b,1.5*dpi,.82*a);
        // Pointer tail dot
        double tailY=pillY+pillH+2.5*dpi;
        fillRoundRectPx(n*.5-3.5*dpi,tailY-3.5*dpi,7*dpi,7*dpi,3.5*dpi,0xfffbf4,.96*a,0x35242b,1.2*dpi,.75*a);
        drawTextPx(vis.bubbleText,int(round(pillX)),int(round(pillY)),int(round(pillW)),int(round(pillH)),fontPx,vis.bubbleTint,a,true);
    }
    void renderShift(const ShiftActorFrame& sf, double t, double dpi, bool outlined=false,bool expanded=false){
        Photo photo=Photo::sample(sf.pose,sf.pet,false,0,0,sf.huntCell,sf.huntSide,expanded);
        turn.apply(photo,sf.pet,t,expanded);
        portraits.draw(sf.pet,photo,data,n,scale,outlined);
        if(photo.asleep()&&sf.pose[Nap]>.72){
            double direction=sin(sf.pose[Yaw])>=0?1:-1;
            double z=ease((sf.pose[Nap]-.72)/.28);
            for(int k=0;k<2;k++){
                double x=direction*((sf.pet?20:19)+9*k);
                double y=-10-10*k-(sf.pet?24:29)+2*sin(2*t), h=3.2+1.4*k;
                for(int j=0;j<2;++j){
                    double w=j?1.26:2.7;unsigned c=j?0x786156:0xfff9ed;
                    line({x-h,y-h},{x+h,y-h},w,c,z);line({x+h,y-h},{x-h,y+h},w,c,z);line({x-h,y+h},{x+h,y+h},w,c,z);
                }
            }
        }
        drawShiftMark(sf.visual, sf.pet);
        drawShiftBubble(sf.visual, dpi);
    }
    void render(const Actor& b,int i,double t,bool holding,bool outlined=false,bool expanded=false,double carryAngle=7){
        const Pose& p=b.pose;
        const double actPhase=b.activityPhase(t);
        Photo photo=Photo::sample(p,i,holding,b.activity,actPhase,-1,1,expanded);
        turn.apply(photo,i,t,expanded&&!holding);
        if(expanded&&holding)Turn::place(photo,i,carryAngle,true);
        portraits.draw(i,photo,data,n,scale,outlined);
        if(actPhase>0)drawActivityFX(i,b.activity,actPhase);
        double direction=sin(p[Yaw])>=0?1:-1;
        if(p[Run]>.15&&actPhase<=0){
            double strength=p[Run]*(1-p[Nap]);
            for(int k=0;k<3;k++){
                double s=fmod(t*3+k*.33,1.);
                dot(-direction*(39+s*31),33-s*12,3+s*4,0xfff4d6,strength*(1-s));
                if(k<2)line({-direction*(53+8*s),6.+k*9},{-direction*(68+14*s),5.+k*9},1.4,0xffe3a6,.63*strength);
            }
        }
        if(photo.asleep()&&p[Nap]>.72&&!(i==1&&p[Cuddle]>.32)&&actPhase<=0){
            double z=ease((p[Nap]-.72)/.28);
            for(int k=0;k<2;k++){
                double x=direction*((i?20-5*p[Cuddle]:19+11*p[Belly])+9*k);
                double y=-10-10*k-(i?(i==2?29:22)-7*p[Cuddle]:29-13*p[Belly])+2*sin(2*t),h=3.2+1.4*k;
                for(int j=0;j<2;++j){
                    double w=j?1.26:2.7;unsigned c=j?0x786156:0xfff9ed;
                    line({x-h,y-h},{x+h,y-h},w,c,z);line({x+h,y-h},{x-h,y+h},w,c,z);line({x-h,y+h},{x+h,y+h},w,c,z);
                }
            }
        }
        if(t-b.spark<.43){
            double u=(t-b.spark)/.43;
            for(int k=0;k<3;k++)star(direction*(36+22*u+8*k),14-18*k-23*u,(5+2*k)*sin(PI*u),1-u);
        }
        if(p[Call]>.025){
            double h=p[Call],y=-68-4*h;
            heart(0,y,h*1.05,h);
        }
    }
};
}
