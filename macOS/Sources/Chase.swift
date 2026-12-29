import AppKit

// Positions on the floor are in global AppKit coordinates. Only the size of
// a paw or a toy depends on the selected pet zoom.
struct Playfield {
    let rect:CGRect,origin:CGPoint,side:Double,zoom:Double
    var safe:CGRect {
        let dx=min(0.18*rect.width,111*zoom+10)
        let bottom=min(0.15*rect.height,42*zoom+10)
        let top=min(0.35*rect.height,174*zoom+10)
        return CGRect(x:rect.minX+dx,y:rect.minY+bottom,width:rect.width-2*dx,height:rect.height-top-bottom)
    }
    func slot(_ i:Int,_ stance:Stance?)->CGPoint {
        let x=StagePet.home(zoom)[i]+(stance?.offset[i] ?? 0)
        return CGPoint(x:origin.x+side*x*zoom,y:origin.y+(stance?.depth[i] ?? 0)*zoom)
    }
}

struct ToyFrame {
    let kind:ToyKind, position:CGPoint, angle:Double, lift:Double, alpha:Double
    var scaleFactor=1.0,shadow=1.0
}

private func clamp(_ x:Double,_ a:Double,_ b:Double)->Double { min(b,max(a,x)) }
private func mix(_ a:Double,_ b:Double,_ f:Double)->Double { a+(b-a)*f }
private func arc(_ a:Double,_ b:Double)->Double {
    atan2(sin(b-a),cos(b-a))
}
private func swivel(_ a:Double,_ b:Double,_ f:Double)->Double {
    a+atan2(sin(b-a),cos(b-a))*f
}
private func between(_ a:CGPoint,_ b:CGPoint,_ f:Double)->CGPoint {
    CGPoint(x:mix(a.x,b.x,f),y:mix(a.y,b.y,f))
}
private func length(_ a:CGPoint,_ b:CGPoint)->Double {hypot(a.x-b.x,a.y-b.y)}
private func face(_ a:CGPoint,_ b:CGPoint)->Double {atan2(b.x-a.x,a.y-b.y)}
private func inside(_ p:CGPoint,_ r:CGRect)->CGPoint {
    CGPoint(x:clamp(p.x,r.minX,r.maxX),y:clamp(p.y,r.minY,r.maxY))
}
private func easeInOut(_ t:Double)->Double {
    let f=clamp(t,0,1), edge=0.19
    if f<edge {return f*f/(2*edge*(1-edge))}
    if f>1-edge {return 1-(1-f)*(1-f)/(2*edge*(1-edge))}
    return (f-edge/2)/(1-edge)
}

// A run has a few destinations, with a separate approach, stop, and takeoff
// for each animal. The third pet can intercept the next pass directly.
private struct Beat {
    var point:CGPoint, time:Double, striker:Int, direction:Double
}
private struct Stop {
    let point:CGPoint, arrive:Double, leave:Double, angle:Double
    var hit:Double?=nil
}

