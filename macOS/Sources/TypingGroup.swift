import Foundation

// One cast and one footprint per stretch of writing, including IME selection.
struct TypingGroup {
    enum Role {case type,watch,rest}
    struct Seat {
        let pet:Pet
        let role:Role
        let scale,depth,toward,seed,lag:Double
        var center:CGPoint
        let dozeAt:Double
        let cuddling:Bool

        func pose(at clock:Double, age:Double, motion:KeyMotion)->Pose {
            let time=clock+Double(pet.rawValue)*0.93
            let keys=motion.sample(clock-lag)
            switch role {
            case .type:
                let angle=(1-0.92*keys.level)*0.18*sin(1.63*time+seed*5)
                let mirror=seed<0.5
                return Pose(t:time,look:0.054*sin(time*2.4+seed*4),heading:angle,
                            typing:keys.level,pawL:mirror ? keys.right:keys.left,pawR:mirror ? keys.left:keys.right,
                            keySide:mirror ? -keys.side:keys.side)
            case .watch:
                let peek=TypingPoses.watch(pet,time:time,toward:toward,interest:keys.level,seed:seed,age:age)
                guard age>dozeAt else {return peek}
                // Some onlookers gradually nod off during a long paragraph.
                let elapsed=age-dozeAt
                var p=TypingPoses.rest(pet,time:time,toward:toward,seed:seed,age:elapsed)
                let blend=FamilyScene.ramp(elapsed/0.65)
                p.heading=peek.heading+(p.heading-peek.heading)*blend
                p.watch=peek.watch+(p.watch-peek.watch)*blend
                p.look=peek.look+(p.look-peek.look)*blend
                p.duck=peek.duck*(1-blend)
                return p
            case .rest:
                if cuddling {
                    var p=Pose(t:time,nap:1,heading:toward * .pi/2)
                    p.cuddle=1
                    return p
                }
                return TypingPoses.rest(pet,time:time,toward:toward,seed:seed,age:age)
            }
        }
    }

    let start:Double
    let lead:Pet
    let seats:[Seat]
    let size:CGSize

    init(pets:[Pet],zoom:Double,start:Double,previous:Pet?,approach:[Pet]?=nil) {
        self.start=start
        // Everyone gets turns, with no consecutive leads in a trio.
        let primary=pets.filter{$0 != previous}.randomElement() ?? pets[0]
        lead=primary
        var cast:[(pet:Pet,role:Role)]=[(primary,.type)]
        if pets.count==3 {
            let others=pets.filter{$0 != primary}.shuffled()
            let pair:[Role]
            switch Int.random(in:0..<(previous == nil ? 72:100)) {
            case 0..<42: pair=[.watch,.rest]
            case 42..<60: pair=[.watch,.watch]
            case 60..<72: pair=[.rest,.rest]
            case 72..<86: pair=[.type,.watch]
            case 86..<95: pair=[.type,.rest]
            default: pair=[.type,.type]
            }
            for (pet,role) in zip(others,pair) {cast.append((pet,role))}
        } else if pets.count > 1 {
            for pet in pets where pet != primary {
                cast.append((pet, cast.count.isMultiple(of: 2) ? .rest : .watch))
            }
        }
        if cast.count > 1 {
            // Keep left-to-right order when the pets are already on the move.
            // Their jobs and the depth of each seat are still drawn afresh.
            if let approach {
                cast.sort{(approach.firstIndex(of:$0.pet) ?? 0)<(approach.firstIndex(of:$1.pet) ?? 0)}
            } else {cast.shuffle()}
        }
        // If both cats nap beside Bai, keep their familiar curled-up pose.
        let pairNap=cast.count == 3 && primary.dog && cast.filter{$0.role == .rest}.count==2
        if pairNap && cast[1].pet.dog {cast.swapAt(1,Bool.random() ? 0:2)}
        let catDepth=Double.random(in:31...44)*zoom
        let front=(!pairNap && Int.random(in:0..<4)==0) ? cast.randomElement()!.pet:primary
        let back=cast.filter{$0.pet != front}.randomElement()?.pet
        var row=[Seat]()
        var bounds=CGRect.null
        var x=0.0
        for (idx,member) in cast.enumerated() {
            let pet=member.pet,role=member.role,f=zoom*pet.ratio
            let cuddling=pairNap && !pet.dog
            var depth=zoom*(pet==front ? 0:pet==back ? .random(in:31...51):.random(in:8...19))
            let seed=Double.random(in:0...1)
            let dozeAt=role == .watch && .random() ? Double.random(in:10...26):Double.infinity
            let lag=pet==primary ? 0:Double.random(in:0.055...0.17)
            let target=cast.indices.filter{cast[$0].role == .type}.min{abs($0-idx)<abs($1-idx)}!
            var toward=target>idx ? 1.0 : -1.0
            // Head turns and folded paws need more room than a front-facing keyboard.
            let half=f*(role == .type ? 37:pet.dog ? 61:51)
            x+=half
            if cuddling {
                let second=row.last?.cuddling == true
                if let prior=row.last,second {x=prior.center.x+70*zoom}
                toward=second ? -1:1
                depth=catDepth+(pet == .fan ? 0.1:0)
            }
            let center=CGPoint(x:x,y:depth+40*f)
            row.append(Seat(pet:pet,role:role,scale:f,depth:depth,toward:toward,seed:seed,
                            lag:lag,center:center,dozeAt:dozeAt,cuddling:cuddling))
            let canvas=CGRect(x:center.x-72*f,y:center.y-72*f,width:144*f,height:144*f)
            bounds=bounds.union(canvas)
            x+=half+Double.random(in:3...8)
        }
        // Keep the entire canvas of every pose inside the rectangle used for IME avoidance.
        for i in row.indices {
            row[i].center.x+=3-bounds.minX
            row[i].center.y+=3-bounds.minY
        }
        seats=row
        size=CGSize(width:ceil(bounds.width)+6,height:ceil(bounds.height)+6)
    }
}
