#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <vector>

extern "C" {
void* fetch_create(int mode,unsigned seed,const double* positions);
void fetch_step(void* state,double dt,double x,double y,double width,double height,double zoom,double* output);
void fetch_destroy(void* state);
}

namespace paws {
using std::min;
using std::max;
constexpr double PI=3.141592653589793, ratio[]={1.34,.94,.96}, sizes[]={.53,.38,.76};
constexpr double tempoFactors[]={1.6,2.0,1.0}; // 0=舒缓, 1=悠闲, 2=原速
constexpr double activityDurations[]={0,1.4,2.05,1.5,2.6,2.3,2.3}; // 1..6: lick,stretch,jump,belly,snack,petting
double limit(double x,double a,double b){return max(a,min(b,x));}
double ease(double x){x=limit(x,0,1);return x*x*(3-2*x);}
double pulse(double a,double r,double hold,double fall){return ease(a/r)*(1-ease((a-r-hold)/fall));}
double turn(double a,double b,double u){return a+std::remainder(b-a,2*PI)*u;}
double mix(double a,double b,double u){return a+(b-a)*u;}
struct Pt{
    double x=0,y=0;
    Pt operator+(Pt b)const{return {x+b.x,y+b.y};}
    Pt operator-(Pt b)const{return {x-b.x,y-b.y};}
    Pt operator*(double f)const{return {x*f,y*f};}
    double length()const{return hypot(x,y);}
};
struct Box{
    double l=0,t=0,r=0,b=0;
    double w()const{return r-l;}
    double h()const{return b-t;}
    Pt mid()const{return {(l+r)/2,(t+b)/2};}
    bool valid()const{return w()>0&&h()>0;}
    bool has(Pt p)const{return p.x>=l&&p.x<=r&&p.y>=t&&p.y<=b;}
    bool hits(Box o)const{return r>o.l&&l<o.r&&b>o.t&&t<o.b;}
    bool fits(Box o)const{return has({o.l,o.t})&&has({o.r,o.b});}
    Box plus(double v)const{return {l-v,t-v,r+v,b+v};}
    Pt clip(Pt p)const{return {limit(p.x,l,r),limit(p.y,t,b)};}
    Box around(Box o)const{return {min(l,o.l),min(t,o.t),max(r,o.r),max(b,o.b)};}
};
Box centered(Pt p,Pt half){return {p.x-half.x,p.y-half.y,p.x+half.x,p.y+half.y};}
struct Region{
    Box desk;
    Pt anchorPoint;
    std::vector<Box> blocks;
    bool clear(Box frame)const{
        if(!desk.fits(frame))return false;
        for(auto b:blocks)if(frame.hits(b))return false;
        return true;
    }
    Box choose(Pt size,Box prior)const{
        Box limits=desk.plus(-8);
        double w=size.x,h=size.y,cost=1e20;
        std::vector<double> xs={limits.l,limits.r-w,limit(anchorPoint.x-w/2,limits.l,limits.r-w)};
        std::vector<double> ys={limits.t,limits.b-h,limit(anchorPoint.y-h/2,limits.t,limits.b-h)};
        for(Box q:blocks)if(limits.hits(q)){
            xs.push_back(q.l-w);xs.push_back(q.r);
            ys.push_back(q.t-h);ys.push_back(q.b);
        }
        auto score=[&](Box f){return .55*(f.clip(anchorPoint)-anchorPoint).length()+.45*(f.mid()-anchorPoint).length()-(f.b<=anchorPoint.y?9:0);};
        Box best;
        for(double x:xs)for(double y:ys){
            Box f{x,y,x+w,y+h};
            if(limits.fits(f)&&clear(f)&&score(f)<cost){best=f;cost=score(f);}
        }
        if(prior.valid()&&limits.fits(prior)&&clear(prior)&&score(prior)<cost+42)return prior;
        return best;
    }
};
// Match the 21 pose values copied by the cross-platform fetch simulation.
enum Channel{Time,Walk,Stride,Nap,Tap,Flip,Call,Look,Yaw,Both,Stretch,Run,Typing,Left,Right,Raised,Belly,Cuddle,Bat,Duck,Watch};
using Pose=std::array<double,21>;
enum Scene{Follow,Writing,Tease,Play,Chase,Ball,Feather,Sleep,Fetch,Bubbles};
enum Role{Typist,Watcher,Snoozer};
struct Actor{
    Pt pos,seat;
    Pose pose{};
    Role role=Typist;
    double seed=0,lag=0,face=1,doze=0,spark=-100;
    int activity=0;
    double activityStart=-100, activityDuration=0;
    bool placed=false;

