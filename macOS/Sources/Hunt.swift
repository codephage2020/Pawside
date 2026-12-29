import AppKit

// World coordinates are AppKit points (up is positive). The actor origin is
// the centre of its transparent panel. Aim the toe, not the centre, at target.
struct PawHunt {
    let target:CGPoint
    let impact:Double
    // User presses own their contact time. The demo has a run-up and can
    // schedule a second swat, while a real second down starts its own hit.
    let button:Int?
    static let minimumPress=0.095
    private var plantedUntil=minimumPress
    private let timing:Double
    private static let secondHit=0.29
    var repeatInterval:Double {Self.secondHit*timing}
    var repeatWindow:Double {impact+0.12*timing}
    var duration:Double {
        let release=button == nil ? impact+(twice ? repeatInterval:0)+0.17*timing : plantedUntil
        return release+(leader.dog ? 0.42:0.37)*timing
    }
    private let leader:Pet
    private let start, windup, landing, initialVelocity:CGPoint
    private let side, factor, arc, approach, load, flight:Double
    private let landingDrop: Double
    private let leaps, high, meadowTap:Bool
    private var twice:Bool
    private let strike:Int
    var pressCell:Int? {button == nil ? nil : strike}
    private(set) var pressScaleLimit = Double.infinity
    func anchor(for pet:Pet) -> CGPoint? {
        guard button != nil, leader==pet else {return nil}
        return CGPoint(x:(target.x-landing.x)/factor,y:(landing.y-target.y)/factor)
    }
    private struct Watcher {
        let pet:Pet
        let start,end,velocity:CGPoint
        let side:Double
    }
    private let watchers:[Watcher]

