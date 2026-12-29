#pragma once
#include "engine.hpp"
#include "wardrobe.hpp"

namespace paws {
// Row-major 4 x 3 sheets, in the same order as PhotoMotion on macOS.
// Positive Y points down in the overlay. Feet stay 18px from the cell bottom.
struct Photo {
    int frame;
    double size=107, facing=1, x=0, lift=0;
    bool asleep() const {return frame==11||frame==48||frame==49;}

    static Photo sampleActivity(int act,int pet,double u,double dir) {
        switch(act){
        case 1: // 舔鼻子 (lick)
            if((u>=.23&&u<.43)||(u>=.55&&u<.71))return {15,107,1};
            return {(u>=.71&&u<.82)?1:0,107,1};
        case 2: { // 伸懒腰 (stretch)
            double t=min(u,1-u);
            if(t<.055)return {0};
            if(t<.13)return {12,105,dir};
            if(t<.21)return {13,113,dir};
            if(t<.28)return {21,119,dir};
            return {20,125,dir};
        }
        case 3: { // 跳扑 (jump)
            if(u<.055||u>.95)return {0};
            if(u<.13||u>.86)return {12,105,dir};
            if(u<.19||u>.79)return {13,113,dir};
            if(u<.31||u>.71)return {21,119,dir};
            double t=(u-.31)/.40, arc=4*t*(1-t);
            double height=pet==0?16.:(pet==1?22.:18.);
            return {22,107,dir,dir*5*arc,height*arc};
        }
        case 4: { // 露肚皮 (belly)
            double t=min(u,1-u);
            if(t<.055)return {0};
            if(t<.12)return {12,105,dir};
            if(t<.20)return {21,117,dir};
            if(t<.28)return {10,115,pet==2?dir:-dir};
            return {23,116,-dir,dir*4*sin((u-.5)*2*PI)};
        }
        case 5: { // 喂零食 (snack)
            if(u<.20)return {0};
            if(u<.47)return {14,107,1};
            if(u<.72)return {15,107,1};
            return {(u<.86)?1:0,107,1};
        }
        case 6: { // 摸摸头 (petting)
            if(u<.12||u>.92)return {0};
            if((u>=.20&&u<.44)||(u>=.56&&u<.82))return {1,108,pet==1?-dir:dir};
            return {0,108,pet==1?-dir:dir};
        }
        default: return {0};
        }
    }