    double activityPhase(double t) const {
        if(!activity||activityDuration<=0)return 0;
        double u=(t-activityStart)/activityDuration;
        return (u>0&&u<1)?u:0;
    }
};
struct Animation{
    Actor a[3];
    Box desk,spot,oldSpot;
    Pt pointer,keyboardOrigin,group,toy;
    Scene scene=Follow;
    int mode=0;       // Legacy 0..3 (kept for FetchSession & fetch_check.cpp)
    int rosterMask=7; // Bitmask: bit 0=小白, bit 1=66, bit 2=饭团 (any non-empty subset 1..7)
    int corner=0;     // 0=follow cursor, 1=bottom-left, 2=bottom-right
    int size=0;       // 0=medium, 1=mini, 2=large
    int tempo=0;      // 0=calm(1.6), 1=slow(2.0), 2=original(1.0)
    int voice=0,lead=-1,captain=0,route=1;
    double thinkAt=-100;
    double zoom=.53,dpi=1,lastMove=0,start=0,lastKey=-100,keyTime[2]={-100,-100},firstKey=-100,callDuration=.82;
    double tap=-100,flip=-100,greet=-100,lastCatch=-100,side=1,glide=-100,show=-100,next=3;
    double alpha=1,toyAlpha=0,toyAngle=0,returning=-100,initial=0,jumpAt=-100,sign=1;
    Pt jumpFrom, jumpTo, held;
    bool jumping=false;
    bool caught=false,second=false,both=false,keyboard=false,allowSpin=true,focusCalm=false;
    // BubblePlay state
    Pt bubbleAnchor{}, bubbleAim{}, bubbleBurst{};
    bool bubbleHasAnchor=false, bubbleHasAim=false, bubblePopped=false, bubbleJustPopped=false;
    double bubbleBorn=-100, bubblePopTime=-100;
    int bubbleSeat=0, bubbleVolley=0;
    unsigned rng=12345;

    double random(){rng^=rng<<13;rng^=rng>>17;rng^=rng<<5;return rng/4294967296.;}
    int choose(int n){return n>0?int(n*random()):0;}

    int effectiveMask()const{
        if(mode>=1&&mode<=3)return 1<<(mode-1);
        return (rosterMask&7)?(rosterMask&7):7;
    }
    void setRosterMask(int m){
        m&=7; if(!m)m=1;
        rosterMask=m;
        if(m==1)mode=1;
        else if(m==2)mode=2;
        else if(m==4)mode=3;
        else mode=0;
        if(!active(captain))captain=first();
        if(!active(voice))voice=first();
    }
    bool active(int i)const{return (effectiveMask()&(1<<i))!=0;}
    int activeCount()const{int m=effectiveMask();return (m&1)+((m>>1)&1)+((m>>2)&1);}
    bool single()const{return activeCount()==1;}
    int first()const{int m=effectiveMask();for(int i=0;i<3;++i)if(m&(1<<i))return i;return 0;}
    int nextActive(int cur)const{
        for(int k=1;k<=3;++k){int j=(cur+k)%3;if(active(j))return j;}
        return first();
    }
    std::vector<int> activeList()const{
        std::vector<int> out;
        for(int i=0;i<3;++i)if(active(i))out.push_back(i);
        return out;
    }

    void triggerActivity(int act,double t,int targetPet=-1){
        if(act<1||act>6)return;
        double dur=activityDurations[act]*(tempo==1?1.15:tempo==2?.88:1.0);
        for(int i=0;i<3;++i){
            if(!active(i))continue;
            if(targetPet>=0&&targetPet!=i)continue;
            a[i].activity=act;
            a[i].activityStart=t+(targetPet<0?i*.06:0.);
            a[i].activityDuration=dur;
            if(act==5||act==6)a[i].spark=t;
        }
        lastMove=t;
    }