    private static func smooth(_ t:Double)->Double {
        let u=max(0,min(1,t));return u*u*(3-2*u)
    }
    private static func mix(_ a:CGPoint,_ b:CGPoint,_ u:Double)->CGPoint {
        CGPoint(x:a.x+(b.x-a.x)*u,y:a.y+(b.y-a.y)*u)
    }
    init(pets:[Pet],positions:[CGPoint],target:CGPoint,area:CGRect,zoom:Double,serial:Int,count:Int,
         velocities:[CGPoint]?=nil,button:Int?=nil,repeating:Int?=nil,pressScale:Double?=nil,
         meadowTap:Bool=false) {
        precondition(!pets.isEmpty && pets.count==positions.count)
        let speeds=velocities?.count==pets.count ? velocities:nil
        self.target=target
        self.button=button
        self.meadowTap=meadowTap
        let direct=button != nil
        let pace=PhotoTempo.current.factor
        timing=pace
        let index=serial % pets.count
        let pet=pets[index], origin=positions[index], f=zoom*pet.ratio
        leader=pet;start=origin;factor=f
        initialVelocity=speeds?[index] ?? .zero
        let dx=target.x-origin.x
        var dir:Double=dx<0 ? -1:1
        // The preview eases from its current scale down to the chase scale.
        // Leave room for the entire silhouette on the first, largest frame.
        let extent=max(f,pressScale ?? f)
        let margin=direct ? 128*extent:140*f
        if direct && min(target.x-area.minX,area.maxX-target.x)<margin {
            dir=target.x<area.midX ? -1:1
        } else if !direct {
            if target.x-area.minX<margin {dir = -1}
            if area.maxX-target.x<margin {dir=1}
        }
        side=dir
        let range=hypot(dx,target.y-origin.y)/f
        let turn=serial/pets.count
        let airborne=(area.maxY-target.y)<100*f || (target.y-origin.y>150*f && target.y-area.minY>140*f)
        let jump = meadowTap || (!pet.dog && (count>1 || range>210 || (pet == .liu ? turn%3 != 2 : turn%3 != 1)))
        var cell:Int
        if direct, let repeating {
            cell=repeating
        } else if direct {
            // Choose the nearest reachable pose. In normal follow mode the
            // poised front paw is already exactly one reach from the pointer.
            let height=(target.y-origin.y)/f
            let below=(target.y-area.minY)/extent, above=(area.maxY-target.y)/extent
            let behind=(dir>0 ? target.x-area.minX:area.maxX-target.x)/extent
            // Bounds include the optional white rim, measured from the toe.
            if below<67 || (height < -14 && above>93) {
                cell=(jump && range>140) || behind<122 ? 6:3
            } else if above<76 || ((height>32 || behind<128) && below>105) {
                cell=jump && range>140 && behind>114 && below>109 ? 11:10
            } else if behind<128 && above>93 {
                cell=6
            } else {
                cell=9
            }
        } else {
            cell=airborne ? (jump ? 11:10) : (jump || (pet.dog && turn%3==2) ? 6:3)
        }
        if meadowTap {
            // At a small window size a full leap can put the hind legs under
            // the controls. Fit the silhouette around the actual toe contact.
            let rear=dir>0 ? target.x-area.minX:area.maxX-target.x
            let front=area.width-rear
            let top=area.maxY-target.y, bottom=target.y-area.minY
            var best = -Double.infinity
            for option in [cell,9,6,3,10,11] {
                guard let bounds=Self.contactBounds[option]?[pet.modelIndex] else {continue}
                let toe=Self.contact(pet,cell:option,side:dir)
                let lower=max(bounds.bottom,44-toe.y)
                let clearance=min(rear-bounds.rear*f,front-bounds.front*f,top-bounds.top*f,bottom-lower*f)
                if clearance>best {best=clearance;cell=option}
                if clearance>=0 {break}
            }
        }
        if direct, let pressScale, pressScale>f {
            // In the centre of a large solo preview the tail can extend
            // past either edge. Pick a tucked pose before reducing size.
            let rear=dir>0 ? target.x-area.minX:area.maxX-target.x
            let front=area.width-rear
            let top=area.maxY-target.y, bottom=target.y-area.minY
            var best=0.0
            for option in [cell,6,10,9,3] {
                guard let bounds=Self.contactBounds[option]?[pet.modelIndex] else {continue}
                let fit=min(rear/bounds.rear,front/bounds.front,top/bounds.top,bottom/bounds.bottom)
                if fit>best {best=fit;cell=option}
                if fit>=pressScale {break}
            }
            if best>=f {pressScaleLimit=best}
        }
        let high=cell>=9
        self.high=high;leaps=jump
        twice = !direct && (count>1 || (pet.dog ? turn%4==1 : turn%4==3))
        strike=cell
        let toe=Self.contact(pet,cell:cell,side:dir)
        let land=CGPoint(x:target.x-toe.x*f,y:target.y+toe.y*f)
        landing=land
        landingDrop=meadowTap ? min(27*f,max(0,land.y-area.minY-44*f)) : (direct ? 4:27)*f
        // Keep room to load the hind legs. A close press needs just one step.
        let lead=jump ? min(103,max(10,(land.x-origin.x)*dir/f*0.68+16)) : (pet.dog ? 12.0:9.0)
        let back=min(lead*f,max(0,(dir>0 ? land.x-area.minX:area.maxX-land.x)-56*f))
        let stance=CGPoint(x:land.x-dir*back,y:max(area.minY+40*f,land.y-(high ? 37:0)*f))
        windup=stance
        let distance=hypot(stance.x-origin.x,stance.y-origin.y)
        let rise=min((high ? 7:pet == .liu ? 35:24)*f,7*f+back*0.36)
        arc=jump ? min(rise,max(0,area.maxY-land.y-50*f)):0
        // Stretch the anticipation and landing fully. Long runs still catch up quickly.
        if meadowTap && !direct {
            // The studio is a short throw. Keep a readable wind-up and a quick
            // landing even when the desktop is set to a leisurely gait.
            let beat=1+0.18*(pace-1)
            approach=(0.055+min(0.29,distance/1250))*beat
            load=0.08*beat
            flight=(0.145+back/f/1300)*beat
        } else {
            approach=direct ? 0 : 0.12*pace+min(0.68,distance/(430+distance*0.74))*(1+0.42*(pace-1))
            load=direct ? 0 : (jump ? (pet == .fan ? 0.19:0.14) : 0.11)*pace
            flight=direct ? 0 : (jump ? (0.215+back/f/900) : (high ? 0.19:0.13))*pace
        }
        impact=approach+load+flight

        // Let the other two flank the target. Prefer the nearest open patch
        // on the same side as each animal, leaving the landing lane clear.
        var occupied=[(land,f)]
        var audience=[Watcher]()
        for (i,other) in pets.enumerated() where i != index {
            let scale=zoom*other.ratio, p=positions[i], pad=66*scale
            let minX=area.minX+pad,maxX=area.maxX-pad
            // A quick reversal can combine the tall turning pose with a running hop.
            let ceiling=area.maxY-(meadowTap ? 82:57)*scale
            let base=max(area.minY+41*scale,min(ceiling,land.y-40*f+40*scale+6*zoom))
            var best=CGPoint.zero, cost=Double.infinity
            for tier in [0.0,1,-1] {
                let y=max(area.minY+41*scale,min(ceiling,base+tier*89*zoom))
                for sign in [-1.0,1.0] {
                    for step in 0...38 {
                        let x=max(minX,min(maxX,target.x+sign*(pad+15*zoom+Double(step)*8*zoom)))
                        let clearance=occupied.map { q,s in
                            hypot(x-q.x,(y-q.y)*1.45)-55*(s+scale)
                        }.min() ?? 0
                        // The observers' faces should remain outside the pounce
                        // lane even when the click hugs a corner of the stage.
                        let crowded=max(0,pad+30*zoom-abs(x-target.x))
                        let score=hypot(x-p.x,y-p.y)*0.19+abs(x-target.x)+abs(tier)*410*zoom+max(0,-clearance)*48+crowded*9
                        if score<cost {best=CGPoint(x:x,y:y);cost=score}
                    }
                }
            }
            occupied.append((best,scale))
            audience.append(Watcher(pet:other,start:p,end:best,velocity:speeds?[i] ?? .zero,side:best.x<target.x ? 1:-1))
        }
        // Stable painter order avoids a pop when two bystanders cross.
        watchers=audience.sorted{$0.end.y>$1.end.y}
    }