    static Photo gait(const Step& step,int pet,double run){
        const int i=min(7,int(step.phase*8));
        const bool running=run>.55;
        const auto& key=running?runs[pet][i]:walks[pet][i];
        const int frame=((i&1)?(running?54:50):(running?16:4))+i/2;
        constexpr double height[]={6,6.45,5};
        const double arc=height[pet]*(1-cos((step.phase-.035)*2*PI));
        return {frame,key.size,step.side,step.side*key.lead,
                mix(step.lift,arc,ease((run-.36)/.39))+key.rise};
    }
    static Photo sample(const Pose& p,int pet,bool carrying,int activity=0,double activityPhase=0,int huntCell=-1,double huntSide=1,bool expanded=false) {
        const Step step(pet,p);
        const double dir=step.side;
        const int walk=4+step.index;
        if(huntCell>=0&&huntCell<12)return {24+huntCell,huntCell==9?111.:(huntCell==6?115.:109.),huntSide>=0?1.:-1.};
        if(activity>0&&activityPhase>0&&activityPhase<1&&!carrying)
            return sampleActivity(activity,pet,activityPhase,dir);
        if(carrying&&expanded)return gait(step,pet,0);
        if(carrying)return {walk,126,dir,0,step.lift};
        if(p[Flip]>0&&p[Flip]<1){
            double u=min(p[Flip],1-p[Flip]);
            if(u<.012)return {12,106,dir};
            if(u<.065)return {21,117,dir};
            if(u<.27)return {u<.17?10:11,u<.17?114.:111.,pet==2?dir:-dir};
            return {23,116,-dir,dir*5*sin((p[Flip]-.5)*2*PI)};
        }
        if(p[Nap]>.06){
            if(p[Nap]<.32)return {21,117,dir};
            if(!pet&&p[Nap]>.72&&p[Belly]>.16)
                return p[Belly]>.66?Photo{48,116,-dir}:Photo{49,119,-dir};
            return {p[Nap]>.72?11:10,119-25*p[Cuddle],pet==2?dir:-dir};
        }
        if(p[Typing]>.14)return {p[Right]>p[Left]?8:9,101};
        if(p[Call]>.07)return {p[Call]>.26?14:0};
        if(p[Tap]>.09){
            if(!pet&&p[Tap]<.28)return {1};
            const bool wave=pet?p[Tap]>.64:(p[Raised]>=0||p[Both]>0);
            return {wave?3:2,107,pet&&p[Raised]<0?-1.:1.};
        }
        if(p[Bat]>.16){
            if(p[Bat]>.72)return {33,109,dir,dir*4};
            if(p[Bat]>.46)return {44,111,dir};
            return {32,107,dir};
        }
        if(p[Stretch]>.21)return {p[Stretch]>.52?20:21,122,dir};
        if(p[Duck]>.3)return {24,119,dir};
        if(p[Walk]>.10){
            if(p[Walk]<.30)return {12,105,dir};
            if(p[Walk]<.56)return {13,pet?106.:100.,dir,0,step.lift};
            if(expanded)return gait(step,pet,p[Run]);
            if(p[Run]<=.55)return {walk,126,dir,0,step.lift};
            constexpr double sizes[][4]={{123,128,139,129},{124,128,139,126},{127,131,142,132}};
            constexpr double heights[]={12,13,10};
            const double u=step.phase;
            double flight=heights[pet]*ease((u-.06)/.49)*(1-ease((u-.55)/.39));
            flight+=(pet?4:9)*ease((u-.46)/.08)*(1-ease((u-.54)/.21));
            double lead=pet==1?4*ease((u-.18)/.12)*(1-ease((u-.42)/.12)):0;
            return {16+step.index,sizes[pet][step.index],dir,dir*lead,mix(step.lift,flight,ease((p[Run]-.36)/.39))};
        }
        if(fabs(p[Watch])>.36||fabs(p[Look])>.112)
            return {12,105,fabs(p[Watch])>.36?(p[Watch]>0?1.:-1.):dir};
        constexpr double period[]={4.31,3.83,5.23}, speed[]={2.18,2.51,1.87};
        const double breath=.375*(1-cos(p[Time]*speed[pet]));
        return {fmod(p[Time],period[pet])<(pet==2?.17:.11)?1:0,107+breath,pet==1?-dir:dir};
    }
};

struct Turn {
    Heading heading;
    static void place(Photo& shot,int pet,double angle,bool holding){
        const int i=int(round(fabs(angle)));
        if(i>=7){
            const double facing=angle<0?-1.:1.;
            if(facing!=shot.facing){shot.facing=facing;shot.x=-shot.x;}
            return;
        }
        constexpr int frames[][7]={{36,61,37,38,60,59,58},{36,61,37,60,38,59,58}};
        const auto& fit=turns[pet][i];
        const double dir=angle<0?-1.:1.;
        double lead=fit.lead*dir;
        if(holding){
            const double forward=pet?5.:1.5,reach=138*126./320+forward;
            const double keyX=dir*reach*sin(i*PI/14);
            const double lip=dir*((fit.lip-160)*fit.size/320+forward*i/7);
            lead+=.24*(keyX-lip-lead)+.2*(reach*sin(angle*PI/14)-keyX);
        }
        shot={frames[pet!=0][i],fit.size,dir,lead,fit.rise};
    }
    void apply(Photo& shot,int pet,double t,bool enabled){
        const int f=shot.frame;
        if(!enabled||!((f>=4&&f<=7)||(f>=12&&f<=13)||(f>=16&&f<=19)||f>=50)){
            heading={};return;
        }
        const double angle=heading.follow(shot.facing,t);
        if(fabs(angle)==7 && heading.target!=angle)place(shot,pet,angle<0?-6.:6.,false);
        else place(shot,pet,angle,false);
    }
};

// Premultiplied BGRA in the Windows DIB's native byte order. Downsample
// each sheet once so small desktop pets retain whiskers and soft edges.
struct Sheet {
    std::vector<unsigned> level[3];
    std::vector<unsigned> rimLevel[3];
    int width0=0, height0=0;
    bool rimReady=false;