struct Chase {
    let field:Playfield,order:[Int],variant:Int,entry:Stance?,exit:Stance?
    let duration:Double
    private let beats:[Beat], tracks:[[Stop]]
    private let kind:ToyKind?
    private let photoMotion:Bool
    init(field:Playfield,order:[Int],variant:Int,entry:Stance?,exit:Stance?,photoMotion:Bool=false) {
        self.photoMotion=photoMotion
        self.field=field;self.order=order;self.variant=variant;self.entry=entry;self.exit=exit
        let box=field.safe, z=field.zoom
        let home=order.map{field.slot($0,entry)}
        let dir:Double=home[0].x<box.midX ? 1:-1
        let up:Double=home[0].y<box.midY ? 1:-1
        let toy:ToyKind?=variant<4 ? nil:(variant<7 ? .ball:.feather)
        kind=toy
        let style=variant%3
        func landmark(_ x:Double,_ y:Double)->CGPoint {
            CGPoint(x:box.midX+dir*(x-0.5)*box.width, y:box.midY+up*(y-0.5)*box.height)
        }
        let scale=clamp(pow(hypot(box.width,box.height)/1500,0.45),0.86,1.38)
        let launch=toy==nil ? 0.12:0.83
        let firstReach=Pet(rawValue:order[0])!.ratio*55*z
        let kickoff=CGPoint(x:home[0].x+dir*firstReach,y:home[0].y)
        var stops=[Beat(point:kickoff,time:launch,striker:0,direction:dir)]
        func aim(_ x:Double,_ y:Double,_ seconds:Double,_ who:Int,_ direction:Double) {
            let pt=landmark(x,y)
            let d=length(stops.last!.point,pt)
            let minTime=0.60+1.42*d/hypot(box.width,box.height)
            let at=stops.last!.time+max(minTime,seconds*scale)
            stops.append(Beat(point:pt,time:at,striker:who,direction:dir*direction))
        }
        switch variant {
        case 0: aim(0.93,0.78,2.22,0,-1);aim(0.15,0.24,2.41,2,1);aim(0.73,0.13,1.58,1,-1)
        case 1: aim(0.88,0.26,2.12,0,-1);aim(0.68,0.92,1.48,1,-1);aim(0.08,0.62,2.37,2,1)
        case 2: aim(0.96,0.55,2.28,0,-1);aim(0.14,0.81,2.61,2,1)
        case 3: aim(0.79,0.91,2.24,0,-1);aim(0.43,0.18,1.67,1,1);aim(0.94,0.46,1.56,0,-1);aim(0.11,0.66,2.24,2,1)
        case 4: aim(0.76,0.83,2.76,1,-1);aim(0.18,0.24,2.77,2,1)
        case 5: aim(0.73,0.40,2.44,1,-1);aim(0.22,0.87,2.71,2,1);aim(0.78,0.18,2.63,0,-1)
        case 6: aim(0.84,0.68,2.71,1,-1);aim(0.26,0.13,2.82,2,1)
        case 7: aim(0.87,0.64,2.34,0,1);aim(0.58,0.91,1.56,1,-1);aim(0.11,0.20,2.14,2,-1)
        case 8: aim(0.76,0.29,2.00,1,1);aim(0.15,0.83,2.32,2,-1);aim(0.83,0.65,2.04,0,1)
        default: aim(0.90,0.88,2.65,0,1);aim(0.13,0.46,2.36,1,-1);aim(0.45,0.16,1.65,2,1)
        }
        beats=stops
        let finish=stops.last!.time+0.76+2.36*scale
        duration=finish
        let stagger=variant != 2
        let waits=[launch+(toy==nil ? 0:0.17),launch+(stagger ? 0.53+Double(style)*0.12:0.23),launch+(stagger ? 2.12+0.26*Double(style):0.40)]
        var paths=[[Stop]]()
        for k in 0..<3 {
            let i=order[k], pet=Pet(rawValue:i)!
            let reach=pet.ratio*55*z
            var trail=[Stop(point:home[k],arrive:0,leave:waits[k],angle:dir*1.42,hit:k==0 && toy != nil ? launch:nil)]
            for j in 1..<stops.count {
                let beat=stops[j], isFirst=beat.striker==k
                if j==1 && k==2 && stagger {continue}
                let amt=Double((k-beat.striker+3)%3)
                let at=beat.time+(isFirst ? -0.19:0.05+amt*0.14)
                let prior=trail.last!
                if at-prior.leave<0.62 && !isFirst {continue}
                var q=beat.point
                if isFirst && toy != nil {
                    q.x-=beat.direction*reach
                } else if !isFirst {
                    let spread=min(0.105*box.width,100*z+55)
                    q.x+=(box.midX>q.x ? 1:-1)*spread*amt
                    q.y+=(box.midY>q.y ? 1:-1)*(amt==1 ? 1.0:-0.42)*min(box.height*0.19,82*z+36)
                }
                q=inside(q,box)
                // If the return pass comes right back to the watcher, give
                // her a short intercept across the field before she catches it.
                if k==2 && j==2 && stagger && length(q,prior.point)<0.38*box.width && at-prior.leave>1.22 {
                    let cross=between(prior.point,stops[1].point,0.68)
                    let arrive=mix(prior.leave,at,0.47)
                    trail.append(Stop(point:inside(cross,box),arrive:arrive,leave:arrive+0.08,angle:face(cross,q)))
                }
                let yaw=isFirst ? beat.direction*1.43:face(q,beat.point)
                let dwell=isFirst ? (toy==nil ? 0.14:0.22):0.19+amt*0.18
                let leave=max(at+0.09,beat.time+dwell)+(j==stops.count-1 ? 0.13:0)
                trail.append(Stop(point:q,arrive:at,leave:leave,angle:yaw,hit:isFirst && toy != nil ? beat.time:nil))
            }
            let arrival=finish-0.08-0.18*Double((k+style)%3)
            trail.append(Stop(point:field.slot(i,exit),arrive:arrival,leave:finish,angle:0))
            paths.append(trail)
        }
        tracks=paths
    }