    // An uninterrupted double-click should still land the first blow on time.
    mutating func repeatTap() {if button == nil {twice=true}}

    mutating func hold(at age:Double) {
        if button != nil {plantedUntil=max(plantedUntil,age+1.0/60)}
    }

    // Sample only when retargeting, not every frame. Use actor identity
    // because the next turn may have an entirely different leader.
    func velocities(at age:Double,for pets:[Pet])->[CGPoint] {
        let t=min(duration,max(0,age)), dt=min(0.001,t,duration-t)
        guard dt>0 else {
            if t==duration {return pets.map{_ in .zero}}
            return pets.map { pet in
                pet==leader ? initialVelocity : watchers.first{$0.pet==pet}?.velocity ?? .zero
            }
        }
        let a=sample(t-dt), b=sample(t+dt)
        return pets.map { pet in
            guard let x=a.first(where:{$0.pet==pet}), let y=b.first(where:{$0.pet==pet}) else {return .zero}
            return CGPoint(x:(y.x-x.x)/(2*dt),y:(y.up-x.up)/(2*dt))
        }
    }

    // Blend the incoming velocity into a new eased path. The cubic offset
    // starts at zero with unit slope and decays to zero with no end velocity.
    // Its distance budget limits drift when a nearby target reverses direction.
    static func carry(speed:Double,distance:Double,scale:Double,travel:Double,time:Double,progress:Double)->Double {
        guard speed>0, scale>0, travel>0 else {return 0}
        let budget=min(24*scale,4*scale+distance*0.24)
        let horizon=min(0.14,travel*0.8,3*budget/speed)
        let left=max(0,1-max(0,time)/horizon)
        return horizon/3*(1-left*left*left-progress)
    }

