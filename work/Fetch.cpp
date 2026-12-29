// Shared Apple/Windows simulation. World space is the active work area, Y up.
// The host passes positions and time deltas only. A flick needs no mouse button.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <deque>
#include <vector>

namespace fetch {
using std::min; using std::max;
constexpr double PI=3.141592653589793, defaultRatio[]={1.34,.94,.96};
double clip(double v,double lo,double hi){return std::clamp(v,lo,hi);}
double ease(double u){u=clip(u,0,1);return u*u*(3-2*u);}
double pulse(double t,double d){return ease(t/(.35*d))*(1-ease((t/d-.44)/.56));}
struct P {
    double x=0,y=0;
    P operator+(P b)const{return {x+b.x,y+b.y};}
    P operator-(P b)const{return {x-b.x,y-b.y};}
    P operator*(double k)const{return {x*k,y*k};}
    double length()const{return std::hypot(x,y);}
};
P blend(P a,P b,double u){return a+(b-a)*u;}
double face(P v){return atan2(v.x,-v.y);}
enum Phase {Ready,Loose,Carrying,Delivering};
struct Pet {
    P pos,vel,perch;
    double yaw=0,stride=0,bat=-100,lunge=-100,side=1;
    std::array<double,21> pose{};
};
struct Sample {double t;P p;};

struct Game {
    const int count;
    std::vector<Pet> pets;
    std::vector<double> ratio;
    std::vector<P> goals;
    std::vector<unsigned char> chasing, rivals;
    int mode,lead,mask=0,event=-1;
    uint32_t rng;
    double time=0,began=0,thrown=-100,lastKick=-100,spin=0,height=0,rise=0,quiet=0,grabYaw=0;
    double w=0,h=0,z=0,pace=1;
    bool armed=false,stolen=false,first=true;
    P ball,velocity,hand,cursor,startReturn;
    Phase phase=Ready;
    std::deque<Sample> trail;