    private func toy(at t:Double)->ToyFrame? {
        guard let kind else {return nil}
        let ramp=FamilyScene.ramp, z=field.zoom
        let last=beats.last!, start=beats[0]
        let opacity=ramp((t-0.04)/0.21)*(1-ramp((t-last.time-0.10)/0.36))
        guard opacity>0 else {return nil}
        let j=beats.indices.dropLast().last(where:{t>=beats[$0].time}) ?? 0
        let a=beats[j], b=beats[j+1]
        let duration=b.time-a.time
        let u=clamp((t-a.time)/duration,0,1)
        if kind == .ball {
            // Reflect the normal velocity at the actual desktop edge. The tangential
            // component keeps moving; the ball loses energy at each impact.
            let wall=a.direction>0 ? field.rect.maxX-18*z-2:field.rect.minX+18*z+2
            let restitution=0.77
            let path=abs(wall-a.point.x)+abs(wall-b.point.x)/restitution
            let s=u*(1.43-0.43*u)
            let dist=path*s, after=dist-abs(wall-a.point.x)
            let x=wall+a.direction*(after>0 ? -after*restitution:after)
            let point=CGPoint(x:x,y:mix(a.point.y,b.point.y,s))
            // Rotate by ground travel, reversing the spin after the rebound.
            let angle=(point.x-start.point.x)/(17*z)
            var lift=0.0
            if t<start.time {
                let fall=clamp(t/0.53,0,1)
                lift=62*(1-fall*fall)+10*sin(.pi*clamp((t-0.53)/0.25,0,1))
            } else {
                for (on,len,high) in [(0.0,0.62,56.0),(0.62,0.37,20.0),(0.99,0.20,6.0)] {
                    let f=clamp((t-a.time-on)/len,0,1)
                    lift+=4*high*f*(1-f)
                }
            }
            // The tapping paw meets the ball just before it leaves the ground.
            for beat in beats {
                let paw=order[beat.striker]==0 ? 24.0:17.0
                lift=max(lift,paw*ramp((t-beat.time+0.16)/0.16)*(1-ramp((t-beat.time)/0.16)))
            }
            return ToyFrame(kind:kind,position:point,angle:angle,lift:lift,alpha:opacity)
        }
        // Flutter just beyond reach, hover, then snap away before the next pounce.
        let fly=easeInOut((u-0.035)/0.86)
        let delta=sin(.pi*fly)
        let bend=(j%2==0 ? 1.0:-1.0)*min(field.safe.height*0.19,120)
        var point=between(a.point,b.point,fly)
        point.y+=bend*delta+z*16*sin(11*t)*delta
        let out=atan2(a.point.y-b.point.y-bend*Double.pi,b.point.x-a.point.x)
        let incoming=atan2(a.point.y-b.point.y+bend*Double.pi,b.point.x-a.point.x)
        let from=a.direction>0 ? Double.pi:0.0
        let toward=b.direction>0 ? Double.pi:0.0
        let angle=out+arc(out,incoming)*fly+arc(out,from)*(1-ramp(u/0.18))
            + arc(incoming,toward)*ramp((u-0.81)/0.18)+0.12*sin(t*9)
        var lift=clamp(34+21*delta+9*sin(t*7)+4*sin(t*13),16,70)
        for beat in beats {
            let contact=ramp((t-beat.time+0.22)/0.19)*(1-ramp((t-beat.time)/0.16))
            lift=mix(lift,order[beat.striker]==0 ? 36:34,contact)
        }
        // Clearance follows the ribbon. The bell can still meet a paw near the Dock.
        let bottom=field.rect.minY+z*max(12,14-lift-93*sin(angle))
        let top=field.rect.maxY-z*(42+lift+max(0,93*sin(angle)))
        point.y=clamp(point.y,bottom,top)
        point.x=clamp(point.x,field.rect.minX+102*z,field.rect.maxX-102*z)
        return ToyFrame(kind:kind,position:point,angle:angle,lift:lift,alpha:opacity)
    }