    func sample(_ age:Double)->[StagePet] {
        let t=min(duration,max(0,age))
        func pose(_ cell:Int,_ dir:Double,_ flash:Double=0)->Pose {
            Pose(t:t,stride:t*14,heading:dir*1.49,huntCell:cell,huntSide:dir,huntFlash:flash)
        }
        func walk(_ pet:Pet,_ a:CGPoint,_ b:CGPoint,_ velocity:CGPoint,_ look:Double,_ travel:Double,_ delay:Double=0)->StagePet {
            let clock=max(0,t-delay), u=clock/travel, progress=Self.smooth(u)
            let distance=hypot(a.x-b.x,a.y-b.y), scale=factor*pet.ratio/leader.ratio
            var p=Self.mix(a,b,progress)
            let carry=Self.carry(speed:hypot(velocity.x,velocity.y),distance:distance,
                                 scale:scale,travel:travel,time:t,progress:progress)
            p.x+=velocity.x*carry;p.y+=velocity.y*carry
            let backward=(b.x-a.x)*look < -14*scale
            // A meadow pounce can start with a long run away from the target.
            // Face the run, then turn back while planting the hind feet.
            let dir=backward && (meadowTap || (pet != leader && distance>52*scale)) ? -look:look
            let fast=distance>165*scale
            let motion:Pose
            let settle=travel-clock<(meadowTap ? min(travel*0.25,0.084*timing):0.084*timing)
            if distance<20*scale || (backward && dir==look) {
                // When the toe is almost there, shift weight in place.
                motion=pose(high ? 8:0,look)
            } else if settle {
                motion=pose(high ? 8:(pet==leader && !leaps ? 0:1),look)
            } else {
                let phase=travel*(0.35*u+0.65*progress)/(1+0.55*(timing-1))
                motion=Pose(t:t,walk:1,stride:phase*(fast ? 22:16),heading:dir*1.48,run:fast ? 0.84:0)
            }
            return StagePet(pet:pet,x:p.x,up:p.y,pose:motion)
        }
        var stage=[StagePet]()
        for (i,w) in watchers.enumerated() {
            let delay=Double(i)*0.06, travel=button == nil ? impact*0.93 : 0.34*timing
            if t<travel+delay {
                stage.append(walk(w.pet,w.start,w.end,w.velocity,w.side,travel,delay))
            } else {
                let age=(t-(button == nil ? impact:travel)-delay)/timing
                let cell=high ? 8 : age<0.20 ? 7 : (age<0.39 ? 1:0)
                let bounce=age>0 && age<0.23 ? 3*factor*pow(sin(age * .pi/0.23),2):0
                stage.append(StagePet(pet:w.pet,x:w.end.x,up:w.end.y+bounce,pose:pose(cell,w.side)))
            }
        }
        if button != nil && t<plantedUntil {
            let strikePose=pose(strike,side,1-Self.smooth(t/Self.minimumPress))
            stage.append(StagePet(pet:leader,x:landing.x,up:landing.y,pose:strikePose))
            return stage
        }
        if t<approach {
            stage.append(walk(leader,start,windup,initialVelocity,side,approach))
            return stage
        }
        var point=landing, motion=pose(strike,side)
        if t<impact-flight {
            let u=Self.smooth((t-approach)/load)
            point=windup
            point.x-=side*factor*u*(leaps ? 5:2)
            motion=pose(high ? 8:(leaps ? 4:2),side)
        } else if t<impact {
            let u=Self.smooth(1-(impact-t)/flight)
            var push=windup
            push.x-=side*factor*(leaps ? 5:2)
            point=Self.mix(push,landing,u)
            point.y+=arc*4*u*(1-u)
            // Give the downstroke the same time scale as the landing drawings.
            let cell=high ? (u<0.40 ? 9:strike) : (impact-t<0.052*timing ? strike:(leaps ? 5:1))
            motion=pose(cell,side)
        } else {
            let elapsed=button == nil ? (t-impact)/timing : 0.17+(t-plantedUntil)/timing
            let second=twice && t>=impact+repeatInterval
            let after=second ? (t-(impact+repeatInterval))/timing : elapsed
            if twice && elapsed>=0.14 && !second {
                let u=(elapsed-0.14)/0.15
                let lift=pow(sin(.pi*u),2)
                point.x-=side*factor*lift*7
                point.y+=lift*factor*(high ? -14:3)
                motion=pose(elapsed>=0.238 ? strike:(high ? 9:2),side)
            } else if after<0.17 {
                // The paw stays planted for several frames, even on slow displays.
                motion=pose(strike,side,1-Self.smooth(after/0.14))
            } else {
                let u=Self.smooth((after-0.17)/0.32)
                let nose=high ? 0:pow(sin(.pi*min(1,(after-0.17)/0.26)),2)
                let back=button != nil && high ? 4.0 : high ? 14:8
                point.x+=side*factor*(nose*(leader.dog ? 10:4)-u*back)
                if high {point.y-=u*landingDrop}
                // Keep the hindquarters up when the nose checks the spot.
                // Going back to the launch crouch would collapse the silhouette.
                let cell=high ? (after<0.26 ? 9:8) : after<0.36 ? 7 : (after<0.46 ? 1:0)
                motion=pose(cell,side)
            }
        }
        stage.append(StagePet(pet:leader,x:point.x,up:point.y,pose:motion))
        return stage
    }

