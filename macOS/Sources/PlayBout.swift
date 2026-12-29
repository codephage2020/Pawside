import Foundation

struct PlayBout {
    private enum Move { case tap, fake, miss }
    private enum Ending { case nuzzle, glance, leave }
    private static let endings:[Ending] = [
        .nuzzle, .glance, .glance, .leave, .leave, .nuzzle,
        .nuzzle, .glance, .glance, .leave, .leave, .nuzzle
    ]
    private static let travel = 0.94
    // The time marks full extension. Odd variants give the other pet first turn.
    private typealias Beat = (at:Double, first:Bool, move:Move, reach:Double)
    private static let rounds:[[Beat]] = [
        [(1.37,true,.tap,0.26),(2.25,false,.tap,0.22),(3.22,true,.tap,0.22),(4.01,false,.tap,0.25)],
        [(1.40,true,.fake,0.22),(2.04,true,.tap,0.19),(3.09,false,.miss,0.26),(3.85,false,.tap,0.21)],
        [(1.57,true,.tap,0.30),(2.92,false,.tap,0.28),(3.72,false,.tap,0.19)],
        [(1.29,true,.miss,0.21),(1.98,false,.tap,0.20),(2.81,true,.fake,0.18),(3.45,false,.tap,0.20),(4.10,true,.tap,0.19)],
        [(1.55,true,.tap,0.32),(2.38,false,.fake,0.26),(3.67,false,.tap,0.31)],
        [(1.34,true,.tap,0.23),(2.10,true,.miss,0.20),(2.83,false,.tap,0.22),(3.48,true,.tap,0.19),(4.15,false,.tap,0.18)]
    ]

    static func length(_ variant:Int) -> Double {
        // The last recoil ends after 0.45 s and the spectator's gaze settles at 0.47 s.
        guard endings[variant] == .leave else {return 6.4}
        return rounds[variant/2].last!.at + 0.47 + travel
    }