    static unsigned blend(unsigned a,unsigned b,unsigned t) {
        constexpr unsigned mask=0x00ff00ff;
        unsigned rb=((a&mask)*(256-t)+(b&mask)*t+0x00800080)>>8;
        unsigned ga=(((a>>8)&mask)*(256-t)+((b>>8)&mask)*t+0x00800080)>>8;
        return (rb&mask)|((ga&mask)<<8);
    }
    static void downsample(std::vector<unsigned> lvl[3], int w, int h) {
        for(int k=1;k<3;++k){
            auto& src=lvl[k-1];auto& dst=lvl[k];
            dst.resize(w*h/4);
            for(int y=0;y<h;y+=2)for(int x=0;x<w;x+=2){
                const unsigned* p=&src[y*w+x];
                dst[y/2*(w/2)+x/2]=blend(blend(p[0],p[1],128),blend(p[w],p[w+1],128),128);
            }
            w/=2;h/=2;
        }
    }
    void reduce(int w,int h) {
        width0=w;height0=h;
        downsample(level,w,h);
    }
    // Build optional 6px white sticker rim lazily once per sheet.
    void ensureRim() {
        if(rimReady||level[0].empty())return;
        const int w=width0,h=height0,R=6;
        std::vector<uint8_t> horiz(w*h,0),dil(w*h,0);
        const auto& src=level[0];
        for(int y=0;y<h;++y){
            const int row=y*w;
            for(int x=0;x<w;++x){
                uint8_t m=0;
                const int x0=max(0,x-R),x1=min(w-1,x+R);
                for(int ix=x0;ix<=x1;++ix){
                    uint8_t a=uint8_t(src[row+ix]>>24);
                    if(a>m)m=a;
                    if(m==255)break;
                }
                horiz[row+x]=m;
            }
        }
        for(int y=0;y<h;++y){
            const int y0=max(0,y-R),y1=min(h-1,y+R);
            for(int x=0;x<w;++x){
                uint8_t m=0;
                for(int iy=y0;iy<=y1;++iy){
                    uint8_t a=horiz[iy*w+x];
                    if(a>m)m=a;
                    if(m==255)break;
                }
                dil[y*w+x]=m;
            }
        }
        rimLevel[0].resize(w*h);
        for(int i=0;i<w*h;++i){
            unsigned fg=src[i];
            unsigned fa=fg>>24;
            unsigned ba=dil[i];
            if(!ba){rimLevel[0][i]=0;continue;}
            // Composite premultiplied fg over white rim (ba,ba,ba,ba)
            unsigned inv=255-fa;
            unsigned outA=fa+(ba*inv+127)/255;
            unsigned outR=((fg>>16)&255)+(ba*inv+127)/255;
            unsigned outG=((fg>>8)&255)+(ba*inv+127)/255;
            unsigned outB=(fg&255)+(ba*inv+127)/255;
            rimLevel[0][i]=(min(255u,outA)<<24)|(min(255u,outR)<<16)|(min(255u,outG)<<8)|min(255u,outB);
        }
        downsample(rimLevel,w,h);
        rimReady=true;
    }
    void draw(const Photo& shot,unsigned* dst,int n,double scale,bool outlined=false) {
        if(outlined)ensureRim();
        const auto& mip=outlined?rimLevel:level;
        const double width=shot.size*scale;
        const int k=width<=80?2:width<=160?1:0;
        // Dressed poses and the two extra sleep pictures are single cells.
        // Centre the optional rim padding without moving the pet's paw line.
        const int cols=width0==1280?4:1, pixelsPerCell=width0/cols;
        const int edge=pixelsPerCell>>k, cell=cols==1?0:shot.frame>=50?shot.frame-50:shot.frame%12;
        const int row=width0>>k;
        const unsigned* pixels=mip[k].data()+edge*((cell/cols)*row+cell%cols);
        const double cx=n*.5+shot.x*scale, foot=n*.5+(40-shot.lift)*scale;
        const double extent=width*(pixelsPerCell/320.);
        const double top=foot-302*width/320-(extent-width)*.5;
        const double step=edge/extent;
        for(int y=max(0,int(floor(top)));y<min(n,int(ceil(top+extent)));++y){
            const double sy=limit((y+.5-top)*step-.5,0,edge-1);
            const int y0=min(int(sy),edge-2);
            const unsigned ty=unsigned((sy-y0)*256);
            for(int x=max(0,int(floor(cx-extent*.5)));x<min(n,int(ceil(cx+extent*.5)));++x){
                const double dx=x+.5-cx;
                const double sx=limit((edge-1)*.5+shot.facing*dx*step,0,edge-1);
                const int x0=min(int(sx),edge-2);
                const unsigned tx=unsigned((sx-x0)*256);
                const unsigned* p=pixels+y0*row+x0;
                unsigned color=blend(blend(p[0],p[1],tx),blend(p[row],p[row+1],tx),ty);
                const double dy=(y+.5-n*.5)/scale-39.8;
                if(fabs(dy)<5.7&&shot.lift<32){
                    const double rx=dx/(.39*width),ry=dy/5.7;
                    const double fade=max(0.,1-rx*rx-ry*ry);
                    unsigned a=unsigned((255-(color>>24))*.22*fade*fade*(1-shot.lift/32));
                    color+=(a<<24)|((60*a/255)<<16)|((36*a/255)<<8)|(25*a/255);
                }
                dst[y*n+x]=color;
            }
        }
    }
};

struct Portraits {
    Sheet sheets[17];
    Wardrobe<Sheet> wardrobe[3];
    void draw(int pet,const Photo& shot,unsigned* dst,int n,double scale,bool outlined=false) {
        const int id=shot.frame>=50?14+pet:shot.frame<48?pet*4+shot.frame/12:12+shot.frame-48;
        wardrobe[pet].pose(sheets[id],shot.frame).draw(shot,dst,n,scale,outlined);
    }
#ifdef _WIN32
    bool load(HINSTANCE instance);
    bool setWardrobe(HINSTANCE instance,int pet,const WardrobeItems& items) {
        return pet>=0 && pet<3 && wardrobe[pet].set(pet,items,WardrobeImages(instance));
    }
#endif
};
}
