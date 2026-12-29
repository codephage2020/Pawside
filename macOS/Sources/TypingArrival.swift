import Foundation

// The previous pose survives changes in activity. Walk to an unobstructed seat
// or ease into the last safe part of that path when the editor is in the way.
struct TypingArrival {
    let source:CGPoint
    let pose:Pose
    private var origin:CGPoint?
    private var onFoot=false
    private var duration=0.32
    private var departure=0.0

    init(source:CGPoint,pose:Pose){self.source=source;self.pose=pose}

    mutating func sample(age:Double,seat:TypingGroup.Seat,to:CGPoint,space:TypingSpace,
                         target:inout Pose,alpha:inout Double)->CGPoint {
        let radius=72*seat.scale
        func canvas(_ p:CGPoint)->CGRect {
            CGRect(x:p.x-radius,y:p.y-radius,width:2*radius,height:2*radius)
        }
        func clear(_ p:CGPoint)->Bool { space.allows(canvas(p).union(canvas(to))) }
        if origin==nil {
            let distance=hypot(to.x-source.x,to.y-source.y)
            onFoot=distance<355 && clear(source)
            if onFoot {
                origin=source
                duration=min(0.56,0.26+distance/950)
            } else {
                // Leave a clear, distant position gently. Never linger on a
                // caret, input box or newly discovered candidate list.
                if space.allows(canvas(source)) {departure=0.115}
                let offset=seat.scale*(19+12*seat.seed)
                let dx=min(offset,max(-offset,source.x-to.x))
                let beside=CGPoint(x:to.x+dx,y:to.y)
                origin=clear(beside) ? beside:to
                duration=0.29+0.07*seat.seed
            }
        }
        if departure>0 && age<departure && space.allows(canvas(source)) {
            alpha=1-FamilyScene.ramp(age/departure)
            target=pose
            return source
        }
        if !onFoot {alpha=min(alpha,FamilyScene.ramp((age-departure)/0.205))}
        let from=origin ?? to
        let elapsed=max(0,age-departure-0.046*seat.seed)
        let u=FamilyScene.ramp(elapsed/duration)
        let p=CGPoint(x:from.x+(to.x-from.x)*u,y:from.y+(to.y-from.y)*u)
        if !clear(p) {origin=to;onFoot=false;return to}
        if onFoot && u<1 {alpha=1}
        let w=1-FamilyScene.ramp(elapsed/(onFoot ? duration:0.29))
        let step=sin(.pi*u)*min(1,hypot(from.x-to.x,from.y-to.y)/58)
        let oldHeading=pose.heading.isFinite ? pose.heading:target.heading
        let turn=atan2(sin(oldHeading-target.heading),cos(oldHeading-target.heading))
        target.heading+=turn*w
        target.look+=(pose.look-target.look)*w
        target.nap+=(pose.nap-target.nap)*w
        target.belly=pose.belly*(1-FamilyScene.ramp(elapsed/0.21))
        target.cuddle+=(pose.cuddle-target.cuddle)*w
        target.watch+=(pose.watch-target.watch)*w
        target.duck+=(pose.duck-target.duck)*w
        target.typing+=(pose.typing-target.typing)*w
        target.stride=pose.stride+elapsed*14
        target.walk=(pose.walk*w+step*(1-w)*0.85)*(1-target.nap)*(1-target.typing)
        target.run=pose.run*w
        return p
    }
}
