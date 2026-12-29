import AppKit

// Sampling is stateless so the picker, menu thumbnails and on-screen pet
// can all show the same individual at different times.
enum PhotoMotion {
    // Fourteen intervals replace six, preserving the original turn duration.
    static let turnStep=0.033*6/14
    fileprivate enum Cell: Int {
        case sit, blink, halfway, wave, step0, step1, step2, step3, keyL, keyR, lie, sleep
        case turn, stand, voice, lick, run0, run1, run2, run3, bow, crouch, leap, belly
        case down, creep, paw, slap, gather, fly, pin, sniff, up, bat, reach, soar
        case forward, quarter, threeQuarter, profile, bend, push, land, rear, swipe, tuck, rest, seated
        case backSleep, sideSleep
        case step01, step12, step23, step30, run01, run12, run23, run30
        case brake, pivot, oblique, nearFront
        var gait:Bool { (4...7).contains(rawValue) || (16...19).contains(rawValue) || (50...57).contains(rawValue) }
        var running:Bool { (16...19).contains(rawValue) || (54...57).contains(rawValue) }
        // Vertical registration in desktop points, measured between the
        // shoulder and eye lines. The rest of the lift belongs to the gait.
        var liuRise:Double {
            switch self {
            case .step01,.step12,.step23,.step30:return 1.3
            case .run01:return 1.8
            case .run12:return 1.7
            case .run2:return 2.3
            case .run23:return 4.6
            case .run3:return 1.7
            case .run30:return 4.4
            default:return 0
            }
        }
        var onBack:Bool { self == .belly || self == .backSleep }
        var asleep:Bool { self == .sleep || self == .sideSleep || self == .backSleep }
        var resting:Bool { self == .lie || self == .belly || asleep }
    }
    fileprivate struct Shot {
        let cell: Cell
        let size: Double
        let facing: Double
        let x: Double
        let lift: Double
        var yaw:Int {
            switch cell {
            case .sit,.blink,.halfway,.wave,.voice,.lick,.keyL,.keyR,.forward: return 0
            case .turn,.quarter,.nearFront: return Int(facing)
            case .stand,.threeQuarter,.oblique,.pivot: return Int(facing)*2
            case .lie,.sleep,.belly,.backSleep,.sideSleep:return -3*Int(facing)
            default:return 3*Int(facing)
            }
        }
        // A signed turn index allows an interrupted turn to retrace only
        // the remaining angles, including the two side-on braking exposures.
        var turnIndex:Int? {
            let rank:Int
            switch cell {
            case .forward:rank=0
            case .nearFront:rank=1
            case .quarter:rank=2
            case .oblique:rank=3
            case .threeQuarter:rank=4
            case .pivot:rank=5
            case .brake:rank=6
            default:guard cell.gait else { return nil };rank=7
            }
            return Int(facing)*rank
        }
        static func turnView(_ index:Int)->Shot {
            let views:[Cell]=[.forward,.nearFront,.quarter,.oblique,.threeQuarter,.pivot,.brake]
            let sizes:[Double]=[106,105,105,104,102,114,115]
            return Shot(views[abs(index)],sizes[abs(index)],index<0 ? -1:1)
        }
        var lookingDown:Bool {
            switch cell {
            case .down,.creep,.paw,.slap,.gather,.pin,.sniff,.tuck,.swipe:return true
            default:return false
            }
        }
        func moving(x dx:Double,up dy:Double=0)->Shot {
            Shot(cell,size,facing,x:x+dx,lift:lift+dy)
        }
        init(_ cell: Cell, _ size: Double = 107, _ facing: Double = 1,
             x: Double = 0, lift: Double = 0) {
            self.cell = cell
            self.size = size
            self.facing = facing
            self.x = x
            self.lift = lift
        }
    }
    private static func ease(_ v: Double) -> Double {
        let t = min(1,max(0,v))
        return t*t*(3-2*t)
    }

    // Anchor the ball just below the muzzle in the same gait phase used
    // for the current photo. Points are in the sprite's flipped coordinates.
    static func mouth(_ seat: Pet, _ p: Pose) -> CGPoint {
        let pet = Pet.allCases[seat.modelIndex]
        let dir = sin(p.heading.isNaN ? (p.right ? 0.78 : -0.78) : p.heading) > 0 ? 1.0 : -1.0
        var carrying = p
        carrying.carrier = true
        if Portraits.liu60 && seat == .liu && PhotoPet.custom(for:seat) == nil {
            return carried(carrying,p.carryTurn ?? dir*7).mouth
        }
        let s = gait(pet,carrying,dir,false)
        let snout: [Double] = [[173,168,178,169], [202,195,199,195], [201,198,200,201]][pet.modelIndex]
        let y = snout[s.cell.rawValue-Cell.step0.rawValue]
        let forward: Double = pet.dog ? 1.5 : 5
        let below: Double = pet.dog ? 3.5 : pet == .liu ? 7 : 5
        return CGPoint(x:s.x+dir*(138*s.size/320 + forward), y:40 - s.lift - (302-y)*s.size/320 + below)
    }

    // Follow a continuous projected arc with the ball. Register each discrete
    // view against the nose on that arc, with the paws on the same ground line.
    private static func carried(_ p:Pose,_ angle:Double)->(shot:Shot,mouth:CGPoint) {
        let rank=min(7,abs(angle))
        let i=Int(rank.rounded()),lo=min(6,Int(rank))
        let dir:Double=angle<0 ? -1:1
        let reach=138.0*126/320+5
        let walkY=40-2.2*pow(sin(p.stride),2)-(302-199.5)*126/320+7
        let height:[Double]=[-5.4,-5.6,-6.1,-6.2,-5.3,-1.6,2.4,walkY]
        let y=height[lo]+(height[lo+1]-height[lo])*(rank-Double(lo))
        let x=dir*reach*sin(rank * .pi/14)
        let point=CGPoint(x:x,y:y)
        if i==7 {return (gait(.liu,p,dir,true),point)}
        let shot=Shot.turnView(i*Int(dir))
        let lips:[Double]=[174,210,238,265,282,298,298]
        let offset=shot.facing*((lips[i]-160)*shot.size/320+5*Double(i)/7)
        let keyX=dir*reach*sin(Double(i) * .pi/14)
        return (shot.moving(x:keyX-offset+0.38*(x-keyX)),point)
    }

