import Foundation

// Positions are global AppKit points. The toy's position is its shadow;
// the pets reach for the bell, which is drawn 16 + lift units above it.
struct MousePlay {
    private struct Player {
        let pet:Pet
        var pos:CGPoint
        var velocity=CGPoint.zero
        var heading=Double.nan, stride=0.0, bearing=Double.nan
    }
    private struct Pounce {
        let start:Double, from:CGPoint, to:CGPoint, side:Double
        let entry:CGPoint
        let windup:Double, flight:Double, height:Double
        var touched=false
    }
    private var players:[Player]
    private var lead:Int, side=1.0, turn:[Int]
    private var lastCursor:CGPoint?, drift=CGPoint.zero
    private var angle=Double.nan, moved:Double, clickedAt = -Double.infinity
    private var jump:Pounce?, heldAt:CGPoint?, caughtAt = -Double.infinity
    private var ready:Double

    init(pets:[Pet], positions:[CGPoint], start:Double) {
        players=zip(pets,positions).map {Player(pet:$0,pos:$1)}
        turn=players.indices.shuffled()
        lead=turn.popLast() ?? 0
        ready=start+0.20
        moved=start
    }

    private func bounded(_ p:CGPoint,_ box:CGRect,_ x:Double,_ y:Double)->CGPoint {
        let dx=min(x,box.width/2),dy=min(y,box.height/2)
        return CGPoint(x:min(box.maxX-dx,max(box.minX+dx,p.x)),y:min(box.maxY-dy,max(box.minY+dy,p.y)))
    }
    private func distance(_ a:CGPoint,_ b:CGPoint)->Double {hypot(a.x-b.x,a.y-b.y)}
    private func ramp(_ v:Double)->Double {
        let u=max(0,min(1,v))
        return u*u*(3-2*u)
    }
    private func turnToward(_ from:Double,_ to:Double,_ weight:Double)->Double {
        guard from.isFinite else {return to}
        return from+atan2(sin(to-from),cos(to-from))*weight
    }
    private func room(_ p:CGPoint,_ i:Int,_ box:CGRect,_ z:Double)->CGPoint {
        let f=z*players[i].pet.ratio
        return bounded(p,box,68*f,59*f)
    }

    // Reserve the approach lane. The others keep their previous view of the
    // feather until another spot offers considerably more room near an edge.
    private mutating func spectators(_ bell:CGPoint,_ approach:CGPoint,_ box:CGRect,_ z:Double)->[CGPoint] {
        var targets=Array(repeating:approach,count:players.count)
        var reserved=[approach, bell]
        for i in players.indices where i != lead {
            let preferred=players[i].bearing.isFinite ? players[i].bearing :
                atan2(players[i].pos.y-bell.y,players[i].pos.x-bell.x)
            var best = -Double.infinity
            for k in 0..<16 {
                let a=Double(k)*Double.pi/8
                let r=(players[i].pet.dog ? 228.0:207.0)*z
                let pt=CGPoint(x:bell.x+cos(a)*r,y:bell.y+sin(a)*r)
                let q=room(pt,i,box,z)
                var clearance=151.0
                for other in reserved {clearance=min(clearance,distance(q,other)/z)}
                let score=clearance+26*cos(preferred-a)-0.23*distance(q,pt)/z
                if score>best {
                    best=score
                    targets[i]=q
                    players[i].bearing=a
                }
            }
            reserved.append(targets[i])
        }
        return targets
    }

    // Give the jumper priority. Project only by the remaining overlap, so
    // someone stepping across a sibling's path can slide past on either side.
    private mutating func spaceOut(_ box:CGRect,_ z:Double) {
        guard players.count>1 else {return}
        for _ in 0..<4 {
            var crowded=false
            for i in players.indices where i != lead {
                for j in players.indices where j==lead || j<i {
                    let a=players[i].pos,b=players[j].pos
                    let gap=44*z*(players[i].pet.ratio+players[j].pet.ratio)
                    let d=distance(a,b)
                    guard d<gap-0.1 else {continue}
                    crowded=true
                    let nx=d>0.01 ? (a.x-b.x)/d : (a.x<box.midX ? 1.0 : -1.0)
                    let ny=d>0.01 ? (a.y-b.y)/d : 0
                    let shift=(gap-d)*(j==lead ? 1:0.5)
                    players[i].pos=room(CGPoint(x:a.x+nx*shift,y:a.y+ny*shift),i,box,z)
                    if j != lead {
                        players[j].pos=room(CGPoint(x:b.x-nx*shift,y:b.y-ny*shift),j,box,z)
                    }
                }
            }
            if !crowded {break}
        }
    }