    void setScene(Scene s,double t){
        if(scene==Writing||s==Follow)returning=t;
        scene=s;start=t;lastMove=t;next=t+2.6+2.1*random();caught=jumping=false;lastCatch=-100;
        auto list=activeList();
        if(!list.empty()){
            if(list.size()==1)captain=list[0];
            else{
                int cand=list[choose(int(list.size()))];
                if(cand==captain)cand=nextActive(captain);
                captain=cand;
            }
        }
        route=choose(2)?1:-1;
        toyAlpha=0;alpha=1;tap=flip=greet=-100;
        if(s==Bubbles){
            bubbleHasAnchor=false;bubbleHasAim=false;bubblePopped=false;bubbleJustPopped=false;
            bubbleBorn=t;bubblePopTime=-100;bubbleSeat=0;bubbleVolley=0;
        }
        if(s==Writing){cast();initial=0;firstKey=t;}
    }
    void reset(double t){
        setScene(Follow,t);voice=first();
        for(auto& b:a)b=Actor{};
        lastKey=firstKey=keyTime[0]=keyTime[1]=-100;
    }
    void cast(){
        spot=oldSpot={};glide=show=-100;keyboardOrigin=pointer;
        auto list=activeList();
        int n=int(list.size());
        if(n==1)lead=list[0];
        else{
            if(lead<0||!active(lead))lead=list[choose(n)];
            else lead=nextActive(lead);
        }
        std::vector<int> order;
        order.push_back(lead);
        for(int id:list)if(id!=lead)order.push_back(id);
        if(n==3&&choose(2))std::swap(order[1],order[2]);
        int v=choose(100);
        a[lead].role=Typist;
        if(n>=2)a[order[1]].role=v<60?Watcher:v<72?Snoozer:Typist;
        if(n>=3)a[order[2]].role=v<42?Snoozer:v<60?Watcher:v<72?Snoozer:v<86?Watcher:v<95?Snoozer:Typist;
        for(int j=n-1;j>0;--j)std::swap(order[j],order[choose(j+1)]);
        int k=0;while(k<n&&order[k]!=lead)k++;
        Box bounds;double x=0;
        for(int j=0;j<n;j++){
            int i=order[j];Actor& b=a[i];
            b.seed=random();b.lag=i==lead?0:.055+random()*.11;b.face=k>j?1:-1;
            b.doze=choose(2)?10+random()*15:1e9;
            double f=zoom*ratio[i],half=f*(b.role==Typist?38:i?52:61);
            x+=half;
            b.seat={x,-40*f-(i==lead?0:zoom*(9+random()*38))};
            Box shape=centered(b.seat,{73*f,73*f});bounds=j?bounds.around(shape):shape;
            x+=half+(3+5*random())*dpi;
        }
        for(int i=0;i<3;i++)a[i].seat=a[i].seat-Pt{bounds.l-3,bounds.t-3};
        group={ceil(bounds.w())+6,ceil(bounds.h())+6};
    }
    double level(double t)const{
        return mix(initial,1,ease((t-firstKey)/.23))*(1-ease((t-lastKey-1.26)/.54));
    }
    void hit(double t){
        if(scene!=Writing)setScene(Writing,t);
        if(t-lastKey>1.26&&t!=start){initial=level(t);firstKey=t;}
        lastMove=lastKey=t;
        if(t-max(keyTime[0],keyTime[1])>.077){second=!second;keyTime[second]=t;}
    }
    Box current(double t)const{
        if(!oldSpot.valid()||t-glide>=.23)return spot;
        Pt p=oldSpot.mid()+(spot.mid()-oldSpot.mid())*ease((t-glide)/.23);
        return centered(p,group*.5);
    }
    void park(const Region& region,double t){
        Box prior=current(t),target=region.choose(group,spot);
        if(prior.valid()&&target.valid()&&(prior.mid()-target.mid()).length()<280*dpi&&region.clear(prior.around(target))){
            if((target.mid()-spot.mid()).length()>.1){glide=t;oldSpot=prior;}
        }else{
            oldSpot={};show=t;
        }
        spot=target;
    }
    void input(double t,bool moved,int click,bool wheel,bool down){
        if(scene==Writing||scene==Fetch)return;
        if(moved||click||wheel||down){
            if(scene!=Follow&&scene!=Tease&&scene!=Bubbles&&t-start>.24)setScene(Follow,t);
            lastMove=t;next=t+2.6+random()*2.1;
            if(caught&&(click||(pointer-held).length()>max(8.,19*zoom))){
                caught=jumping=false;captain=nextActive(captain);
            }
        }
        if(click){tap=t;both=click>1;}
        // Allow the trailing pet's 170 ms stagger and the full roll.
        if(wheel&&allowSpin&&t-flip>(single()?.85:.95))flip=t;
    }
    void advance(double t,double dt,bool down,Box panel={}){
        bubbleJustPopped=false;
        // Clear finished activities
        for(int i=0;i<3;++i){
            if(a[i].activity&&(t-a[i].activityStart)>=a[i].activityDuration)a[i].activity=0;
        }
        // Keep the desktop preview next to the control panel while it is in use.
        // Explicit toys keep their own pointer targets.
        const bool besidePanel=panel.valid()&&scene!=Tease&&scene!=Bubbles&&scene!=Fetch;
        if(besidePanel){
            if(scene!=Follow)setScene(Follow,t);
            next=max(next,t+2.6);
        }
        // Autonomous play bouts only when following cursor, >=2 pets, and NOT in calm focus mode
        if(scene==Follow&&corner==0&&!single()&&!focusCalm&&t>=next){
            auto s=random();setScene(s<.5?Play:s<.73?Chase:s<.89?Ball:Feather,t);
        }
        double tempoScale=1.0/tempoFactors[limit(tempo,0,2)==0?0:(tempo==1?1:2)]; // calm slower, original faster
        constexpr double stroll=.755, playRate=.835;
        double effectivePlay=playRate*(0.85+0.25*tempoScale);
        if(scene>=Play&&scene<Sleep&&(t-start)*effectivePlay>(scene==Play?5.2:8.0)){
            if(t-lastMove>=12||random()<.37)setScene(Sleep,t);
            else {double prev=lastMove;setScene(scene==Play?Scene(Chase+choose(3)):Play,t);lastMove=prev;}
        }
        bool gameScene=scene>=Play&&scene<Sleep;
        double age=(t-start)*(gameScene?effectivePlay:1.),idle=t-lastMove;
        Box safe=desk.plus(-6*dpi);
        double width=14*dpi;
        for(int i=0;i<3;++i)if(active(i))width+=118*zoom*ratio[i]+dpi;
        Pt anchor=safe.clip(pointer);
        if(corner==1){
            anchor={safe.l+10*dpi, safe.b-22*dpi};
            side=1;
        }else if(corner==2){
            anchor={safe.r-10*dpi, safe.b-22*dpi};
            side=-1;
        }else{
            if(anchor.x+width>safe.r)side=-1;
            else if(anchor.x-width<safe.l||anchor.x+width+70*dpi<safe.r)side=1;
        }
        double base=corner
            ? (safe.b-14*zoom*ratio[first()])
            : limit(anchor.y+81*zoom*ratio[first()],safe.t+128*zoom*ratio[first()],safe.b-17*zoom*ratio[first()]);
        if(besidePanel){
            double biggest=0;
            for(int i=0;i<3;++i)if(active(i))biggest=max(biggest,zoom*ratio[i]);
            const double radius=ceil(100*biggest)+2*dpi;
            const Pt size{width+14*dpi+radius,2*radius};
            const Box cornerArea{side>0?safe.l:safe.r-size.x,safe.b-size.y,
                                 side>0?safe.l+size.x:safe.r,safe.b};
            if(!corner||cornerArea.hits(panel)){
                Region open{desk,{panel.mid().x,panel.b},{panel.plus(3*dpi)}};
                const Box shelf=open.choose(size,{});
                if(!shelf.valid()){
                    alpha=toyAlpha=0;
                    return;
                }
                side=1;
                anchor.x=shelf.l+radius*.5;
                base=shelf.mid().y+40*biggest;
            }
        }
        double spacing=14*dpi;
        double game=age*.93;
        bool manual=scene==Tease||scene==Bubbles;
        bool race=scene>=Chase&&scene<=Feather;
        auto routePoint=[&](double sec){
            return Pt{safe.mid().x+route*(safe.w()*.5-86*zoom)*sin(sec*1.83),
                      safe.mid().y+(safe.h()*.5-105*zoom)*sin(sec*2.93+.62*route)};
        };
        toyAlpha=0;alpha=1;
        Pt marks[3]{};
        double load=0,bat=0,land=0;
        if(manual){
            Pt manualTarget=pointer;
            bool bubbleMoving=true;
            if(scene==Bubbles){
                if(!bubbleHasAnchor||(pointer-bubbleAnchor).length()>max(16.,38*zoom)){
                    bubbleAnchor=pointer;bubbleHasAnchor=true;bubbleVolley=0;
                }
                if(bubblePopped&&(t-bubblePopTime)>=.55&&bubbleVolley<3){
                    bubbleSeat=(bubbleSeat+1)%3;
                    bubbleBorn=t;bubblePopped=false;
                    caught=jumping=false;
                    captain=nextActive(captain);
                }
                double bAge=max(0.,t-bubbleBorn);
                bubbleMoving=!bubblePopped;
                double breeze=11.*sin(2.1*bAge);
                double drift=65.*(1-exp(-bAge*4.5));
                constexpr double seatX[]={59.,-94.,116.};
                Pt ideal={pointer.x+(seatX[bubbleSeat]+breeze)*zoom,
                          pointer.y-(20.+drift+15.*bubbleSeat)*zoom};
                ideal=safe.plus(-max(76*zoom,66*zoom)).clip(ideal);
                if(!bubbleHasAim){bubbleAim=ideal;bubbleHasAim=true;}
                else if(bubbleMoving){
                    double blend=1-exp(-min(.09,dt)*11.);
                    bubbleAim=bubbleAim+(ideal-bubbleAim)*blend;
                }
                manualTarget=bubbleAim;
            }
            double f=ratio[captain]*zoom;
            if(!jumping){
                if(age<dt*1.5||fabs(manualTarget.x-a[captain].pos.x)>135*f)sign=manualTarget.x>a[captain].pos.x?1:-1;
                if(manualTarget.x<safe.l+145*f)sign=-1;
                if(manualTarget.x>safe.r-145*f)sign=1;
            }
            double flick=sin(PI*limit((t-tap)/.32,0,1));
            Pt aim=scene==Bubbles
                ? manualTarget
                : safe.plus(-max(84*zoom,70*f)).clip(manualTarget+Pt{10*dpi,13*dpi-21*flick*zoom});
            Pt delta=aim-toy;
            if(age<dt*1.5||!a[captain].placed||scene==Bubbles)toy=aim;
            else toy=toy+delta*(1-exp(-dt*36));
            double yaw=delta.length()>3*dpi?atan2(delta.y,delta.x):(sign>0?PI:0)+.18*sin(4*t)+.47*flick;
            toyAngle=turn(toyAngle,yaw,1-exp(-dt*10));
            Pt target=safe.plus(-56*f).clip(toy-Pt{sign*52*f,12*f});
            Pt approach=safe.plus(-56*f).clip(target-Pt{sign*95*zoom,-29*zoom});
            bool ready=(approach-a[captain].pos).length()<max(30*dpi,60*zoom);
            if(!caught&&!jumping&&ready&&age>.19&&(scene==Bubbles?bubbleMoving:(idle>.13||t-tap<.12))){
                jumpAt=t;jumpFrom=a[captain].pos;jumpTo=target;jumping=true;
            }
            marks[captain]=caught?target:approach;
            if(jumping){
                double windup=captain==0?.18:captain==1?.21:.27;
                double u=(t-jumpAt-windup)/(captain==0?.31:.36),v=limit(u,0,1);
                load=ease((t-jumpAt)/windup)*(1-ease(v/.31));
                bat=pulse(u-.21,.44,.31,.46);land=pulse(u-.93,.17,0,.40);
                Pt q=jumpFrom+(jumpTo-jumpFrom)*ease(v/.86);
                q.y+=6*f*(load+land)-4*v*(1-v)*zoom*(captain==0?31:captain==1?53:44);
                marks[captain]=q;
                if(!caught&&u>=.86&&u<1.18&&(q+Pt{sign*52*f,12*f}-toy).length()<max(17*dpi,44*zoom)){
                    caught=true;lastCatch=t;held=pointer;a[captain].spark=t;
                    if(scene==Bubbles&&!bubblePopped){
                        bubblePopped=true;bubblePopTime=t;bubbleBurst=toy;
                        bubbleVolley++;bubbleJustPopped=true;
                    }
                }
                if(u>=1.5)jumping=false;
            }
            auto list=activeList();
            int rankIdx=0;
            for(int id:list){
                if(id==captain)continue;
                rankIdx++;
                double best=-1e9,r=(id?202:220)*zoom;
                Pt prev=a[id].pos-toy;
                for(int n=0;n<16;n++){
                    double ang=n*PI/8;
                    Pt ideal=toy+Pt{cos(ang),sin(ang)}*r;
                    Pt q=safe.plus(-56*zoom*ratio[id]).clip(ideal);
                    double gap=min(150*zoom,min((q-toy).length(),(q-marks[captain]).length()));
                    if(rankIdx==2){
                        int other=list[0]!=captain&&list[0]!=id?list[0]:(list[1]!=captain&&list[1]!=id?list[1]:list[2]);
                        gap=min(gap,(q-marks[other]).length());
                    }
                    double score=gap+27*zoom*cos(ang-atan2(prev.y,prev.x))-.23*(q-ideal).length();
                    if(score>best){best=score;marks[id]=q;}
                }
            }
            if(scene==Bubbles){
                bool expired=bubblePopped&&(t-bubblePopTime)>=.55;
                if(bubblePopped)toy=bubbleBurst;
                toyAlpha=expired?0:1.;
            }else{
                toyAlpha=ease(age/.16)*(1-.56*pulse(t-lastCatch,.11,.22,.31));
            }
        }else if(race){
            toy=routePoint(game);toyAngle=scene==Ball?12*age:atan2(cos(2.93*game+.62*route),route*cos(1.83*game));
            if(scene==Ball)toy.y-=abs(sin(6*age))*48*zoom;
            if(scene!=Chase)toyAlpha=pulse(age,.4,6.7,.7);
        }
        Box parked=current(t);
        if(scene==Writing)alpha=spot.valid()?ease((t-show)/.22):0;
        auto activeIds=activeList();
        for(int i=0;i<3;i++)if(active(i)){
            Actor& b=a[i];Pose& p=b.pose;Pose q{};
            double f=zoom*ratio[i],time=t+i*.93;
            int rank=0;
            if(!single()){
                for(size_t idx=0;idx<activeIds.size();++idx){
                    if(activeIds[idx]==i){
                        // rank 0 = captain
                        int capIdx=0;
                        for(size_t c=0;c<activeIds.size();++c)if(activeIds[c]==captain)capIdx=int(c);
                        rank=(int(idx)+int(activeIds.size())-capIdx)%int(activeIds.size());
                        break;
                    }
                }
            }
            spacing+=59*f;
            Pt dst={anchor.x+side*spacing,base-40*f};spacing+=59*f+dpi;
            double desired=-side*(.85+.11*sin(1.46*time)),rate=1/(.062+.025*i),jump=0;
            bool steer=true;
            if(scene==Writing){
                if(!spot.valid())continue;
                dst=Pt{parked.l,parked.t}+b.seat;steer=false;
                double v=t-b.lag,interest=keyboard?level(v):0;
                auto paw=[&](double stamp){
                    double u=v-stamp;
                    return ease(u/.086)-1.17*ease((u-.09)/.071)+.17*ease((u-.161)/.085);
                };
                if(b.role==Typist){
                    q[Typing]=interest;q[Left]=paw(keyTime[b.seed<.5]);q[Right]=paw(keyTime[b.seed>=.5]);
                    desired=.18*sin(time*1.6)*(1-interest);q[Look]=.06*sin(2.4*time);
                }else{
                    double rest=b.role==Watcher?age-b.doze:age,peek=ease((sin(time*1.32+b.seed*6)-.24)/.76);
                    q[Nap]=ease((rest-.2*b.seed)/.75);
                    q[Watch]=b.face*mix(.48+.25*interest+.21*peek,-.4,q[Nap]);
                    q[Look]=b.face*mix(.14*cos(time)-.14*peek,-.08,q[Nap]);
                    q[Duck]=(.12+.16*peek)*(1-q[Nap]);
                    desired=b.face*(.72+.25*b.seed+.16*q[Nap]);
                }
            }else if(scene==Sleep){
                double close=ease((age-2.7)/1.15),hug=ease((age-1.91)/.88);
                double x=i?245+(i==1?-1:1)*(47-12*hug):86+113*close;
                dst={anchor.x+side*(14*dpi+zoom*x),base-40*f-(i?0:21*zoom*close)};
                desired=side*(i?(i==1?PI/2:-PI/2):mix(.92,-1.2,ease((age-3.37)/.81)));
                steer=false;q[Stretch]=i?0:.78*pulse(age-1,.34,.38,.43);
                q[Nap]=ease((age-(i?1.16:3.82))/.68);q[Belly]=i?0:ease((age-4.52)/.87);q[Cuddle]=i?hug:0;
            }else if(scene==Play){
                int other=rank==0?nextActive(captain):captain;
                double facing=side*(other>i?1:-1);
                desired=facing*(rank==2?.82:1.25);
                steer=false;double beat=fmod(age,2.25);
                if(rank==2){
                    q[Watch]=facing*.72;q[Look]=.19*sin(age*3.1);q[Stretch]=pulse(age-2,.53,.34,.56);
                }else{
                    double x=rank?1:-1,span=(rank==0?ratio[captain]:ratio[nextActive(captain)])*49;
                    dst.x=anchor.x+side*(14*dpi+zoom*(191+span*x));
                    double strike=pulse(beat-.42-rank*.86,.23,.09,.34);
                    q[Bat]=strike;q[Duck]=pulse(beat-.61-(1-rank)*.86,.21,.13,.35);
                    dst.x+=facing*f*(15*strike-13*q[Duck]);jump=12*strike*f;
                }
            }else if(manual){
                dst=marks[i];
                double facing=rank?(toy.x-dst.x)/hypot(43*zoom,toy.x-dst.x):sign;
                desired=facing*1.37;rate=rank?(6.9-rank*.9)*effectivePlay:9.8;
                steer=(dst-b.pos).length()>50*f;
                q[Watch]=facing*(rank?.76:.3);
                q[Look]=facing*(.1+.08*sin(time*4));
                if(!rank){
                    q[Stretch]=.56*load+.28*land;q[Duck]=.26*load+.30*land;
                    q[Bat]=max(bat,.75*pulse(t-lastCatch,.09,.11,.28));
                }else q[Bat]=.46*pulse(t-tap,.14,0,.17);
            }else if(race){
                double lag=.09+rank*.21;
                double leap=pulse(fmod(age+rank*.31,1.58)-.62,.23,.02,.25);
                dst=routePoint(game-lag*(1-.92*leap));rate=14;
                jump=zoom*leap*(scene==Ball?48:29);
                if(scene!=Chase)q[Bat]=leap;
            }else{
                double lag=single()?0:i*.085,h=t-tap-lag;
                q[Tap]=ease(h/.09)*(down?1:1-ease((h-.16)/.28));q[Both]=both;
                q[Flip]=allowSpin?ease((t-flip-lag)/.75):0;
                q[Call]=i==voice?pulse(t-greet,.09,callDuration-.27,.18):0;
                q[Look]=idle>1&&idle<3.6?.13*sin((idle-1)*2.42):0;
                if(single()||corner!=0||focusCalm||besidePanel){
                    double napDelay=focusCalm?3.2:5.5;
                    q[Nap]=ease((idle-napDelay)/.72);q[Belly]=i?0:ease((idle-napDelay-.8)/.88);
                    q[Stretch]=pulse(idle-napDelay+1.68,.43,.4,.43);
                }
                desired*=1-.8*q[Tap];
                rate*=.37+.63*ease((t-returning)/.42);
            }
            if(scene==Follow)q[Look]+=.36*pulse(t-thinkAt,.22,.7,.3);
            dst.y-=jump;
            if(scene!=Writing)dst=safe.plus(-56*f).clip(dst);
            Pt delta=dst-b.pos;double distance=delta.length();
            bool snap=!b.placed||scene==Writing||(manual&&!rank&&jumping)||
                      (besidePanel&&panel.plus(ceil(100*f)).has(b.pos));
            if(!b.placed)p[Yaw]=desired;
            double catchUp=ease((distance/dpi-320)/680);
            double followPace=mix(stroll,1.22,catchUp);
            double pace=scene==Follow?followPace:gameScene?effectivePlay:1.;
            double k=1-exp(-dt*rate*pace*(1-.9*p[Nap]));
            b.pos=snap||distance<.56?dst:b.pos+delta*k;b.placed=true;
            double walk=snap?0:ease((distance/dpi-1)/8)*(1-q[Tap])*(1-q[Nap]);
            q[Walk]=walk;q[Run]=walk*ease((distance/dpi*(scene==Follow?pace:1.)-12)/82);
            if(steer&&distance>3*dpi)desired=turn(desired,atan2(delta.x,delta.y),walk);
            if(q[Tap]>0)q[Raised]=p[Raised]?p[Raised]:(sin(p[Yaw])>0?-1:1);
            if((!manual&&q[Bat]>.72&&p[Bat]<=.72)||(q[Tap]>.78&&p[Tap]<=.78))b.spark=t;
            double turnRate=scene==Writing?10:mix(8.4,manual?15.:12.4,walk);
            q[Yaw]=turn(p[Yaw],desired,1-exp(-dt*turnRate));
            double cadence=scene==Follow?mix(stroll,.94,catchUp):effectivePlay;
            q[Stride]=fmod(p[Stride]+dt*cadence*(i?15:13)*(.8+.78*p[Run]),2*PI);q[Time]=fmod(time,200*PI);
            for(int ch:{Walk,Run,Nap,Belly,Cuddle,Typing,Duck,Watch,Stretch,Look}){
                double response=ch==Typing?19:14;
                if((ch==Walk||ch==Run)&&scene!=Writing&&!manual)response=q[ch]<p[ch]?11.:13.;
                double w=1-exp(-dt*response);
                q[ch]=mix(p[ch],q[ch],w);
                if(fabs(q[ch])<.002)q[ch]=0;
            }
            p=q;
        }
    }
};

// Walking cells share their foot line, but the nose moves in each phase.
// The carrying animation and the ball must pick the same photograph.
// Registration values match the three sets of original drawings in PhotoMotion.swift.
struct GaitKey { double size,lead,rise; };
inline constexpr GaitKey walks[3][8]={
    {{125,-0.2,0.6},{124,0.1,0},{125,0.8,0},{125,0,0},{128,-0.8,1.4},{124,0.1,0},{124,1.2,0.3},{128,-1.2,0}},
    {{126,0,0},{126,0,1.3},{126,0,0},{126,0,1.3},{126,0,0},{126,0,1.3},{126,0,0},{126,0,1.3}},
    {{125,-0.6,0.8},{128,-1.0,0},{125,-0.3,0},{127,-0.2,0.1},{128,1.3,0.3},{126,-0.4,0.6},{126,-0.7,0},{125,0.4,1.1}}
};
inline constexpr GaitKey runs[3][8]={
    {{121,1.7,1.3},{116,3.9,0},{126,-0.2,0},{138,-0.8,0},{141,-0.9,5.6},{124,3,0.9},{129,-1,2.8},{116,3.8,0}},
    {{124,0,0},{122,0,1.8},{128,4,0},{134,5.8,1.7},{139,0,2.3},{136,-1.7,4.6},{126,0,1.7},{130,-1.2,4.4}},
    {{128,-0.2,0},{125,1.3,0.1},{129,0.1,0},{138,-1.8,2.2},{144,0.5,2.6},{140,0.7,3},{132,-1.8,0.7},{134,-1.2,3.2}}
};
struct TurnKey { double size,lip,y,lead,rise; };
inline constexpr TurnKey turns[3][7]={
    {{110,173,-9,-1.0,0},{99,188,-11,0.3,0},{106,228,-9.5,1.4,0},{104,271,-12,2.6,0},{99,276,-13,2.6,0},{108,291,-14,2.3,0},{126,294,-9,0,0}},
    {{106,174,-5.4,-2.8,0},{105,210,-5.6,0,0},{105,238,-6.1,0,0},{104,265,-6.2,0,0},{102,282,-5.3,1.5,0},{114,298,-1.6,0,1.8},{115,298,2.4,-1.5,0}},
    {{109,171,-10,-1,0},{105,194,-11.5,0.8,0},{105,230,-10.5,1,0},{99,254,-11.5,2.5,0},{104,280,-10,2.6,0},{100,295,-8,3.1,0},{123,296,0,1.6,0.5}}
};
struct AnimationRate {
    double rate=60, ceiling=60, fastUntil=0, nextPaint=0, nextCheck=0, sampleStart=0, limitUntil=0;
    int samples=0;
    void tick(double t,bool fast,bool resting,bool asleep,bool highFrameRate){
        if(fast)fastUntil=t+.35;
        if(rate>60)++samples;
        if(rate>60 && t-sampleStart>=.75){
            if(samples/(t-sampleStart)<min(80.,rate*.75))limitUntil=t+4;
            sampleStart=t; samples=0;
        }
        const bool boost=highFrameRate && t<fastUntil && t>=limitUntil;
        rate=min(ceiling,asleep?12.:resting?30.:boost?120.:60.);
        if(rate<=60){sampleStart=t;samples=0;}
    }
    bool paint(double t){
        if(rate>60 && t+.0005<nextPaint)return false;
        nextPaint=(rate>60 && fabs(t-nextPaint)<1./60 ? nextPaint:t)+1./60;
        return true;
    }
};
struct Heading {
    double angle=0,target=0,updated=0;
    double follow(double side,double t){
        if(!target)angle=7*side;
        const double delta=max(0.,t-updated)*14/.198;
        angle+=limit(target-angle,-delta,delta);
        target=side*7;updated=t;
        return angle;
    }
};
struct Step {
    int index;
    double phase,side,lift;
    Step(int pet,const Pose& p) {
        const double cycle=p[Stride]/(2*PI);
        phase=cycle-floor(cycle);
        index=min(3,int(phase*4));
        side=sin(p[Yaw])>0?1:-1;
        const double h=sin(p[Stride]);
        lift=h*h*(pet?2.2:1.5);
    }
    Pt expandedMouth(int pet,double angle) const {
        constexpr double walkY[]={-7.7,6.640625,4.84};
        const double rank=min(7.,fabs(angle));
        const int lo=min(6,int(rank));
        const double end=lo==6?walkY[pet]-lift:turns[pet][lo+1].y;
        return {(138*126./320+(pet?5:1.5))*sin(angle*PI/14),
                mix(turns[pet][lo].y,end,rank-lo)};
    }
    Pt mouth(int pet) const {
        constexpr int snout[][4]={{173,168,178,169},{202,195,199,195},{201,198,200,201}};
        constexpr double below[]={3.5,7,5};
        return {side*(138*126./320+(pet?5:1.5)),40-lift-(302-snout[pet][index])*126./320+below[pet]};
    }
};

// Fetch coordinates have their origin at the bottom left of the work area.
struct FetchSession{
    void* state=nullptr;
    double ballScale=1,height=0;
    Heading carry;
    int holder=-1;
    FetchSession()=default;
    FetchSession(const FetchSession&)=delete;
    FetchSession& operator=(const FetchSession&)=delete;
    ~FetchSession(){clear();}
    void clear(){
        if(state)fetch_destroy(state);
        state=nullptr;holder=-1;carry={};
    }
    void step(Animation& anim,double t,double dt,bool expanded=false){
        const Box desk=anim.desk;
        if(!state){
            if(!anim.a[anim.first()].placed)anim.advance(t,dt,false);
            double xy[6];
            for(int i=0;i<3;i++){
                Pt p=desk.clip(anim.a[i].pos);
                xy[2*i]=p.x-desk.l;xy[2*i+1]=desk.b-p.y;
            }
            anim.random();
            int fetchMode=anim.single()?(anim.first()+1):0;
            state=fetch_create(fetchMode,anim.rng,xy);
            if(!state){anim.setScene(Follow,t);return;}
        }
        double out[80]{};
        fetch_step(state,dt,anim.pointer.x-desk.l,desk.b-anim.pointer.y,desk.w(),desk.h(),anim.zoom,out);
        for(int i=0;i<3;i++)if(anim.active(i)){
            Actor& pet=anim.a[i];
            const double* row=out+23*i;
            pet.pos={desk.l+row[0],desk.b-row[1]};
            std::copy_n(row+2,pet.pose.size(),pet.pose.begin());
            pet.placed=true;
            if(out[75]==i)pet.spark=t;
        }
        anim.toy={desk.l+out[69],desk.b-out[70]};
        ballScale=out[71];anim.toyAngle=-out[72];height=out[73];
        if(!expanded || holder!=int(out[74]))carry={};
        holder=int(out[74]);
        if(holder>=0&&holder<3&&anim.active(holder)){
            const double bite=limit((1-ballScale)/.24,0,1);
            if(holder)ballScale*=1-.15*bite;
            const Step stride(holder,anim.a[holder].pose);
            const Pt mouth=expanded?stride.expandedMouth(holder,carry.follow(stride.side,t)):stride.mouth(holder);
            anim.toy=desk.plus(-17*anim.zoom*ballScale).clip(anim.toy+mouth*(anim.zoom*ratio[holder]*bite));
        }else if(holder>=0&&!anim.active(holder)){
            holder=-1;
        }
        anim.toyAlpha=out[78];
    }
};
}