    private static func gait(_ pet: Pet,_ p: Pose,_ dir: Double,_ more:Bool) -> Shot {
        let cycle = p.stride / (2 * Double.pi)
        let phase = cycle - floor(cycle)
        let index = min(3,Int(phase*4))
        let between = more && Int(phase*8)%2 == 1
        let walkLift=pow(sin(p.stride),2) * (pet.dog ? 1.5 : 2.2)
        let runWeight=p.carrier ? 0:ease((p.run-0.36)/0.39)
        var lift=walkLift
        if runWeight>0 {
            if more && p.run>0.55 {
                // Use one continuous arc for all eight exposures. Register
                // each outline against the eye and shoulder of its neighbours.
                let i=min(7,Int(phase*8))
                let cell:[Cell]=[.run0,.run01,.run1,.run12,.run2,.run23,.run3,.run30]
                let size:[Double]=[124,122,128,134,139,136,126,130]
                let lead:[Double]=[0,0,4,5.8,0,-1.7,0,-1.2]
                let arc=6.45*(1-cos((phase-0.035)*2 * .pi))
                let rise=walkLift+runWeight*(arc-walkLift)+cell[i].liuRise
                return Shot(cell[i],size[i],dir,x:lead[i]*dir,lift:rise)
            }
            let foot = ease((phase-0.06)/0.49)*(1-ease((phase-0.55)/0.39))
            let height: Double = pet.dog ? 12 : pet == .liu ? 13 : 10
            let size: Double = [[123.0,128,139,129],[124,128,139,126],[127,131,142,132]][pet.modelIndex][index]
            // The extended-stride cell is shorter than the take-off cell.
            // Keep the head on a continuous arc until the front paws land.
            let glide=(pet.dog ? 9.0 : 4.0)*ease((phase-0.46)/0.08)*(1-ease((phase-0.54)/0.21))
            lift += runWeight*(height*foot+glide-walkLift)
            if p.run>0.55 {
                let lead=pet == .liu ? 4*ease((phase-0.18)/0.12)*(1-ease((phase-0.42)/0.12)):0
                return Shot(Cell(rawValue:Cell.run0.rawValue+index)!,size,dir,x:dir*lead,lift:lift)
            }
        }
        if between {
            let cell=Cell(rawValue:Cell.step01.rawValue+index)!
            return Shot(cell,126,dir,lift:lift+cell.liuRise)
        }
        return Shot(Cell(rawValue:Cell.step0.rawValue+index)!,126,dir,lift:lift)
    }

    private static func action(_ a: PhotoActivity,_ pet: Pet,_ phase: Double,_ dir: Double) -> Shot {
        let u = phase
        switch a {
        case .lick:
            if (0.23..<0.43).contains(u) || (0.55..<0.71).contains(u) {return Shot(.lick)}
            return Shot((0.71..<0.82).contains(u) ? .blink : .sit)
        case .stretch:
            let t = min(u,1-u)
            if t < 0.06 {return Shot(.sit)}
            if t < 0.14 {return Shot(.turn,105,dir)}
            if t < 0.23 {return Shot(.stand,113,dir)}
            return Shot(.bow,125,dir)
        case .jump:
            if u < 0.055 || u > 0.95 {return Shot(.sit)}
            if u < 0.13 || u > 0.86 {return Shot(.turn,105,dir)}
            if u < 0.19 || u > 0.79 {return Shot(.stand,113,dir)}
            if u < 0.31 || u > 0.71 {return Shot(.crouch,119,dir)}
            let t = (u-0.31)/0.40
            let arc = 4*t*(1-t)
            let height: Double = pet.dog ? 16 : pet == .liu ? 22 : 18
            return Shot(.leap,107,dir,x:dir*5*arc,lift:height*arc)
        case .belly:
            let t = min(u,1-u)
            if t < 0.05 {return Shot(.sit)}
            if t < 0.12 {return Shot(.turn,105,dir)}
            if t < 0.18 && Portraits.flow.count == 3 {return Shot(.rest,118,dir)}
            if t < 0.25 {return Shot(.lie,117,-dir)}
            return Shot(.belly,118,-dir, x:dir*2*sin((u-0.25)*4*Double.pi))
        case .snack:
            if (0.33..<0.48).contains(u) {return Shot(.voice)}
            if (0.50..<0.71).contains(u) {return Shot(.lick)}
            if (0.74..<0.87).contains(u) {return Shot(.blink)}
            return Shot(.sit)
        case .petting:
            return Shot((0.18..<0.40).contains(u) || (0.55..<0.84).contains(u) ? .blink : .sit)
        }
    }

    static func debugCellName(_ pet: Pet, _ p: Pose, _ heading: Double = 0.85) -> String {
        "\(sample(pet, p, heading, nil,Portraits.liu60 && pet == .liu).cell)"
    }