    Game(int m,unsigned seed,const double* xy,int size=3,const double* scales=defaultRatio)
        :count(size),pets(size),ratio(scales,scales+size),goals(size),chasing(size),rivals(size),
         mode(m),lead(m?m-1:0),rng(seed?seed:89717){
        for(int i=0;i<4;i++)next();
        for(int i=0;i<count;i++)pets[i].pos={xy[i*2],xy[i*2+1]};
    }
    bool active(int i)const{return !mode||lead==i;}
    double next(){rng^=rng<<13;rng^=rng>>17;rng^=rng<<5;return rng/4294967296.;}
    P inside(P a,double mx,double my)const{
        mx=min(w/2,mx);my=min(h/2,my);
        return {clip(a.x,mx,w-mx),clip(a.y,my,h-my)};
    }
    P room(P p,int i)const{return inside(p,61*ratio[i]*z,58*ratio[i]*z);}
    P center()const{return {ball.x,ball.y+height};}
    void change(Phase s){phase=s;began=time;}
    void toss(P gesture,double speed){
        double intensity=clip((speed-325*sqrt(pace))/(1700*sqrt(pace)),0,1);
        double magnitude=(535+1470*intensity)*pace;
        velocity=gesture*(magnitude/gesture.length());
        rise=(165+245*intensity)*z;
        height=0;stolen=false;thrown=time;change(Loose);
        mask=0;
        std::fill(rivals.begin(),rivals.end(),0);
        if(mode==0 && count==3){
            double v=next();
            mask=v<.225?2:v<.365?4:v<.445?6:0;
            rivals[1]=mask&2; rivals[2]=mask&4;
        } else if(!mode && count>1) {
            lead=(lead+1)%count;
            if(next()<.45) {
                int other=(lead+1+int(next()*(count-1)))%count;
                rivals[other]=1;
                mask=1;
            }
        }
        for(auto& a:pets) {
            a.side=ball.x>=a.pos.x?1:-1;a.bat=a.lunge=-100;
            a.perch=a.pos;
        }
        trail.clear();
    }
    void gesture(P mouse,double dt){
        hand=inside(mouse+P{0,-14*z},20*z,20*z);
        if(phase==Ready){
            // Estimate the direction from a short net displacement. A change of
            // direction cancels older samples; a few pixels of jitter never throw.
            double travel=(mouse-cursor).length();
            if(!armed){
                quiet=travel<max(2.,190*dt)?quiet+dt:0;
                if(quiet>.13||time>.64)armed=true;
            }
            // Ignore the stationary part of the gesture when measuring speed.
            // Keep the last point so a quick flick can launch in one frame.
            if(travel<=max(.6,135*dt))trail.clear();
            else if(!trail.empty()){
                P last=mouse-cursor,old=cursor-trail.front().p;
                if(last.x*old.x+last.y*old.y<0){
                    auto anchor=trail.back();trail.clear();trail.push_back(anchor);
                }
            }
            while(trail.size()>1&&time-trail[1].t>.095)trail.pop_front();
            if(armed&&!trail.empty()){
                auto a=trail.front();
                P delta=mouse-a.p;
                double interval=max(.012,time-a.t);
                double speed=delta.length()/interval;
                if(delta.length()>31*sqrt(pace)&&speed>425*sqrt(pace)){
                    toss(delta,speed);
                }
            }
            if(phase==Ready) {
                trail.push_back({time,mouse});
                ball=hand;
                spin+=clip((mouse.x-cursor.x)/(22*z),-.3,.3);
            }
        }
        cursor=mouse;
    }
    void flight(double dt){
        // Horizontal momentum is independent of the bounce height. The
        // first impulse follows the actual mouse vector, even on diagonals.
        ball=ball+velocity*dt;
        double r=min({19*z,w*.4,h*.4});
        auto wall=[&](double& x,double& v,double limit){
            if(x<r){x=r+(r-x)*.48;v=std::abs(v)*.53;}
            if(x>limit-r){x=limit-r-(x-limit+r)*.48;v=-std::abs(v)*.53;}
            x=clip(x,r,limit-r);
        };
        wall(ball.x,velocity.x,w);
        wall(ball.y,velocity.y,h);
        rise-=1030*z*dt;
        height+=rise*dt;
        if(height<=0){
            height=0;
            if(rise < -61*z){rise*=-.48;velocity=velocity*.84;}else rise=0;
        }
        if(height>h-r-ball.y){height=max(0.,h-r-ball.y);rise=min(rise,0.);}
        double speed=velocity.length();
        double drag=height>0?.94:2.7;
        velocity=velocity*std::exp(-dt*drag);
        if(height==0&&speed<28*pace)velocity={};
        spin+=dt*(velocity.x+.25*velocity.y)/(17*z);
    }
    // The spectator on the far side keeps an open landing lane.
    P watchPosition(int i)const{
        double s=i==2?-1:1;
        P home=hand+P{s*186*z,(i==1?151.:179.)*z};
        if(home.y>h-56*z)home.y=hand.y-(i==1?114:143)*z;
        if(count>3){
            double angle=2*PI*(i-lead)/count;
            home=hand+P{cos(angle)*235*z,sin(angle)*186*z};
        }
        if(phase==Loose&&!rivals[i])home=pets[i].perch;
        // Step off the dog's line of travel instead of getting pushed along it.
        if(i!=lead && (phase==Loose||phase==Carrying)){
            P path=(phase==Loose?ball:hand)-pets[lead].pos;
            double n=path.length();
            if(n>10*z){
                P normal={-path.y/n,path.x/n},q=home-pets[lead].pos;
                double along=(path.x*q.x+path.y*q.y)/n;
                double lateral=normal.x*q.x+normal.y*q.y;
                double gap=121*z;
                if(along>0&&along<n&&std::abs(lateral)<gap){
                    double sign=lateral>=0?1:-1;
                    P edge=home+normal*(sign*gap-lateral);
                    if((room(edge,i)-edge).length()>gap*.48)sign=-sign;
                    home=home+normal*(sign*gap-lateral);
                }
            }
        }
        return room(home,i);
    }
    void simulate(double dt){
        time+=dt;
        if(phase==Loose)flight(dt);
        double age=time-began;
        const double speed=velocity.length();
        std::fill(chasing.begin(),chasing.end(),0);
        for(int i=0;i<count;i++)if(active(i)){
            auto& a=pets[i];
            double f=z*ratio[i];
            bool runner=i==lead;
            bool rival=rivals[i]&&!stolen;
            P aim=phase==Loose?center():hand;
            P offset=aim-a.pos;
            if(std::abs(offset.x)>115*f)a.side=offset.x>0?1:-1;
            if(aim.x<116*f)a.side=-1;
            else if(aim.x>w-116*f)a.side=1;
            P goal=runner?a.pos:watchPosition(i);
            if(phase==Ready && runner)goal=hand+P{-a.side*116*f,34*f};
            if(phase==Loose&&(runner||rival)){
                double delay=runner?(mask?.245:.135):(i==1?.055:.114);
                if(time-thrown>=delay){
                    chasing[i]=true;
                    P predicted=ball+velocity*((runner?.100:.145)*ease((speed/pace-360)/720));
                    goal=predicted+P{-a.side*(runner?50.:48.)*f,14*f};
                }else goal=a.pos;
            }
            if((phase==Carrying||phase==Delivering)&&runner){
                goal=hand+P{-a.side*52*f,15*f};
                if(phase==Carrying&&age<.30)goal=a.pos;
            }
            goals[i]=room(goal,i);
            P d=goals[i]-a.pos;
            double maxSpeed=(runner?(phase==Carrying?620.:724.):rival?(i==1?938.:865.):432.)*pace;
            maxSpeed*=.86;
            if(phase==Ready)maxSpeed*=.78;
            // Ease into the last few steps before reaching the ball or hand.
            // Preserve forward motion through the catch while the paws settle.
            bool settling=runner && phase==Carrying && age<.30;
            double gain=chasing[i] ? 8.0:6.7;
            P want=d*min(gain,maxSpeed/max(.1,d.length()));
            bool braking=a.vel.x*(want.x-a.vel.x)+a.vel.y*(want.y-a.vel.y)<0;
            double response=settling?25.:(braking?18.:13.);
            a.vel=blend(a.vel,want,1-std::exp(-dt*response));
            a.pos=room(a.pos+a.vel*dt,i);
        }
        // The retriever has right of way, except while a cat cuts across
        // for a paw strike. Keep the two silhouettes readable on contact.
        if(!mode)for(int pass=0;pass<2;pass++)for(int i=0;i<count-1;i++)for(int j=i+1;j<count;j++){
            auto& a=pets[i];auto& b=pets[j];P v=b.pos-a.pos;
            double gap=((chasing[i]&&chasing[j])?35:47)*z*(ratio[i]+ratio[j]);
            if(i==lead && !chasing[j] && (phase==Loose||phase==Carrying))
                gap*=1-.48*ease(a.vel.length()/(385*pace));
            double n=v.length();
            if(n>=gap)continue;
            P shift=(n>.01?v*(1/n):P{0,1})*min(gap-n,140*pace*dt);
            bool favorCat=chasing[j]&&time-thrown<.58&&phase==Loose;
            double k=j==lead?1.:(favorCat?.84:(i==lead?0.:.5));
            a.pos=room(a.pos-shift*k,i);b.pos=room(b.pos+shift*(1-k),j);
        }
        if(phase==Loose){
            for(int i=0;i<count;i++)if(i!=lead&&chasing[i]&&!stolen){
                auto& a=pets[i];double f=ratio[i]*z;
                if((goals[i]-a.pos).length()<72*f && height<62*z && time-thrown>.21){
                    if(time-a.lunge>1)a.lunge=time;
                    P reach=a.pos+P{0,25*f*pulse(time-a.lunge,.30)};
                    if(time-a.lunge>.085 && (center()-reach).length()<67*f+3 &&
                       (goals[i]-a.pos).length()<46*f && speed<990*pace){
                        // A cat can steal one bounce, then Bai recovers the ball.
                        a.bat=time;event=i;stolen=true;lastKick=time;
                        double angle=std::atan2(h*.5-ball.y,w*.5-ball.x)+(next()-.5)*1.85;
                        velocity=P{cos(angle),sin(angle)}*((520+310*next())*pace);
                        rise=235*z;spin+=.2;
                    }
                }
            }
            auto& dog=pets[lead];
            if(time-thrown>.41&&time-lastKick>.29&&height<31*z&&speed<542*pace&&
               (goals[lead]-dog.pos).length()<32*z*ratio[lead] &&
               (center()-dog.pos).length()<70*z*ratio[lead]+4){
                startReturn=center();height=0;velocity={};rise=0;
                grabYaw=dog.yaw;
                event=lead;change(Carrying);
            }
        }else if(phase==Carrying && age>.50 && (goals[lead]-pets[lead].pos).length()<14*z*ratio[lead]){
            change(Delivering);
        }else if(phase==Delivering && age>.34){
            mask=0;std::fill(rivals.begin(),rivals.end(),0);armed=true;ball=hand;change(Ready);trail.clear();trail.push_back({time,cursor});
        }
        for(int i=0;i<count;i++)if(active(i)){
            auto& a=pets[i];auto& p=a.pose;
            double v=a.vel.length(),walk=ease((v-8)/(145*pace)),run=ease(v/(490*pace))*walk;
            P focus=phase==Loose?center():phase==Carrying&&i!=lead?pets[lead].pos:hand;
            P look=focus-a.pos;
            double s=look.x/std::hypot(23*z,look.x);
            double yaw=s*1.08;
            if(chasing[i]||i==lead)yaw=a.side*1.14;
            if(walk>.15)yaw+=std::remainder(face(a.vel)-yaw,2*PI)*walk;
            if(i==lead && phase==Carrying){
                // Close the jaws, lift the ball, then pivot before running back.
                double pivot=ease((time-began-.11)/.25);
                yaw=grabYaw+std::remainder(yaw-grabYaw,2*PI)*pivot;
            }
            double turn=std::remainder(yaw-a.yaw,2*PI)*(1-std::exp(-dt*10.5));
            a.yaw+=clip(turn,-10.2*dt,10.2*dt);
            a.stride=std::fmod(a.stride+dt*.86*(i?16:14)*(.74+.95*run),2*PI);
            p.fill(0);
            p[0]=time+.93*i;p[1]=walk;p[2]=a.stride;p[8]=std::remainder(a.yaw,2*PI);
            p[7]=.08*sin(3*time+1.83*i)*(1-walk);
            p[11]=run;p[20]=s*(1-walk)*((i==lead||chasing[i])?.19:.72);
            if(phase==Loose && i==lead)p[19]=.3*pulse(time-thrown,.24);
            if(phase==Carrying&&i==lead)p[10]=.56*pulse(time-began+.02,.32);
            if(phase==Delivering&&i==lead)p[10]=.35*pulse(time-began,.34);
            if(i!=lead){
                p[18]=pulse(time-a.lunge,.34);
                p[19]=.28*pulse(time-a.bat-.11,.24);
            }
        }
    }
    void step(double dt,P mouse,double width,double height_,double zoom,double* out){
        dt=clip(dt,.001,.090);w=max(width,1.);h=max(height_,1.);
        z=clip(zoom,.18,3.5);pace=clip(hypot(w,h)/1640,.72,2.6);
        if(first){cursor=mouse;first=false;}
        event=-1;gesture(mouse,dt);
        int n=int(std::ceil(dt*120));
        for(int k=0;k<n;k++)simulate(dt/n);
        for(int i=0;i<count;i++){
            auto& a=pets[i];double f=z*ratio[i];P visual=a.pos;
            if(i!=lead)visual=room(a.pos+P{0,25*f*pulse(time-a.lunge,.30)},i);
            out[23*i]=visual.x;out[23*i+1]=visual.y;
            std::copy(a.pose.begin(),a.pose.end(),out+23*i+2);
        }
        P pos=phase==Ready?hand:center();
        double lift=height+16*z,scale=1;
        if(phase==Carrying||phase==Delivering){
            // The client adds the muzzle offset from the displayed gait frame.
            P grip=pets[lead].pos;
            double u=ease((time-began)/(phase==Carrying?.17:.34));
            pos=phase==Carrying?blend(startReturn,grip,u):blend(grip,hand,u);
            double bite=phase==Carrying?u:1-u;
            scale=1-.24*bite;lift=16*z*(1-bite);
        }
        pos=inside(pos,17*z*scale,17*z*scale);
        // Keep the original Windows layout for three rows (69 + 11 doubles).
        out += 23*count;
        out[0]=pos.x;out[1]=pos.y;out[2]=scale;out[3]=spin;out[4]=lift;
        out[5]=(phase==Carrying||phase==Delivering)?lead:-1;out[6]=event;out[7]=phase;
        out[8]=mask;out[9]=ease(time/.15);out[10]=stolen?1:0;
    }
};
}
extern "C" void* fetch_create(int mode,unsigned seed,const double* xy){return new fetch::Game(mode,seed,xy);}
extern "C" void* fetch_create_squad(int count,unsigned seed,const double* xy,const double* sizes){
    if(count<1 || !xy || !sizes)return nullptr;
    return new fetch::Game(count==1?1:0,seed,xy,count,sizes);
}
extern "C" void fetch_destroy(void* state){delete static_cast<fetch::Game*>(state);}
extern "C" void fetch_step(void* state,double dt,double x,double y,double w,double h,double zoom,double* out){
    static_cast<fetch::Game*>(state)->step(dt,{x,y},w,h,zoom,out);
}