    static func sample(t:Double,clock:Double,side:Double,zoom:Double,spectator:Int,variant:Int,photoMotion:Bool=false) -> [StagePet] {
        func ramp(_ start:Double,_ length:Double)->Double {
            let u=min(1,max(0,(t-start)/length))
            return u*u*(3-2*u)
        }
        func pulse(_ at:Double,_ rise:Double,_ hold:Double,_ fall:Double)->Double {
            ramp(at-rise,rise)*(1-ramp(at+hold,fall))
        }

        let left = spectator==0 ? 1:0, right = spectator==2 ? 1:2
        let beats = rounds[variant/2]
        let slots = StagePet.home(zoom)
        let places = [[77.0,212,307],[89,327,214],[89,222,329]][spectator]
        let ending=endings[variant], last=beats.last!
        let lastPlayer=last.first == (variant%2==0) ? left:right
        let ready = ramp(0,travel)*ramp(length(variant),-travel)
        let crossing = 4*ready*(1-ready)
        let nuzzle = ending == .nuzzle ? pulse(4.98,0.44,0.14,0.39):0
        var bat=[0.0,0,0], duck=bat, crouch=bat, dodge=bat
        var gaze=0.0, surprise=0.0, front=left
        for beat in beats {
            let a = beat.first == (variant%2==0) ? left:right
            let b = a==left ? right:left
            let sign = a==left ? -1.0:1.0
            let at=beat.at, reach=beat.reach
            let fake=beat.move == .fake, miss=beat.move == .miss
            let stroke=pulse(at,reach,fake ? 0.10:0.07,fake ? 0.23:0.31)
            if stroke>0 {front=a}
            bat[a] = max(bat[a],stroke*(fake ? 0.52:1))
            crouch[a] = max(crouch[a],pulse(at-reach-0.045,0.14,0,0.17))
            let recoil=pulse(at+(miss ? -0.05:0.035),miss ? 0.22:0.14,0.065,0.35)
            duck[b] = max(duck[b],recoil*(fake ? 0.22:1))
            if miss {dodge[b]=recoil}
            surprise=max(surprise,recoil*(fake ? 0.4:1))
            // Follow the raised paw with a slight delay, then glance at the recipient.
            gaze += sign*(pulse(at-0.10,reach,0,0.21)-pulse(at+0.16,0.20,0.03,0.28))
        }

        var result=[StagePet]()
        for pet in Pet.allCases {
            let i=pet.rawValue, watching=i==spectator, dog=pet.dog
            let dir=i==left ? 1.0 : -1.0
            let time=clock+Double(i)*0.93
            let rest = -0.85-0.09*sin(clock*1.55+Double(i))
            let face = watching ? (i==0 ? 0.96 : -0.94) : dir*1.44
            var yaw=rest+(face-rest)*ready
            var x=slots[i]+(places[i]-slots[i])*ready
            var up=0.0
            let strideTime=photoMotion ? t+Double(i)*0.93:time
            var p=Pose(t:time,stride:(strideTime*(dog ? 8.9:10.2)).truncatingRemainder(dividingBy:2 * .pi))
            p.walk=min(0.98,0.19+abs(slots[i]-places[i])*0.012)*crossing
            if watching {
                if i==1 {
                    // The Bengal bounds behind the Siamese on her way to the sidelines.
                    up=45*crossing*(1.54-0.54*crossing)
                    if t<1 {yaw+=2.2*crossing} else {yaw-=0.43*crossing}
                }
                p.watch=side*(0.52*gaze+0.18*nuzzle)
                p.look=side*(0.14*sin(3*t)*ready+0.06*gaze)
                yaw+=gaze*0.1
                up+=1.65*surprise
            } else {
                p.bat=bat[i]
                p.duck=duck[i]
                p.stretch=0.24*crouch[i]+(dog ? 0.86:0)*nuzzle
                if i==2 && spectator==1 {p.stretch+=0.50*crossing}
                p.look=side*dir*(0.075*sin(t*3.2)*ready+0.14*bat[i]+(0.08+0.13*sin((t-4.95)*12))*nuzzle)
                let lean=[5.1,2.0,3.8][spectator]
                x+=dir*((dog ? 10:9)*bat[i]-3.6*crouch[i]-10*dodge[i]+lean*nuzzle)
                if !dog {
                    up=(left==0 ? 9.0:0)*bat[i]+4*dodge[i]
                }
                if ending == .glance {
                    // The recipient steps back first. The other follows their gaze.
                    let delay = i==lastPlayer ? 0.18:0.0
                    let start = last.at+0.29+delay
                    let step = ramp(start,0.34)
                    let glance = ramp(start+0.06,0.43)
                    x -= dir*(dog ? 9:7)*step*ready
                    yaw -= dir*1.15*glance*ready
                    p.watch = -side*dir*0.36*glance*ready
                    p.look += side*dir*0.20*glance*ready
                    p.walk = max(p.walk,0.48*4*step*(1-step))
                    up += (dog ? 1.5:3)*4*step*(1-step)
                }
            }
            if photoMotion {
                // Keep the observer facing the pair. Both players hold their
                // ground between swats and carry their weight on the same side.
                let crossingStage=abs(slots[i]-places[i])>60
                p.walk=crossingStage && crossing>0.28 ? max(0.6,crossing):0
                p.stretch=0
                if watching {
                    p.look=0
                    p.watch=side*(i==0 ? 0.58:-0.58)*ready
                    if p.walk>0 {yaw=t<1 ? 1.45:-1.45}
                } else if ready>0.68 {
                    p.huntSide=side*dir
                    if bat[i]>0.61 {p.huntCell=9}            // outstretched paw
                    else if bat[i]>0.08 || crouch[i]>0.30 {p.huntCell=2}
                    else if duck[i]>0.33 {p.huntCell=1}
                    else if nuzzle>0.22 {p.huntCell=7}
                    else {p.huntCell=0}
                } else if p.walk>0 {
                    yaw=t<1 ? -1.45:1.45
                } else {
                    p.watch=side*dir*ready
                    p.look=0
                }
            }
            p.heading=side*yaw
            result.append(StagePet(pet:pet,x:x,up:up,pose:p))
        }
        return [result[spectator],result[front==left ? right:left],result[front]]
    }
}
