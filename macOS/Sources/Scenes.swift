import AppKit

// Unscaled points measured outwards from the pointer and up from a shared floor.
// Every activity can start from or finish at these same three positions.
struct StagePet {
    let pet:Pet
    var x,up:Double
    var pose:Pose
    static func home(_ zoom:Double)->[Double] {
        [79.06,213.58+1/zoom,325.68+2/zoom]
    }
}

enum Activity {
    case chase(order:[Int], route:Int)
    case play(watcher:Int, pattern:Int)
    case curious(leader:Int, stretch:Bool)
    case nap(together:Bool, wakeAfter:Double)
}

// One pet pauses to check on a companion. Carry the same loose stance across
// both scenes, so the pets can change games without lining up first.
struct Stance {
    let focus:Int
    let offset:[Double]
    let depth:[Double]
    static func random()->Stance {
        let focus=Int.random(in:0...2)
        let offset=[Double.random(in:3...13),Double.random(in:-6...6),Double.random(in:-12...0)]
        let depth=(0...2).map{$0==focus ? 0:Double.random(in:4...18)}
        return Stance(focus:focus,offset:offset,depth:depth)
    }
    func glance(_ p:inout Pose,pet:Int,weight:Double,side:Double) {
        let toward=pet<focus ? 1.0 : -1.0
        let turn=pet==focus ? 0.58:(toward>0 ? 1.45:-0.21)
        p.heading+=side*turn*weight
        p.look+=side*(pet==focus ? -0.14:0.08)*weight
        if pet != focus {p.watch+=side*toward*0.53*weight}
    }
    func apply(_ marks:[StagePet],weight:Double,side:Double)->[StagePet] {
        marks.map { mark in
            var m=mark
            let i=m.pet.rawValue
            m.x+=offset[i]*weight
            m.up+=depth[i]*weight
            glance(&m.pose,pet:i,weight:weight,side:side)
            m.pose.walk=max(m.pose.walk,0.95*weight*(1-weight))
            return m
        }
    }
}