    private func lane(_ k:Int,_ j:Int,_ t:Double)->(CGPoint,Double,Double,Double,Double,Double) {
        let a=tracks[k][j], b=tracks[k][j+1]
        let duration=b.arrive-a.leave
        let v=clamp((t-a.leave)/duration,0,1)
        let u=easeInOut(v)
        let dx=b.point.x-a.point.x, dy=b.point.y-a.point.y
        let d=max(1,hypot(dx,dy))
        let sign=(variant+j+k)%2==0 ? 1.0:-1.0
        let bend=sign*min(d*0.34,field.safe.height*(k==1 ? 0.32:0.21))
        var control=between(a.point,b.point,0.5)
        control.x-=dy/d*bend;control.y+=dx/d*bend
        control=inside(control,field.safe)
        let l=between(a.point,control,u), r=between(control,b.point,u)
        let p=between(l,r,u)
        let leg=face(l,r)
        let walk=FamilyScene.ramp((t-a.leave)/0.18)*FamilyScene.ramp((b.arrive-t)/0.22)
        let pace=clamp(d/duration/(380*field.zoom+160),0.4,1)
        return (p,leg,walk,pace,face(a.point,control),face(control,b.point))
    }

    func sample(t:Double,clock:Double)->(pets:[StagePet],toy:ToyFrame?) {
        let ramp=FamilyScene.ramp, origin=field.origin, side=field.side, z=field.zoom
        let prop=toy(at:t)
        var result=[StagePet]()
        for k in 0...2 {
            let i=order[k], pet=Pet(rawValue:i)!, n=Double(i)
            let track=tracks[k], last=track.count-1
            let j=track.lastIndex(where:{$0.arrive<=t}) ?? 0
            let stop=track[j]
            let rest=side*(-0.85-0.09*sin(clock*1.55+n))
            let time=clock+n*0.93
            var p=Pose(t:time,heading:stop.angle)
            var pt=stop.point
            if j==0 {
                if k==0 {
                    p.heading=swivel(rest,stop.angle,ramp(t/(kind==nil ? 0.31:0.46)))
                } else {
                    let gaze:Double
                    if let prop {gaze=prop.position.x}
                    else {
                        let leader=tracks[0]
                        let index=min(leader.count-2,leader.lastIndex(where:{$0.arrive<=t-0.1}) ?? 0)
                        gaze=lane(0,index,t-0.1).0.x
                    }
                    p=Watching.pose(pet:pet,t:t,clock:clock,side:side,wait:stop.leave,relativeX:(gaze-pt.x)*side/z,late:k==2)
                    // A runner may cross to the other side of the pointer.
                    let look=atan2(gaze-pt.x,90)
                    p.heading=swivel(p.heading,look,0.65*ramp((t-0.36)/0.32))
                }
                entry?.glance(&p,pet:i,weight:1-ramp(t/0.42),side:side)
            }
            if j==last {
                p.heading=rest
                exit?.glance(&p,pet:i,weight:1,side:side)
            } else if t>=stop.leave {
                let next=track[j+1], elapsed=t-stop.leave, left=next.arrive-t
                let (point,angle,walk,speed,outgoing,incoming)=lane(k,j,t)
                let turn=min(0.34,(next.arrive-stop.leave)*0.455)
                let push=ramp(elapsed/turn), brake=ramp(left/turn)
                var end=Pose(heading:j+1==last ? rest:next.angle)
                if j+1==last {exit?.glance(&end,pet:i,weight:1,side:side)}
                // Pick a turn direction from the fixed end tangents once. A live
                // tangent can cross the back axis half way through a hairpin.
                let reference=j==0 && k>0 ? 0:stop.angle
                let into=outgoing+arc(outgoing,reference)+arc(reference,p.heading)
                let toRun=mix(into,swivel(outgoing,angle,1),push)
                let anchor=j+1==last ? end.heading-rest-side*0.85:next.angle
                let toRest=incoming+arc(incoming,anchor)+arc(anchor,end.heading)
                p.heading=push<1 ? toRun:mix(toRest,swivel(incoming,angle,1),brake)
                p.walk=walk
                p.run=walk*speed
                p.stride=(pet.dog ? 19.2:22.7)*(0.76+0.43*speed)*elapsed+2.19*n+Double(j)
                p.duck=max(p.duck,(pet.dog ? 0.42:0.38))*(1-push)
                p.look=p.look*(1-push)+end.look*(1-brake)+walk*(0.055*sin(p.stride)+0.11*sin(angle))
                p.watch=p.watch*(1-push)+end.watch*(1-brake)+walk*0.17*sin(angle)
                if photoMotion {
                    // Let the drawings turn into the lane once. Keep each
                    // runner on its feet until the last stop.
                    p.stretch=0
                    p.walk=max(0.42,walk)
                    p.heading=angle
                }
                pt=point
                pt.y+=z*walk*((pet.dog ? 1.6:2.5)*pow(max(0,sin(p.stride)),2)+5.1*(1-ramp((elapsed-0.15)/0.20)))
            } else {
                let load=ramp((t-stop.leave+0.19)/0.19)*ramp(t/0.10)
                p.duck=max(p.duck,(pet.dog ? 0.42:0.38)*load)
                if let hit=stop.hit {
                    let stroke=ramp((t-hit+0.175)/0.17)*(1-ramp((t-hit-0.018)/0.185))
                    p.bat=stroke
                    p.look+=0.14*sin(p.heading)*stroke
                    if kind == .feather {pt.y+=z*(pet.dog ? 12:19)*stroke}
                }
                if photoMotion && (j>0 || t>0.28 && stop.hit != nil) {
                    p.stretch=0
                    p.walk=0.42
                    if let hit=stop.hit {
                        p.huntSide=sin(stop.angle)>0 ? 1:-1
                        let touching=t>=hit-0.08 && t<min(stop.leave-0.09,hit+0.12)
                        p.huntCell=kind == .feather ? (touching ? 10:8):(touching ? 9:2)
                    }
                }
            }
            let x=(pt.x-origin.x)*side/z, up=(pt.y-origin.y)/z
            result.append(StagePet(pet:pet,x:x,up:up,pose:p))
        }
        result.sort{$0.up>$1.up}
        return (result,prop)
    }
}