    private static func sample(_ pet: Pet,_ p: Pose,_ heading: Double,_ priorSide: Double?,_ more:Bool) -> Shot {
        let dx = sin(heading)
        let direction:Double=dx>0 ? 1:-1
        let dir=abs(dx)<0.18 && !p.carrier ? (priorSide ?? direction):direction
        if (0..<12).contains(p.huntCell),Portraits.hunt.count==3 {
            return Shot(Cell(rawValue:Cell.down.rawValue+p.huntCell)!,PawHunt.sizes[pet.modelIndex][p.huntCell],p.huntSide)
        }
        if let a = PhotoActivity(rawValue:p.photoAction) {return action(a,pet,p.photoPhase,dir)}
        if p.carrier {
            if more,let angle=p.carryTurn {return carried(p,angle).shot}
            return gait(pet,p,dir,more)
        }
        if p.flip > 0 && p.flip < 1 {
            // Fold to the ground and roll over, with the same head end
            // throughout the roll. The sprite's feet stay on the desk.
            let half = min(p.flip,1-p.flip)
            if half < 0.02 {return Shot(.turn,106,dir)}
            if half < 0.09 && Portraits.flow.count == 3 {return Shot(.rest,117,dir)}
            if half < 0.22 {return Shot(.lie,114,-dir)}
            return Shot(.belly,116,-dir,x:dir*5*sin((p.flip-0.5)*2*Double.pi))
        }
        if p.nap > 0.001 {
            if p.nap < 0.32 {
                return Portraits.flow.count == 3 ? Shot(.rest,118,dir) : Shot(.lie,118,-dir)
            }
            // The playful roll has open eyes. Keep a sleeping dog asleep
            // through the turn, even if the optional back view is missing.
            if pet.dog && p.nap>0.72 && p.belly>0.16 {
                if p.belly>0.66 && Portraits.sleepingBai != nil {return Shot(.backSleep,116,-dir)}
                if Portraits.sideSleepingBai != nil {return Shot(.sideSleep,119,-dir)}
            }
            return Shot(p.nap > 0.72 ? .sleep : .lie,119-25*p.cuddle,-dir)
        }
        if p.typing > 0.14 {
            // keyL shows the left paw raised, i.e. the right one typing.
            let right = p.keySide == 0 ? p.pawR > p.pawL : p.keySide > 0
            return Shot(right ? .keyL : .keyR,101)
        }
        if p.call > 0.07 {
            return Shot(p.call > 0.26 ? .voice : .sit)
        }
        if p.tap > 0.09 {
            let paw: Double = p.raised != 0 ? p.raised : 1
            // The dog uses different paws in these two photos. Keep the
            // tail, eyes and head tilt on the same side during one gesture.
            if pet.dog {
                if p.tap < 0.28 {return Shot(.blink)}
                return Shot(paw < 0 && !p.both ? .halfway : .wave)
            }
            if p.tap > 0.64 {return Shot(.wave,107,paw)}
            return Shot(.halfway,107,paw)
        }
        if p.bat > 0.16 {
            if p.bat > 0.62 {return Shot(.leap,105,dir,x:dir*5)}
            return Shot(.stand,111,dir)
        }
        if p.stretch > 0.21 {
            return Shot(p.stretch > 0.52 ? .bow : .stand, p.stretch > 0.52 ? 122 : 113, dir)
        }
        if p.duck > 0.3 {return Shot(.crouch,119,dir)}
        if p.walk > 0.10 {
            // On a tight turn the sine crosses zero. Keep front-facing
            // interstitials so a running animal never mirrors in one beat.
            if p.walk < 0.30 {return Shot(.turn,105,dir)}
            if p.walk < 0.56 {
                let bounce = pow(sin(p.stride),2) * (1.8 + 2*p.run)
                return Shot(.stand,pet.dog ? 100 : 106,dir,lift:bounce)
            }
            return gait(pet,p,dir,more)
        }
        if abs(p.watch) > 0.36 || abs(p.look) > 0.112 {
            return Shot(.turn,105,abs(p.watch)>0.36 ? (p.watch>0 ? 1 : -1) : dir)
        }
        return Shot(.sit)
    }