struct FamilyScene {
    let action:Activity
    var rate = 1.0
    var photoMotion = false
    var entry:Stance?, exit:Stance?
    var chase:Chase?
    mutating func place(in field:Playfield) {
        if case let .chase(order,route)=action {
            chase=Chase(field:field,order:order,variant:route,entry:entry,exit:exit,photoMotion:photoMotion)
        }
    }
    var duration:Double {
        switch action {
        case .chase: return (chase?.duration ?? 0)/rate
        case let .play(_,pattern): return PlayBout.length(pattern)/rate
        case .curious: return 3/rate
        case let .nap(_,wake): return (wake+2.4)/rate
        }
    }
    func sleeping(_ elapsed:Double)->Bool {
        if case let .nap(together,wake)=action {
            return elapsed*rate > (together ? 5.48:3.5) && elapsed*rate < wake
        }
        return false
    }
    static func ramp(_ x:Double)->Double {
        let v=max(0,min(1,x))
        return v*v*(3-2*v)
    }
    func sample(_ seconds:Double,clock:Double,side:Double,zoom:Double=1)->[StagePet] {
        let t=max(0,seconds*rate)
        if let chase {return chase.sample(t:t,clock:clock).pets}
        let marks=sampleAction(t,clock:clock,side:side,zoom:zoom)
        let transition=0.91
        if let entry, t<transition {
            return entry.apply(marks,weight:1-Self.ramp(t/transition),side:side)
        }
        if let exit {
            let remaining=duration*rate-t
            if remaining<transition {
                return exit.apply(marks,weight:1-Self.ramp(remaining/transition),side:side)
            }
        }
        return marks
    }
    private func sampleAction(_ t:Double,clock:Double,side:Double,zoom:Double)->[StagePet] {
        switch action {
        case let .play(watcher,pattern):
            return PlayBout.sample(t:t,clock:clock,side:side,zoom:zoom,spectator:watcher,variant:pattern,photoMotion:photoMotion)
        default: break
        }
        func ramp(_ start:Double,_ length:Double)->Double{Self.ramp((t-start)/length)}
        func blend(_ l:Double,_ r:Double,_ n:Double)->Double{l+(r-l)*n}
        func pulse(_ onset:Double,_ rise:Double,_ hold:Double,_ fall:Double)->Double{
            ramp(onset,rise)*(1-ramp(onset+rise+hold,fall))
        }
        let slots=StagePet.home(zoom)
        var result=[StagePet]()
        for pet in Pet.allCases {
            let i=pet.rawValue, dog=pet.dog, time=clock+Double(i)*0.93
            let rest = -0.85-0.09*sin(clock*1.55+Double(i))
            var x=slots[i], h=0.0, yaw=rest
            let strideTime=photoMotion ? t+Double(i)*0.93:time
            var p=Pose(t:time,stride:(strideTime*(dog ? 8.9:10.2)).truncatingRemainder(dividingBy:2 * .pi))
            switch action {
            case let .curious(leader,stretch):
                let first=i==leader
                let onset=first ? 0.04:0.31+0.21*Double(abs(i-leader))
                let attention=pulse(onset,0.46,first ? 0.93:1.03,0.67)
                let facing=first ? (i==2 ? -1.0:1.0) : (i>leader ? -1.0:1.0)
                yaw=blend(rest,facing*(first ? 0.62:0.99),attention)
                p.watch=side*facing*attention*(photoMotion ? 0.62:(first ? 0.33:0.5))
                p.look=side*(first ? -0.19:0.12)*attention
                if stretch && first {p.stretch=0.91*pulse(0.37,0.47,0.42,0.66)}
            case let .nap(together,wake):
                let quiet=ramp(0,1.2)
                let hug=ramp(1.94,0.83)
                let close=together ? ramp(2.72,1.14):0
                let doze=together ? 3.82:1.41
                let center=together ? 245.0:265.0
                let targetX=dog ? 86.0 : center+(i==1 ? -47:47)
                let targetYaw=dog ? (together ? 0.92:1.21) : (i==1 ? Double.pi/2 : -Double.pi/2)
                let travel=abs(targetX-x)
                x=blend(x,targetX,quiet)
                yaw=blend(yaw,targetYaw,quiet)
                p.walk=pulse(0,0.24,0.58,0.37)*min(1,0.1+travel/55)
                if dog {
                    p.stretch=0.77*pulse(1.06,0.33,0.38,0.43)
                    if together {
                        x=blend(x,199,close)
                        h=21*close
                        p.walk+=pulse(2.71,0.22,0.63,0.32)
                        yaw=blend(yaw,1.19,ramp(2.54,0.42))
                        yaw=blend(yaw,-1.2,ramp(3.37,0.81))
                    }
                    p.nap=ramp(doze,0.68)
                    p.belly=ramp(doze+0.7,0.87)
                    p.look=side*0.133*pulse(2.04,0.22,0.18,0.31)
                }else{
                    p.nap=ramp(i==1 ? 1.13:1.26,0.67)
                    // When the three nest together, Bai's mark sits above
                    // the group. Keep the cats' marks clear of her paws.
                    p.sleepMark=1-close
                    p.cuddle=hug
                    x=blend(x,center+(i==1 ? -35:35),hug)
                }
                if t>=wake {
                    // Roll over, get up, and walk apart before starting another activity.
                    let start=wake+0.13*Double(i)
                    let rise=ramp(start+0.48,0.55)
                    let leave=ramp(start+0.89,1.2)
                    p.belly*=1-ramp(start,0.5)
                    p.cuddle*=1-ramp(start,0.5)
                    p.nap*=1-rise
                    p.sleepMark*=1-rise
                    p.walk=pulse(start+0.9,0.32,0.53,0.34)*min(1,0.16+abs(slots[i]-x)/56)
                    x=blend(x,slots[i],leave)
                    h*=1-leave
                    yaw=blend(yaw,rest,leave)
                }
                if photoMotion {
                    // The photo sequence already turns through sitting,
                    // profile and standing poses. Hold the gait until the
                    // body reaches its mark, then settle into the nap.
                    let moving=p.walk>0.34
                    p.walk=moving ? max(0.6,p.walk):0
                    if moving && p.nap<0.001 {
                        let goingRight=dog && together && t>2.5
                        let outward=goingRight || targetX>slots[i]
                        yaw=(outward == (t<wake) ? 1:-1)*1.43
                    }
                }
            default: break
            }
            p.heading=side*yaw
            result.append(StagePet(pet:pet,x:x,up:h,pose:p))
        }
        return [result[0],result[2],result[1]]
    }
}