struct Watching {
    static func pose(pet:Pet,t:Double,clock:Double,side:Double,wait:Double,relativeX:Double,late:Bool) -> Pose {
        func ramp(_ start:Double,_ span:Double) -> Double {
            let u=min(1,max(0,(t-start)/span))
            return u*u*(3-2*u)
        }
        let i=Double(pet.rawValue)
        let rest = -0.85-0.09*sin(clock*1.55+i)
        var p=Pose(t:clock+0.93*i)

        // The muzzle turns first. Keep the shoulders quieter than the gaze as runners pass.
        let start = late ? 0.27+0.035*i : 0.09
        let notice = ramp(start,0.19)
        let pivot = ramp(start+0.09,late ? 0.53:0.38)
        let aim = relativeX/hypot(relativeX,72)
        let face = 0.53*aim + 0.37*(1-i)
        p.heading=side*(rest+(face-rest)*pivot)
        p.watch=side*aim*(0.98*notice-0.22*pivot)

        // Cock the head, lean in once as the second pet takes off, then settle.
        let tilt = notice*(1-ramp(start+0.42,0.36))
        let peek = late ? ramp(1.04,0.27)*(1-ramp(1.48,0.39)) : 0
        let load = ramp(wait-(late ? 0.32:0.24),late ? 0.32:0.24)
        p.look=side*aim*(-0.16*tilt+0.21*peek+0.07*load)
        p.duck=0.09*peek+0.36*load
        p.stretch=0
        return p
    }
}