    private static let shadow = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
        colors:[0.24,0.115,0.025,0.0].map {rgb(0x3c2419).withAlphaComponent($0).cgColor} as CFArray,
        locations:[0,0.42,0.8,1])!

    // Only show sleep marks once every visible exposure has closed eyes.
    @discardableResult
    static func draw(_ pet:Pet,_ p:Pose,_ heading:Double,transition:PhotoTransition?,clock:Double,custom:PhotoPet?,previewWardrobe:PetWardrobe?=nil)->Bool {
        let more=Portraits.liu60 && pet == .liu && custom == nil
        transition?.selectGait(more)
        let shot=sample(pet,p,heading,transition?.direction,more)
        let g=NSGraphicsContext.current!.cgContext
        var a=shot, b=shot, u=1.0
        if let transition {
            let quiet=p.photoAction==0 && p.huntCell<0 && (p.flip<=0 || p.flip>=1)
            if p.holdSeatedSide || (quiet && shot.cell == .sit && p.call==0 && p.tap==0) {
                // Keep a wave or a glance aligned with the seated body, even
                // if the pointer moves to the other side during the cue.
                let side:Double=sin(heading)<0 ? -1:1
                let seatedSign:Double=pet == .liu ? -1:1
                let facing=transition.seatedFacing(holding:p.holdSeatedSide, sign:seatedSign) ?? side*seatedSign
                b=Shot(shot.cell,shot.size,shot.cell == .turn ? facing*seatedSign : facing)
            }
            let bite=p.carrier && !(more && transition.carryAligned(b))
            (a,b,u)=transition.frame(pet,b,at:clock,locked:p.huntFlash>0 || bite,quiet:quiet,
                                     facingUncertain:more && !p.carrier && abs(sin(heading))<0.18)
        }
        let speed:Double=pet.dog ? 2.18 : pet == .liu ? 2.51 : 1.87
        let breath=0.5-0.5*cos(p.t*speed)
        transition?.blinking=false
        if u==1, b.cell == .sit, p.photoAction==0, p.call==0, p.huntCell<0 {
            let period:Double=pet.dog ? 4.31 : pet == .liu ? 3.83 : 5.23
            let beat=p.t.truncatingRemainder(dividingBy:period)
            let close=ease(beat/0.065)*(1-ease((beat-(pet == .fan ? 0.17:0.10))/0.10))
            // Leave the idle cadence just before the 65 ms eyelid movement.
            transition?.blinking = beat>period-0.07 || close>0
            if close>0 {
                a=b
                b=Shot(.blink,b.size,b.facing)
                u=close
            }
        }
        func shade(_ shot:Shot)->(Double,Double) {
            switch shot.cell {
            case .fly,.soar,.push: return (shot.size*0.36,0)
            case .sit,.blink,.halfway,.wave,.turn,.voice,.lick,.leap,.forward,.quarter:
                return (shot.size*0.34,1-shot.lift/32)
            default:return (shot.size*0.42,1-shot.lift/32)
            }
        }
        // A single shadow follows the changing stance, including take-off.
        let old=shade(a),next=shade(b)
        saved {
            translate(a.x+(b.x-a.x)*u,39.8)
            scale(old.0+(next.0-old.0)*u,5.7)
            g.setAlpha(max(0,old.1+(next.1-old.1)*u))
            g.drawRadialGradient(shadow,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1,options:[])
        }
        let wardrobe = previewWardrobe ?? PawWardrobeStore.shared.wardrobe(pet: pet, custom: custom)
        let member = custom.map { RosterMember.custom(id: $0.record.id) } ?? .builtin(pet)
        let wardrobeIsDog = custom?.record.dog ?? pet.dog
        let trackCrown = transition?.tracksThought == true
        var crown = CGPoint.zero
        defer {
            if trackCrown { transition?.thoughtCrown = crown }
        }

        let cache = transition?.wardrobeFrames
        if let cache {
            if wardrobe.isEmpty {
                cache.clear()
            } else {
                func mask(_ cell:Cell) -> CGImage {
                    custom?.frames[cell.rawValue] ?? Portraits.plainImage(pet:pet,cellID:cell.rawValue)
                }
                cache.prepare(member, wardrobe, wardrobeIsDog, mask(.sit), expanded:more)
                if !cache.warmedRest {
                    cache.warmedRest = true
                    for cell in [Cell.sit,.blink,.turn] { cache.request(cell.rawValue,mask(cell)) }
                }
                if !cache.warmedGait && p.walk>0.04 {
                    cache.warmedGait = true
                    for cell in [Cell.stand,.step0,.step1,.step2,.step3,.run0,.run1,.run2,.run3] {
                        cache.request(cell.rawValue,mask(cell))
                    }
                    if more {
                        for cell in [Cell.step01,.step12,.step23,.step30,.run01,.run12,.run23,.run30,
                                     .brake,.pivot,.threeQuarter,.oblique,.quarter,.nearFront,.forward] {
                            cache.request(cell.rawValue,mask(cell))
                        }
                    }
                }
            }
        }

        func paint(_ s:Shot,_ alpha:Double) {
            let id=s.cell.rawValue, image:CGImage
            let maskImage: CGImage
            if let custom {
                // A saved pet has 48 cells. A roll still fading out on a
                // cast change must use the new pet's own closed-eye frame.
                let customIdx = s.cell.asleep ? Cell.sleep.rawValue : id
                image = custom.frame(customIdx)
                maskImage = custom.frames[customIdx]
            } else if more && id >= Portraits.firstLiuInbetween {
                image=Portraits.liuImage(id)
                maskImage=Portraits.liuImage(id,plain:true)
            } else {
                switch id/12 {
                case 0:image=Portraits.frames[pet.modelIndex][id]
                case 1:image=Portraits.extra[pet.modelIndex][id-12]
                case 2:image=Portraits.hunt[pet.modelIndex][id-24]
                case 3:image=Portraits.flow[pet.modelIndex][id-36]
                default:
                    let sleep=s.cell == .sideSleep ? Portraits.sideSleepingBai:Portraits.sleepingBai
                    image=sleep ?? Portraits.frames[pet.modelIndex][Cell.sleep.rawValue]
                }
                maskImage = Portraits.plainImage(pet: pet, cellID: id)
            }
            // The sheets share a paw line. Breathe about it so the feet stay planted.
            let quiet=s.cell.resting || s.cell == .rest || s.cell == .seated || s.cell == .sit ||
                s.cell == .blink || s.cell == .turn || s.cell == .bow || s.cell == .crouch
            let size=s.size+(quiet ? 0.75*breath : 0)
            let spriteRect = CGRect(x:-size/2,y:-18*size/320,width:size,height:size)
            saved {
                translate(s.x,40-s.lift)
                let tabby=custom?.record.id == PetRecord.example.id
                let reverse=(pet == .fan && custom == nil && (s.cell == .lie || s.cell == .sleep)) ||
                    (tabby && (s.cell == .wave || s.cell == .sleep))
                let facing = reverse ? -s.facing : s.facing
                if trackCrown {
                    // Reuse the fitted portrait, including custom pets. Project
                    // both poses into the same y-up space during crossfades.
                    let fit = PawWardrobeRenderer.anatomy(for: member, cell: id, mask: maskImage, isDog: wardrobeIsDog)
                    let top = min(fit.bounds.minY + 5, fit.crown.y - fit.headWidth * 0.13)
                    let clearance: CGFloat = wardrobe.hat == .none ? 0 : 18
                    crown.x += alpha * (s.x + facing * (fit.crown.x - 160) * size / 320)
                    crown.y += alpha * (s.lift - 40 + (302 - top) * size / 320 + clearance)
                }
                scale(facing,-1)
                g.interpolationQuality = .high
                if wardrobe.isEmpty || s.cell.asleep || s.cell == .belly {
                    g.setAlpha(alpha)
                    g.draw(image,in:spriteRect)
                } else {
                    // Isolate the whole dressed silhouette before its weighted
                    // crossfade. Draw the original fur at output resolution.
                    let blend=alpha<0.999
                    if blend {
                        g.setAlpha(alpha)
                        g.beginTransparencyLayer(in:spriteRect.insetBy(dx:-36,dy:-36),auxiliaryInfo:nil)
                        g.setBlendMode(.normal)
                    }
                    g.setAlpha(1)
                    g.draw(image,in:spriteRect)
                    if let layer=cache?.request(id,maskImage) {
                        layer.draw(in:g,over:spriteRect)
                    } else {
                        PawWardrobeRenderer.draw(in:g, spriteRect:spriteRect, maskImage:maskImage,
                            member:member, cellID:id, isDog:wardrobeIsDog, wardrobe:wardrobe)
                    }
                    if blend { g.endTransparencyLayer() }
                }
            }
        }
        if u>=0.995 {paint(b,1);return b.cell.asleep}
        else if u<=0.005 {paint(a,1);return a.cell.asleep}
        else {
            // Add premultiplied contributions in isolation. Source-over alone
            // makes opaque fur partially transparent during a pose change.
            saved {
                g.beginTransparencyLayer(in:CGRect(x:-98,y:-124,width:196,height:184),auxiliaryInfo:nil)
                g.setBlendMode(.plusLighter)
                paint(a,1-u)
                paint(b,u)
                g.endTransparencyLayer()
            }
            return a.cell.asleep && b.cell.asleep
        }
    }
}