// Draw once per encounter. The previous roles survive mouse/keyboard interruptions.
struct IdleDirector {
    private enum Kind {case chase, play, curious, nap}
    private var previous:Kind?
    private var lastGame:Kind?
    private var repeats=0
    private var lastLeader = -1, lastRoute = -1, lastWatcher = -1, lastPattern = -1
    private var lastJoiner = -1
    private var settling = true
    private(set) var delay = Double.random(in:2.6...4.7)
    mutating func resetDelay(){delay=Double.random(in:2.6...4.7);settling=true}

    mutating func next(idle:Double,command:Int?=nil,photoTiming:Double=1)->FamilyScene {
        let photo=photoTiming>1
        // Use a quiet glance to settle after a mouse movement. Menu commands
        // keep their normal start time and the tempo already applied by the app.
        let extra=command == nil ? photoTiming-1:0
        defer {settling=false}
        let kind:Kind
        if let command, (3...5).contains(command) {
            kind = .chase
        } else if command==2 {
            return FamilyScene(action:.nap(together:true,wakeAfter:.infinity),photoMotion:photo)
        } else if command==nil && idle>=92 && previous != .nap {
            kind = .nap
        } else if command==nil && photo && settling {
            kind = .curious
        } else {
            // The longer the desk stays quiet, the more likely a nap becomes.
            let fatigue=min(1,max(0,(idle-7)/45))
            let sleepChance=previous == .nap ? 0 : 0.075+0.61*fatigue
            let glanceChance=previous == .curious ? 0 : (photo ? 0.37:0.17)
            let roll=Double.random(in:0..<1)
            if command==nil && roll<sleepChance {kind = .nap}
            else if command==nil && roll<sleepChance+glanceChance {kind = .curious}
            else {
                let repeatChance=repeats>=2 ? 0.0:0.31
                let runChance=lastGame == .chase ? repeatChance : (lastGame == .play ? 1-repeatChance:0.5)
                kind=Double.random(in:0..<1)<runChance ? .chase:.play
            }
        }
        previous=kind
        if kind == .play || kind == .chase {
            repeats=lastGame==kind ? repeats+1:1
            lastGame=kind
        }
        switch kind {
        case .chase:
            let leader=(0...2).filter{$0 != lastLeader}.randomElement()!
            let routes: [Int]
            switch command {
            case 3: routes=Array(0...3)
            case 4: routes=Array(4...6)
            case 5: routes=Array(7...9)
            default:
                // Give a just-used toy a rest and alternate with free runs.
                routes=(0...9).filter{ !((4...6).contains(lastRoute) && (4...6).contains($0)) && !(lastRoute>=7 && $0>=7) }
            }
            let route=routes.filter{$0 != lastRoute}.randomElement()!
            let joiner=(0...2).filter{$0 != leader && $0 != lastJoiner}.randomElement()!
            let order=[leader,3-leader-joiner,joiner]
            lastJoiner=joiner
            lastLeader=leader
            lastRoute=route
            return FamilyScene(action:.chase(order:order,route:route),rate:Double.random(in:0.78...0.90)/(1+0.35*extra),photoMotion:photo)
        case .play:
            let watcher=(0...2).filter{$0 != lastWatcher}.randomElement()!
            let pattern=(0...11).filter{$0/2 != lastPattern/2 || lastPattern<0}.randomElement()!
            lastWatcher=watcher
            lastPattern=pattern
            return FamilyScene(action:.play(watcher:watcher,pattern:pattern),rate:Double.random(in:0.81...0.94)/(1+0.50*extra),photoMotion:photo)
        case .curious:
            return FamilyScene(action:.curious(leader:Int.random(in:0...2),stretch:Bool.random()),rate:Double.random(in:0.72...0.97)/(1+0.35*extra),photoMotion:photo)
        case .nap:
            let wake:Double=idle>=52 ? .infinity:Double.random(in:18...39)
            return FamilyScene(action:.nap(together:Double.random(in:0..<1)<0.62,wakeAfter:wake),rate:Double.random(in:0.84...0.96),photoMotion:photo)
        }
    }
}