    mutating func sample(t:Double, dt:Double, cursor:CGPoint, visible:CGRect, zoom:Double, clicked:Bool)
        -> (pets:[StagePet], toy:ToyFrame?, caught:Pet?) {
        guard !players.isEmpty else {return ([],nil,nil)}
        let h=min(0.09,max(0.001,dt)), z=max(0.1,zoom)
        let last=lastCursor ?? cursor, travel=distance(cursor,last)
        let blend=1-exp(-h*16)
        drift.x+=((cursor.x-last.x)/h-drift.x)*blend
        drift.y+=((cursor.y-last.y)/h-drift.y)*blend
        let speed=hypot(drift.x,drift.y)
        if clicked {clickedAt=t}
        if travel>max(0.35,55*h) {moved=t}
        if let held=heldAt, clicked || distance(cursor,held)>max(8,19*z) {
            heldAt=nil
            jump=nil
            if turn.isEmpty {
                turn=players.indices.shuffled()
                if turn.count>1 && turn.last==lead {turn.swapAt(0,turn.count-1)}
            }
            lead=turn.removeLast()
            for i in players.indices {players[i].bearing = .nan}
            ready=t+0.13
        }
        let actor=players[lead],pet=actor.pet,f=pet.ratio*z
        if lastCursor==nil || abs(cursor.x-actor.pos.x)>135*f {
            side=cursor.x>=actor.pos.x ? 1 : -1
        }
        if cursor.x<visible.minX+145*f {side = -1}
        if cursor.x>visible.maxX-145*f {side = 1}
        lastCursor=cursor
        let clickAge=t-clickedAt
        let flick=sin(.pi*min(1,clickAge/0.32))
        let flutter=ramp((speed-24)/260)
        let sway=heldAt==nil ? 1.0 : 1-ramp((t-caughtAt)/0.55)
        let rest=(side>0 ? Double.pi:0)+0.16*sway*sin(6*t)+0.47*flick
        let aim=turnToward(rest,atan2(-drift.y,drift.x),flutter)
        angle=turnToward(angle,aim,1-exp(-h*15))
        let grip=ramp((t-caughtAt)/0.09)*(1-ramp((t-caughtAt-0.2)/0.28))
        let lift=32+10*flutter+3*sin(t*6)+12*flick-12*grip
        let lag=min(0.026,40*z/max(1,speed))
        var bell=CGPoint(x:cursor.x-lag*drift.x,y:cursor.y-lag*drift.y+z*(-21+3*sway*sin(8*t)+21*flick-10*grip))
        // Keep the whole ribbon visible, including when its tip trails upward.
        let pad=29*z, tail=87*z, dx=tail*cos(angle), dy=tail*sin(angle)
        bell.x=min(visible.maxX-pad+min(0,dx),max(visible.minX+pad+max(0,dx),bell.x))
        bell.y=min(visible.maxY-max(63*f,pad+max(0,dy)),max(visible.minY+max(79*f,pad-min(0,dy)),bell.y))
        let toy=ToyFrame(kind:.feather,position:CGPoint(x:bell.x,y:bell.y-z*(16+lift)),angle:angle,lift:lift,alpha:1)
        let charge=(pet.dog ? 0.18 : pet == .liu ? 0.21:0.27)
        let reach=55*f
        let perch=CGPoint(x:bell.x-side*reach,y:bell.y-12*f)
        var approach=room(CGPoint(x:perch.x-side*95*z,y:perch.y-29*z),lead,visible,z)
        if heldAt != nil {approach=room(perch,lead,visible,z)}
        let near=distance(actor.pos,approach)<max(30,60*z)
        if jump==nil && heldAt==nil && t>=ready && near && (t-moved>0.13 || clickAge<0.12) {
            jump=Pounce(start:t,from:actor.pos,to:room(perch,lead,visible,z),side:side,entry:actor.velocity,
                        windup:clickAge<0.12 ? 0.10:charge,flight:pet.dog ? 0.32:0.37,
                        height:z*(pet.dog ? 31:pet == .liu ? 53:44))
        }
        var caught:Pet?
        var load=0.0,bat=0.0,land=0.0
        var targets=spectators(bell,approach,visible,z)
        if var leap=jump {
            let age=t-leap.start, u=(age-leap.windup)/leap.flight
            let v=min(1,max(0,u)), p=ramp(v/0.86)
            load=ramp(age/leap.windup)*(1-ramp(v/0.31))
            bat=ramp((u-0.21)/0.44)*(1-ramp((u-0.96)/0.46))
            land=ramp((u-0.93)/0.17)*(1-ramp((u-1.10)/0.40))
            var q=CGPoint(x:leap.from.x+(leap.to.x-leap.from.x)*p,y:leap.from.y+(leap.to.y-leap.from.y)*p)
            // Carry the last step into the crouch, then release from rest.
            let settle=min(0.12,leap.windup), elapsed=min(settle,max(0,age))
            let carry=elapsed*(1-0.5*elapsed/settle)*(1-p)
            q.x+=leap.entry.x*carry
            q.y+=leap.entry.y*carry
            q.y+=4*leap.height*v*(1-v)-6*f*(load+land)
            if u>=0.86 && !leap.touched {
                leap.touched=true
                let paw=CGPoint(x:q.x+leap.side*reach,y:q.y+12*f)
                if distance(paw,bell)<max(16,39*z) {
                    heldAt=cursor
                    caughtAt=t
                    caught=pet
                }
            }
            targets[lead]=q
            jump=leap
            if u>=1.5 {
                jump=nil
                ready=t+0.16
            }
        }
        // Scale chase speed and step cadence together. Feather input stays
        // on the pointer's own clock, even during turns and landings.
        let tempo=0.83
        let scale=min(2.65,max(0.85,hypot(visible.width,visible.height)/1650))
        for i in players.indices {
            var a=players[i]
            let front=i==lead, goal=targets[i], dist=distance(goal,a.pos)
            if front && jump != nil {
                a.pos=goal
                a.velocity = .zero
            } else {
                let pace=front ? 1.0 : (a.pet == .fan ? 0.62:0.78)
                // Leave room for a long crossing on wide displays, easing
                // back to the normal cap for local pointer movements.
                let travelScale=min(scale,2.15+0.50*ramp((dist-400)/600))
                let limit=(a.pet.dog ? 785.0:850.0)*travelScale*pace*tempo
                let rate=min(limit/max(1,dist),pace*7.0)
                let k=1-exp(-h*pace*17)
                a.velocity.x+=((goal.x-a.pos.x)*rate-a.velocity.x)*k
                a.velocity.y+=((goal.y-a.pos.y)*rate-a.velocity.y)*k
                a.pos.x+=h*a.velocity.x
                a.pos.y+=h*a.velocity.y
            }
            a.pos=room(a.pos,i,visible,z)
            players[i]=a
        }
        spaceOut(visible,z)
        var marks=[StagePet]()
        for i in players.indices {
            var a=players[i]
            let front=i==lead, pace=hypot(a.velocity.x,a.velocity.y)/tempo
            let walk=ramp((pace-9)/110), run=walk*ramp(pace/480)
            let gaze=(bell.x-a.pos.x)/hypot(43*z,bell.x-a.pos.x)
            let face=front ? (jump?.side ?? side)*1.41 : gaze*1.29
            let aim=turnToward(face,atan2(a.velocity.x,-a.velocity.y),walk)
            a.heading=turnToward(a.heading,aim,1-exp(-h*11.8))
            a.stride+=h*tempo*(a.pet.dog ? 14:16)*(0.75+0.88*run)
            var pose=Pose(t:t+0.93*Double(a.pet.rawValue),walk:walk,stride:a.stride,heading:a.heading,run:run)
            pose.watch=gaze*(1-walk)*(front ? 0.30:0.81)
            pose.look=gaze*(0.1+0.08*sin(4*pose.t))*(1-walk)
            pose.bat=front ? max(bat,0.75*grip):0.46*flick
            pose.stretch=0
            pose.duck=front ? max(0.55*load,0.42*land):0.14*grip
            players[i]=a
            marks.append(StagePet(pet:a.pet,x:a.pos.x,up:a.pos.y,pose:pose))
        }
        return (marks,toy,caught)
    }
}