// Each desktop actor keeps one bounded LRU across outfit changes.
// The main thread owns its entries. Workers only receive immutable CGImages and draw into private
// bitmaps. While a tile is pending the original vector path stays visible.
private final class WardrobeFrames {
    struct Layer {
        let image:CGImage
        let offset:CGPoint
        func draw(in g:CGContext, over rect:CGRect) {
            let k=rect.width / cell.width
            g.draw(image,in:CGRect(x:rect.minX+offset.x*k, y:rect.minY+offset.y*k,
                                    width:CGFloat(image.width)*k, height:CGFloat(image.height)*k))
        }
    }
    private final class Tile {
        let id:Int
        let wardrobe:PetWardrobe
        var layer:Layer?
        init(_ id:Int, _ wardrobe:PetWardrobe) {
            self.id=id
            self.wardrobe=wardrobe
        }
    }
    private static let side=512
    private static let cell=CGRect(x:96, y:64, width:320, height:320)
    private var capacity=18
    private let queue = DispatchQueue(label:"paw.wardrobe.frames", qos:.userInitiated)
    private var member: RosterMember?
    private var wardrobe = PetWardrobe.empty
    private var dog = false
    private var anchor: CGImage?
    private var tiles=[Tile]()
    var warmedRest = false, warmedGait = false

    func clear() {
        guard anchor != nil else { return }
        anchor=nil
        tiles.removeAll(keepingCapacity:true)
        warmedRest=false
        warmedGait=false
    }

    func prepare(_ member:RosterMember, _ wardrobe:PetWardrobe, _ dog:Bool, _ anchor:CGImage, expanded:Bool) {
        // 66 alternates walk and run during a turn. Retain both cycles
        // (16), the pivot (7), and sit/blink/turn/stand (4) in this actor only.
        capacity=expanded ? 27:18
        if anchor !== self.anchor || member != self.member || dog != self.dog {
            clear()
            self.member=member
            self.dog=dog
            self.anchor=anchor
        } else if wardrobe != self.wardrobe {
            // Cancel obsolete prefetches. Reuse completed tiles when trying
            // a previous look again, including its exact fit adjustments.
            tiles.removeAll { $0.layer == nil }
            if expanded {warmedRest=false;warmedGait=false}
        }
        self.wardrobe=wardrobe
    }

