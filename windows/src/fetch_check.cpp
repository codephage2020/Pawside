// clang++ -std=c++17 -O2 windows/src/fetch_check.cpp work/Fetch.cpp -o /tmp/check-throws
#include "portraits.hpp"
#include <cassert>
#include <cstdio>
using namespace paws;
// Distinct pixels identify the sprite, its sheet and the facing direction.
// Check the three downsampling levels, including both extra dog frames.
static void atlasCheck(){
    Portraits atlas;
    for(int id=0;id<14;++id){
        auto& sheet=atlas.sheets[id];
        const int cols=id<12?4:1, rows=id<12?3:1;
        const int w=cols*320,h=rows*320;
        sheet.level[0].resize(w*h);
        for(int y=0;y<h;++y)for(int x=0;x<w;++x)
            sheet.level[0][y*w+x]=0xff000000u|(unsigned(id)<<16)|((y/320*cols+x/320)<<8)|(x%320>=160?2:1);
        sheet.reduce(w,h);
    }
    for(int pet=0;pet<3;++pet)for(int frame=0;frame<(pet?48:50);++frame)
    for(double dir:{-1.,1.})for(double scale:{.38,1.,2.}){
        const int n=2*int(ceil(100*scale));
        std::vector<unsigned> data(n*n);
        atlas.draw(pet,{frame,107,dir},data.data(),n,scale);
        const int sheet=frame<48?pet*4+frame/12:12+frame-48;
        const unsigned code=0xff000000u|(sheet<<16)|((frame<48?frame%12:0)<<8);
        assert(data[n*n/2+n/2-5]==code+(dir==1?1:2));
        assert(data[n*n/2+n/2+5]==code+(dir==1?2:1));
        assert(!data.front()&&!data.back());
    }
}
static void panelCheck(){
    int cases=0;
    for(double dpi:{1.,1.25,1.5,2.})for(double size:sizes)
    for(int mask=1;mask<=7;++mask)for(int corner:{0,1,2}){
        Animation anim;
        anim.desk={-1920*dpi,0,0,1080*dpi};
        anim.dpi=dpi; anim.zoom=size*dpi; anim.corner=corner;
        anim.setRosterMask(mask);
        anim.pointer=anim.desk.mid();
        anim.reset(0);
        for(Box panel:{centered(anim.pointer,{510*dpi,352*dpi}),
                       Box{anim.desk.l,anim.desk.t,anim.desk.r*.4,anim.desk.b},
                       anim.desk}){
            anim.pointer=panel.mid();
            anim.setScene(Play,0);
            for(int i=0;i<80;++i)anim.advance(i*.1,.1,false,panel);
            assert(anim.scene==Follow&&anim.toyAlpha==0);
            if(panel.fits(anim.desk))assert(anim.alpha==0);
            else {
                assert(anim.alpha==1);
                for(int i=0;i<3;++i)if(anim.active(i)){
                    auto pos=anim.a[i].pos;
                    assert(anim.desk.has(pos));
                    assert(!panel.plus(ceil(100*anim.zoom*ratio[i])).has(pos));
                }
            }
            ++cases;
        }
        anim.input(9,true,0,false,false);
        anim.advance(9,.02,false);
        assert(anim.alpha==1&&anim.scene==Follow);
        anim.setScene(Bubbles,10);
        anim.advance(10.1,.02,false,anim.desk);
        assert(anim.scene==Bubbles);
    }
    printf("%d panel clearance checks.\n",cases);
}
int main(){
    panelCheck();
    atlasCheck();
    int rounds=0,catches[3]{},steals[3]{},left=0,carry=0;
    unsigned seed=13579;
    for(Box desk:{Box{-1440,-200,0,700},Box{1024,48,3584,1440}})
    for(double dpi:{1.,1.5,2.})for(int size:{0,1,2})for(int mode:{0,1,2,3})
    for(int j=0;j<8;j++){
        Animation anim;
        anim.rng=++seed;anim.desk=desk;anim.dpi=dpi;anim.mode=mode;
        anim.size=size;anim.zoom=sizes[size]*dpi;anim.pointer=desk.mid();
        const int lead=anim.first();
        const double dt=.018,tau=j*PI/4;
        Pt direction={cos(tau),sin(tau)};
        FetchSession game;
        anim.reset(0);
        if(j%2)anim.advance(0,dt,false);
        anim.setScene(Fetch,0);
        double time=0;
        auto frame=[&](bool moving=false){
            time+=dt;anim.input(time,moving,0,false,false);
            game.step(anim,time,dt);
            assert(anim.scene==Fetch&&desk.has(anim.toy));
            for(int i=0;i<3;i++)if(anim.active(i)){
                auto& p=anim.a[i];
                assert(desk.has(p.pos));
                for(auto v:p.pose)assert(std::isfinite(v));
                if(p.spark==time){
                    if(i==lead)++catches[i];else ++steals[i];
                }
            }
        };
        for(int k=0;k<40;k++)frame();
        Pt hand=anim.pointer+Pt{0,14*anim.zoom};
        assert((anim.toy-hand).length()<.001);
        for(int k=0;k<4;k++){anim.pointer=anim.pointer+direction*29;frame(true);}
        hand=anim.pointer+Pt{0,14*anim.zoom};
        for(int k=0;k<10;k++)frame();
        Pt delta=anim.toy-hand;
        assert(delta.x*direction.x+delta.y*direction.y>10);
        bool held=false,returned=false;
        for(int k=0;k<620&&!returned;k++){
            frame();
            if(game.holder==lead&&fabs(game.ballScale-(lead?.646:.76))<1e-6){
                auto& pet=anim.a[lead];
                const auto shot=Photo::sample(pet.pose,lead,true);
                assert(shot.frame>=4&&shot.frame<=7&&shot.size==126);
                const auto bound=desk.plus(-17*anim.zoom*game.ballScale);
                const auto mouth=Step(lead,pet.pose).mouth(lead);
                auto grip=bound.clip(pet.pos+mouth*(anim.zoom*ratio[lead]));
                assert((grip-anim.toy).length()<.015);
                assert(shot.facing*mouth.x>50&&fabs(mouth.y)<14);
                ++carry;left+=shot.facing<0;
                held=true;
            }
            returned=held&&game.ballScale==1&&(anim.toy-hand).length()<.01;
        }
        assert(held&&returned);
        anim.hit(time);assert(anim.scene==Writing&&anim.toyAlpha==0);
        game.clear();assert(game.holder<0);
        ++rounds;
    }
    printf("%d throws and returns, catches by id %d/%d/%d, steals 66/Fan %d/%d, %d grip frames (%d facing left).\n",
      rounds,catches[0],catches[1],catches[2],steals[1],steals[2],carry,left);
    assert(catches[0]+catches[1]+catches[2]==rounds&&steals[1]&&steals[2]&&left>0&&left<carry);
}