    // The art extends farther in a leap than in a crouch. These sizes keep
    // the skull and shoulder scale consistent across the twelve poses.
    static let sizes:[[Double]]=[
        [113,120,112,128,142,138,119,121,108,136,128,131],
        [105,130,104,137,136,135,113,115,99,144,122,125],
        [107,117,104,127,143,133,112,114,99,136,123,127]
    ]
    // Outlined pixel bounds around each contact, in unscaled stage points.
    private static let contactBounds:[Int:[(rear:Double,front:Double,top:Double,bottom:Double)]]=[
        3: [(111,7,91,6),(120,8,66,6),(111,7,79,6)],
        6: [(99,11,91,6),(92,13,80,5),(92,12,79,6)],
        9: [(119,7,32,66),(126,8,31,56),(119,7,35,56)],
        10:[(94,6,17,102),(90,7,10,104),(88,7,11,103)],
        11:[(112,10,14,107),(110,7,11,99),(109,9,14,100)]
    ]
    static func contact(_ pet:Pet,cell:Int,side:Double)->CGPoint {
        let point:CGPoint
        switch cell {
        case 3:point=CGPoint(x:291,y:295)
        case 6:point=CGPoint(x:[279,272,273][pet.modelIndex],y:293)
        case 10:point=CGPoint(x:[271,269,266][pet.modelIndex],y:[55,37,40][pet.modelIndex])
        case 11:point=CGPoint(x:[286,292,286][pet.modelIndex],y:[47,56,56][pet.modelIndex])
        default:point=CGPoint(x:292,y:[155,183,177][pet.modelIndex])
        }
        let k=sizes[pet.modelIndex][cell]/320
        return CGPoint(x:side*(point.x-160)*k,y:40+(point.y-302)*k)
    }

    static func flash(_ pet:Pet,_ p:Pose) {
        let point=contact(pet,cell:p.huntCell,side:p.huntSide)
        let opacity=p.huntFlash
        saved {
            translate(point.x,point.y)
            scale(p.huntSide,p.huntCell>=10 ? -1:1)
            let g=NSGraphicsContext.current!.cgContext
            g.setAlpha(opacity)
            for i in 0..<4 {
                let a=Double(i)*0.92-1.54
                let r=5+9*(1-opacity)
                let end=r+(i%2==0 ? 6.4:4)
                let ray=NSBezierPath()
                ray.move(to:CGPoint(x:cos(a)*r,y:sin(a)*r))
                ray.line(to:CGPoint(x:cos(a)*end,y:sin(a)*end))
                fill(ray,nil,rgb(0xae5221),3.8)
                fill(ray,nil,rgb(0xffdc68),2.2)
            }
        }
    }
}