    private static func bitmap(_ width:Int, _ height:Int) -> CGContext? {
        CGContext(data:nil, width:width, height:height, bitsPerComponent:8, bytesPerRow:width*4,
                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                  bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
    }

    // Copy only the garment pixels. A CGImage subimage can keep the whole
    // padded source alive. Pixel rows run top-down while the sprite is y-up.
    private static func compact(_ g:CGContext) -> Layer? {
        guard let pixels=g.data?.assumingMemoryBound(to:UInt32.self) else {return nil}
        var left=side, top=side, right=0, bottom=0
        for y in 0..<side {
            let row=pixels.advanced(by:y*side)
            var lo=0, hi=side
            while lo<hi && row[lo]==0 {lo+=1}
            if lo==hi {continue}
            while row[hi-1]==0 {hi-=1}
            left=min(left,lo);right=max(right,hi)
            top=min(top,y);bottom=y+1
        }
        // An extreme custom fit touching the edge keeps the vector renderer.
        guard left<right, left>=2, top>=2, right<=side-2, bottom<=side-2 else {return nil}
        let x=left-2, y=top-2, width=right-left+4, height=bottom-top+4
        guard let cropped=bitmap(width,height), let dst=cropped.data else {return nil}
        for i in 0..<height {
            memcpy(dst.advanced(by:i*width*4),pixels.advanced(by:(y+i)*side+x),width*4)
        }
        guard let image=cropped.makeImage() else {return nil}
        return Layer(image:image,offset:CGPoint(x:CGFloat(x)-cell.minX, y:CGFloat(side-y-height)-cell.minY))
    }

    @discardableResult
    func request(_ id:Int, _ mask:CGImage) -> Layer? {
        if let index=tiles.lastIndex(where: { $0.id==id && $0.wardrobe==wardrobe }) {
            let hit=tiles[index]
            if index != tiles.count-1 {tiles.remove(at:index);tiles.append(hit)}
            return hit.layer
        }
        guard let member else { return nil }
        if tiles.count==capacity {tiles.removeFirst()}
        let tile=Tile(id,wardrobe)
        tiles.append(tile)
        // Dropping the tile on a clothes change or eviction cancels queued
        // work. A running job can only publish to its own original tile.
        queue.async { [weak tile, wardrobe, dog] in
            guard let tile else { return }
            let layer:Layer? = autoreleasepool {
                guard let g=Self.bitmap(Self.side,Self.side) else {return nil}
                g.interpolationQuality = .high
                PawWardrobeRenderer.draw(in:g, spriteRect:Self.cell, maskImage:mask,
                    member:member, cellID:id, isDog:dog, wardrobe:wardrobe)
                return Self.compact(g)
            }
            DispatchQueue.main.async { tile.layer=layer }
        }
        return nil
    }
}

// One history per actor and surface. The animation clock is monotonic even
// when an action restarts at zero or a new press interrupts the current shot.
final class PhotoTransition {
    fileprivate let wardrobeFrames: WardrobeFrames?
    init(cacheWardrobe:Bool=false) {
        wardrobeFrames = cacheWardrobe ? WardrobeFrames() : nil
    }
    func discardWardrobe() { wardrobeFrames?.clear() }
    var tracksThought = false {
        didSet { if !tracksThought { thoughtCrown = nil } }
    }
    fileprivate(set) var thoughtCrown: CGPoint?
    private typealias Cell=PhotoMotion.Cell
    private typealias Shot=PhotoMotion.Shot
    private var displayed:Shot?
    private var destination:Shot?
    private var path=[PhotoMotion.Shot]()
    private var settling=false
    private var detailed=false
    private var turning=false
    fileprivate func selectGait(_ more:Bool) {
        guard detailed != more else {return}
        reset()
        discardWardrobe()
        detailed=more
    }
    fileprivate func carryAligned(_ shot:PhotoMotion.Shot)->Bool {
        guard shot.cell.gait,let prior=displayed,prior.cell.gait,!prior.cell.running else {return false}
        return prior.facing == shot.facing && !(turning && active)
    }
    private var start=0.0, step=0.0, last = -1.0
    var active:Bool {!path.isEmpty}
    fileprivate(set) var blinking=false
    fileprivate func seatedFacing(holding:Bool, sign:Double)->Double? {
        guard let shot=destination else {return nil}
        if shot.cell == .sit {return shot.facing}
        guard holding else {return nil}
        switch shot.cell {
        case .turn: return shot.facing*sign
        case .wave,.halfway,.blink: return shot.facing
        default: return nil
        }
    }
    var direction:Double? {
        guard let yaw=destination?.yaw,yaw != 0 else {return nil}
        return yaw>0 ? 1:-1
    }
    func reset() {
        blinking=false
        thoughtCrown = nil
        displayed=nil;destination=nil;path.removeAll(keepingCapacity:true);last = -1
    }
    func resume(at time:Double) {
        // A paused preview has a valid last view even when its timer was
        // stopped for minutes. Only the time between actions is discarded.
        if time-last>0.5 {
            path.removeAll(keepingCapacity:true)
            destination=displayed
            last=time
        }
    }

    // Sizes are measured from the feet to the shoulder in the side views.
    // Turn through intermediate views instead of mirroring a moving face.
    private static let sizes:[[Double]]=[
        [110,110,111,121,115,128,126,119,122,123,128,108],
        [106,105,106,115,108,125,130,116,118,113,119,104],
        [108,108,107,114,110,122,128,116,115,116,121,104]
    ]
    private func begin(_ from:Shot,_ to:Shot,_ pet:Pet,quiet:Bool) {
        path.removeAll(keepingCapacity:true)
        path.append(from)
        turning=false
        let side:Double=to.yaw != 0 ? (to.yaw>0 ? 1:-1) : from.yaw>0 ? 1:-1
        func add(_ cell:Cell,_ dir:Double) {
            let size=Self.sizes[pet.modelIndex][cell.rawValue-Cell.forward.rawValue]
            path.append(Shot(cell,size,dir))
        }
        let angle=abs(to.yaw-from.yaw)
        let bridge=Portraits.flow.count==3 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let a=from.cell, b=to.cell
        let contact=b == .slap || b == .pin || b == .reach || b == .soar
        settling=quiet && bridge && from.yaw*to.yaw>=0
        // Rise through the low-tail side view. The braking pose carries
        // the shoulder down from the tall stand to the first footfall.
        if detailed && settling && ((a.gait && [.sit,.turn,.stand].contains(b)) ||
            (b.gait && [.sit,.turn,.stand].contains(a)) ||
            (a == .stand && (b == .sit || b == .turn)) ||
            (b == .stand && (a == .sit || a == .turn))) {
            settling=false
            let inc=to.yaw>from.yaw ? 1:-1
            if a.gait {path.append(Shot(.brake,122,side))}
            for i in stride(from:from.yaw+inc,to:to.yaw,by:inc) {
                path.append(abs(i)==1 ? Shot(.turn,105,side):Shot(.stand,101,side))
            }
            if b.gait {path.append(Shot(.brake,122,side))}
            step=(a.gait || b.gait ? (angle>1 ? 0.033:0.046):0.075)*PhotoTempo.current.factor
            step *= Double(angle)/Double(path.count)
            path.append(to)
            return
        }
        // A sudden wake can skip the short side-lying part of the roll.
        // A mouse press bypasses this path to keep the paw on the target.
        if bridge && a == .backSleep && b != .sideSleep && !contact && Portraits.sideSleepingBai != nil {
            path.append(Shot(.sideSleep,119,from.facing))
        }
        if settling && (a == .sit || a == .turn) && (b == .rest || b.resting) {
            // Turn while seated, then settle softly into a relaxed rest without any hunting crouch.
            if a == .sit {path.append(Shot(.turn,105,side))}
            add(.seated,side)
            if b.resting {add(.rest,side)}
            step=0.115
        } else if settling && (a == .rest || a.resting) && (b == .sit || b == .turn) {
            if a.resting {add(.rest,side)}
            add(.seated,side)
            if b == .sit {path.append(Shot(.turn,105,side))}
            step=0.105
        } else if settling && (a == .sit || a == .turn) && b == .stand {
            if a == .sit {path.append(Shot(.turn,105,side))}
            add(.seated,side);step=0.095
        } else if settling && a == .stand && (b == .sit || b == .turn) {
            add(.seated,side)
            if b == .sit {path.append(Shot(.turn,105,side))}
            step=0.095
        } else if settling && ((a == .stand && b == .bow) || (a == .bow && b == .stand)) {
            step=0.125
        } else if settling && ((a == .bow && (b == .rest || b.resting)) || ((a == .rest || a.resting) && b == .bow)) {
            // Stretching melts directly into lying down to rest (never via hunting crouch/tuck).
            if a.resting || b.resting {add(.rest,side)}
            step=0.120
        } else if settling && ((a == .rest && b.resting) || (a.resting && b == .rest)) {
            step=0.135
        } else if settling && (a == .sit || a == .turn) && b == .crouch {
            if a == .sit {path.append(Shot(.turn,105,side))}
            add(.seated,side);add(.bend,side);step=0.103
        } else if settling && (a.resting || a == .rest) && b.gait {
            // Wake smoothly: rest -> seated -> profile -> step (no pounce bend).
            if a.resting {add(.rest,side)}
            add(.seated,side);add(.profile,side);step=0.044
        } else if settling && a == .crouch && b.gait {
            add(.bend,side);add(.profile,side);step=0.036
        } else if settling && ((a == .crouch && b.resting) || (a.resting && b == .crouch)) {
            add(.rest,side);step=0.082
        } else if settling && a.resting && b.resting {
            if a == .backSleep {step=0.050}
            else if a == .sideSleep || b == .sideSleep {step=0.148}
            else {step=a.onBack || b.onBack ? 0.235:0.182}
        } else if settling && ((a == .sit && b == .turn) || (a == .turn && b == .sit)) {
            step=0.183
        } else if detailed && bridge, let lo=from.turnIndex, let hi=to.turnIndex, lo != hi {
            settling=false
            turning=true
            let inc=hi>lo ? 1:-1
            for index in stride(from:lo+inc,to:hi,by:inc) {
                path.append(Shot.turnView(index))
            }
            step=PhotoMotion.turnStep
        } else if bridge && angle>1 && !contact {
            settling=false
            let inc=to.yaw>from.yaw ? 1:-1
            let turning=a.gait || b.gait || from.yaw*to.yaw<0
            if a.resting {
                add(.rest,-from.facing)
                add(.seated,-from.facing)
            } else if from.lookingDown {
                if a != .down {add(.swipe,from.facing)}
                add(.profile,from.facing)
            }
            for yaw in stride(from:from.yaw+inc,to:to.yaw,by:inc) {
                let cell:Cell=abs(yaw)==2 ? .threeQuarter : yaw==0 ? .forward:.quarter
                add(cell,yaw<0 ? -1:1)
            }
            if b.resting {
                add(.seated,-to.facing)
                add(.rest,-to.facing)
            } else if b == .gather || b == .crouch {add(.bend,side)}
            else if to.lookingDown {add(.profile,side)}
            step=turning ? 0.033:0.044
        } else if bridge && angle<=1 && !a.gait && !b.gait {
            settling=false
            // Short bridges stay inside the action's own anticipation window.
            // A downstroke finishes before the timestamp of the actual hit.
            switch (a,b) {
            case (.fly,.pin),(.fly,.slap):add(.land,side);step=0.025
            case (.gather,.fly),(.creep,.fly):
                if a == .gather {add(.rest,side)}
                add(.bend,side);add(.push,side);step=0.026
            case (.paw,.creep),(.paw,.slap),(.paw,.pin):add(.swipe,side);step=0.024
            case (.bat,.soar),(.bat,.reach),(.up,.soar):add(.rear,side);step=0.036
            case (.soar,.bat),(.reach,.bat):add(.rear,side);step=0.038
            case (.crouch,.leap):
                add(.bend,side);add(.push,side);add(.rear,side);step=0.033
            case (.leap,.crouch):
                add(.rear,side);add(.push,side);add(.land,side);add(.tuck,side);step=0.029
            case (.creep,.gather),(.down,.gather),(.gather,.creep),(.gather,.down):
                add(.tuck,side);step=0.046
            case (.stand,.crouch):add(.profile,side);add(.bend,side);step=0.034
            case (.crouch,.stand),(.tuck,.stand),(.land,.stand):
                add(.bend,side);add(.profile,side);step=0.034
            case (.down,.crouch),(.crouch,.down),(.creep,.crouch),(.slap,.crouch):
                add(.tuck,side);step=0.055
            case (.lie,.crouch),(.sleep,.crouch),(.crouch,.sleep):
                add(.rest,side);step=0.042
            case (.sniff,.down),(.down,.sniff):add(.swipe,side);step=0.041
            case (.slap,.paw),(.pin,.paw):add(.swipe,side);step=0.036
            default:step=contact ? 0.043:0.068
            }
        } else {
            settling=false
            step=contact ? 0.042 : (a.gait || b.gait ? 0.046:0.068)
        }
        // Footfalls follow stride. Blinks and key presses keep their input timing.
        let sameGaitDirection=a.gait && b.gait && angle==0
        if detailed && sameGaitDirection && a.running==b.running {
            // At 60 Hz this gives one mixed frame at a gallop and two
            // during the slower, longer walk exposures.
            step=a.running ? 0.020:0.043
        }
        if bridge && !sameGaitDirection && (from.yaw != 0 || to.yaw != 0) {
            step *= PhotoTempo.current.factor
        }
        path.append(to)
    }

    fileprivate func frame(_ pet:Pet,_ shot:PhotoMotion.Shot,at time:Double,locked:Bool,quiet:Bool,facingUncertain:Bool)
        ->(PhotoMotion.Shot,PhotoMotion.Shot,Double) {
        let delta=time-last
        defer {last=time;destination=shot}
        guard !locked,delta>=0,delta<0.52,let prior=displayed,let goal=destination else {
            path.removeAll(keepingCapacity:true)
            displayed=shot
            return (shot,shot,1)
        }
        // A second reversal can already be under way when the turn ends.
        // Give the heading one exposure to resolve before launching a leap.
        if facingUncertain && turning && active && prior.cell == .brake && shot.cell.gait &&
            prior.facing == shot.facing && time-start<Double(path.count)*step {
            return (prior,prior,1)
        }
        let changed=goal.cell != shot.cell || goal.facing != shot.facing
        // A wake-up can become a run halfway through a pivot. Rebuild from the
        // current view so the old destination's lie-down drawings cannot replay.
        let sameTurn=path.count>2 && delta<0.15 && goal.yaw==shot.yaw &&
            goal.cell.resting==shot.cell.resting && goal.cell.gait==shot.cell.gait &&
            (turning || abs(path[0].yaw-shot.yaw)>1 || ((settling || detailed) && goal.cell.gait && shot.cell.gait))
        if changed && !sameTurn {
            if prior.cell==shot.cell && prior.facing==shot.facing {
                path.removeAll(keepingCapacity:true)
            } else {
                begin(prior,shot,pet,quiet:quiet)
                start=time-min(0.016,delta*0.5)
                if detailed && prior.cell.gait && shot.cell.gait && prior.yaw==shot.yaw &&
                   prior.cell.running==shot.cell.running {
                    start=time-max(0,step*0.5-(shot.cell.running ? 0:min(delta,1/60.0)*0.5))
                }
            }
        }
        guard !path.isEmpty else {displayed=shot;return (shot,shot,1)}
        path[path.count-1]=shot
        let progress=max(0,(time-start)/step)
        let index=Int(progress)
        guard index<path.count-1 else {
            displayed=shot;path.removeAll(keepingCapacity:true)
            return (shot,shot,1)
        }
        let u=progress-Double(index)
        var a=path[index],b=path[index+1]
        // Carry vertical movement through the intermediate drawings as well.
        if path.count>2,let first=path.first {
            let phase=progress/Double(path.count-1)
            var lift=first.lift+(shot.lift-first.lift)*phase
            if turning {
                // Absorb the leap in the first three angles. Plant the feet
                // near the front, then push off into the actual exit stride.
                let remaining=Double(path.count-1)-progress
                lift=first.lift*max(0,1-progress/3.5)+shot.lift*max(0,1-remaining/3.5)
            }
            a=a.moving(x:0,up:lift-a.lift)
            b=b.moving(x:0,up:lift-b.lift)
        }
        var w=u*u*(3-2*u)
        if detailed && a.cell.gait && b.cell.gait && a.yaw==b.yaw && a.cell.running==b.cell.running {
            // Sample the ground trajectory at *this* tick for both drawings,
            // avoiding a one-frame freeze at each new footfall.
            a=a.moving(x:0,up:b.lift-b.cell.liuRise+a.cell.liuRise-a.lift)
            if !b.cell.running {w=u}
        }
        if settling {
            // Distribute a small weight transfer across the two drawings. The
            // contact line stays fixed even when the two silhouettes differ.
            let size=a.size+(b.size-a.size)*w
            let direction=Double((a.yaw+b.yaw).signum())
            let stride=direction*(a.cell.onBack || b.cell.onBack ? 5:3)
            let shift=abs(a.yaw)>abs(b.yaw) || a.cell.onBack ? -stride:stride
            a=Shot(a.cell,size,a.facing,x:a.x+shift*w,lift:a.lift)
            b=Shot(b.cell,size,b.facing,x:b.x+shift*(w-1),lift:b.lift)
            displayed=w<0.5 ? a:b
            // Limit overlap to about three 60 Hz frames at any tempo.
            let overlap=min(0.42,0.055/step)
            let mix=max(0,min(1,0.5+(u-0.5)/overlap))
            return (a,b,mix*mix*(3-2*mix))
        }
        displayed=w<0.5 ? a:b
        // Keep just one face and one white outline throughout a large movement.
        // In a pivot the nose travels about 14 points per view. Share a small
        // part of that travel across the neighbouring exposures.
        if turning,let lo=a.turnIndex,let hi=b.turnIndex {
            let dx=Double(hi-lo)*3.0
            let key=u<0.5 ? a.moving(x:dx*w) : b.moving(x:dx*(w-1))
            var placed=key
            switch key.cell {
            case .forward: placed=key.moving(x:-2.8)
            case .threeQuarter: placed=key.moving(x:1.5*key.facing)
            case .pivot: placed=key.moving(x:0,up:1.8)
            case .brake: placed=key.moving(x:-1.5*key.facing)
            default:break
            }
            return (placed,placed,1)
        }
        if a.yaw != b.yaw {
            let stride=Double(max(-1,min(1,b.yaw-a.yaw)))*7
            let key=u<0.5 ? a.moving(x:stride*w) : b.moving(x:stride*(w-1))
            return (key,key,1)
        }
        if a.yaw==0 || (a.cell.gait && b.cell.gait) || (a.cell == .lie && b.cell == .sleep) ||
            (a.cell == .sleep && b.cell == .lie) {return (a,b,w)}
        // When lifting off or settling, the height of the shoulder changes
        // before the feet leave the ground. Spread that weight transfer over
        // the two consecutive drawings, never moving a planted contact.
        func height(_ cell:Cell)->Double {
            switch cell {
            case .gather,.tuck,.sniff,.pin,.lie,.sleep,.backSleep,.sideSleep,.crouch,.land: return 0
            case .bend,.rest,.fly,.swipe: return 4
            case .push,.bat,.down,.profile: return 8
            case .rear,.up: return 12
            case .soar,.leap:return 17
            default:return 6
            }
        }
        let rise=height(b.cell)-height(a.cell)
        let key=u<0.5 ? a.moving(x:0,up:rise*w) : b.moving(x:0,up:rise*(w-1))
        return (key,key,1)
    }
}
