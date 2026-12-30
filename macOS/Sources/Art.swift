import AppKit
import CoreImage
import QuartzCore

typealias C = NSColor
func rgb(_ hex: Int) -> C { C(srgbRed: CGFloat((hex>>16)&255)/255, green: CGFloat((hex>>8)&255)/255, blue: CGFloat(hex&255)/255, alpha:1) }
let ink = rgb(0x35242b), cream = rgb(0xfff7e4), pink = rgb(0xff918b)
let prefs = PetRecord.testing ? UserDefaults(suiteName:"PawCheck-"+UUID().uuidString)! : .standard
// A desktop panel can be temporarily hidden while the pointer is in the
// picker. Keep its input clock on the screen, independent of that panel.
final class PetClock:NSObject {
    private var cancel:(()->Void)?
    private var action:(()->Void)?
    private var adjust:((Double)->Void)?
    private var screen:NSScreen?
    private var requested=0.0
    private(set) var targetTime:Double?
    var isRunning:Bool {cancel != nil}
    var displayLinked:Bool {adjust != nil}
    func stop() {
        cancel?()
        cancel=nil
        action=nil
        adjust=nil
        screen=nil
        targetTime=nil
    }
    @objc private func tick(_ sender:AnyObject) {
        if #available(macOS 14.0,*), let link=sender as? CADisplayLink {
            targetTime=link.targetTimestamp
        }
        action?()
        targetTime=nil
    }
    func run(rate:Double, view:NSView?=nil, screen:NSScreen?=nil, _ update:@escaping ()->Void) {
        stop()
        self.screen=screen
        requested=rate
        action=update
        if #available(macOS 14.0,*), rate==60 || screen != nil {
            let selector = #selector(tick(_:))
            if let link = view?.displayLink(target:self,selector:selector) ??
                          (screen ?? NSScreen.main)?.displayLink(target:self,selector:selector) {
                adjust = { rate in
                    let fps=Float(rate)
                    link.preferredFrameRateRange=CAFrameRateRange(minimum:min(60,fps),maximum:fps,preferred:fps)
                }
                adjust?(rate)
                link.add(to:.main,forMode:.common)
                cancel={link.invalidate()}
                return
            }
        }
        let timer=Timer(timeInterval:1/min(60,rate),repeats:true){ _ in update() }
        RunLoop.main.add(timer,forMode:.common)
        cancel={timer.invalidate()}
    }
    // Change the request in place. Restart only when the pet crosses displays.
    func follow(_ screen:NSScreen, rate:Double) {
        guard let action else {return}
        if screen != self.screen || (adjust == nil && requested != rate) {
            run(rate:rate,screen:screen,action)
        } else if requested != rate {
            requested=rate
            adjust?(rate)
        }
    }
}

struct DesktopCadence {
    enum Activity { case asleep, still, animating, fast }
    private(set) var rate=60.0
    private var fastUntil=0.0, limitedUntil=0.0
    private var windowStart=0.0, samples=0
    private var nextPaint=0.0

    // Time spent waiting for an idle tick predates the input. Keep the first
    // step small enough to show the rise and turn before the first stride.
    func motionStep(_ elapsed:Double, idle:Double) -> Double {
        rate<60 && idle<elapsed ? min(elapsed,1.0/60) : elapsed
    }

    // Move on every display tick. A 60 Hz artwork timeline also works on
    // 80/90 Hz displays. Reset its phase after a gap or a direct input.
    mutating func shouldPaint(at target:Double?) -> Bool {
        guard let target else {nextPaint=0;return true}
        let interval=1.0/60, delta=target-nextPaint
        if rate>60 && delta < -0.0005 && delta > -interval {return false}
        nextPaint=(rate>60 && abs(delta)<interval ? nextPaint:target)+interval
        return true
    }

    mutating func update(at t:Double, activity:Activity, ceiling:Double, displayTick:Bool, highFrameRate:Bool) {
        if activity == .fast {fastUntil=t+0.35}
        if rate>60 && displayTick {
            samples+=1
            let span=t-windowStart
            if span>=0.75 {
                // Stay at 60 for a while after sustained overload. One late
                // frame, e.g. a new gesture, must not change the cadence.
                if Double(samples)/span < min(80,rate*0.75) {limitedUntil=t+4}
                samples=0
                windowStart=t
            }
        }
        let prior=rate
        switch activity {
        case .asleep: rate=12
        case .still: rate=30
        case .animating,.fast: rate=(highFrameRate && t<fastUntil && t>=limitedUntil) ? 120:60
        }
        rate=min(rate,ceiling)
        if prior != rate {windowStart=t;samples=0}
    }
}
// A live seat is unique even when several companions use the same motion rig.
// Only the three built-ins have persistent raw IDs. Guests are assigned on load.
enum Pet: Hashable, CaseIterable {
    case bai, liu, fan
    case guest(index: Int, dog: Bool)

    static let allCases: [Pet] = [.bai, .liu, .fan]
    init?(rawValue: Int) {
        guard Self.allCases.indices.contains(rawValue) else { return nil }
        self = Self.allCases[rawValue]
    }
    var rawValue: Int {
        switch self {
        case .bai: return 0
        case .liu: return 1
        case .fan: return 2
        case .guest(let index, _): return index
        }
    }
    var modelIndex: Int {
        if case .guest(_, let dog) = self { return dog ? 0 : 1 }
        return rawValue
    }
    var dog: Bool { modelIndex == 0 }
    var name: String { ["小白", "66", "饭团"][modelIndex] }
    var breed: String {
        PawL10n.isEnglish ? ["Samoyed", "Bengal", "Siamese"][modelIndex] : ["萨摩耶", "孟加拉豹猫", "暹罗猫"][modelIndex]
    }
    var ratio: Double { [1.34, 0.94, 0.96][modelIndex] }
}
enum PhotoTempo:Int,CaseIterable {
    case calm, slow, original
    var title:String { PawL10n.isEnglish ? ["Calm", "Relaxed", "Original"][rawValue] : ["舒缓","悠闲","原速"][rawValue] }
    // Multipliers stretch the animation timeline, never the input or display clock.
    var factor:Double {[1.6,2.0,1.0][rawValue]}
    static var current=PhotoTempo(rawValue:prefs.integer(forKey:"photoTempo")) ?? .calm
}
// A single, one-way settle. The earlier pose stays available until the
// next one has taken the weight, even when a frame lands between beats.
struct PhotoRest {
    let look, stretch, nap, belly:Double
    init(_ age:Double, doze:Bool, roll:Bool) {
        func rise(_ start:Double,_ length:Double)->Double {
            let v=min(1,max(0,(age-start)/length))
            return v*v*(3-2*v)
        }
        look=0.165*rise(1.08,0.6)*(1-rise(doze ? 3.55:2.56,0.7))
        let bow=rise(3.55,0.46)*(1-rise(4.92,0.58))
        stretch=doze ? (0.34*rise(3.0,0.48)+0.66*bow)*(1-rise(5.45,0.45)) : 0
        nap=doze ? rise(5.25,1.35) : 0
        belly=doze && roll ? rise(7.20,1.16) : 0
    }
}
enum PhotoActivity:Int,CaseIterable {
    case lick=1,stretch,jump,belly,snack,petting
    var title:String {
        PawL10n.isEnglish ? ["Lick nose", "Stretch", "Pounce", "Roll over", "Give a treat", "Pet"][rawValue-1]
            : ["舔鼻子","伸懒腰","跳扑","露肚皮","喂零食","摸摸头"][rawValue-1]
    }
    var duration:Double {[1.4,2.05,1.5,2.6,2.3,2.3][rawValue-1]}
    var icon:String {["face.smiling","sun.max","arrow.up.forward","arrow.uturn.left","fork.knife","heart"][rawValue-1]}
}
struct Pose {
    var t = 0.0, walk = 0.0, stride = 0.0, nap = 0.0, tap = 0.0, flip = 0.0, call = 0.0, look = 0.0
    var right = false, both = false
    var heading = Double.nan, stretch = 0.0, run = 0.0
    var sleepMark=1.0
    var belly=0.0, cuddle=0.0, bat=0.0, duck=0.0, watch=0.0
    var typing=0.0, pawL=0.0, pawR=0.0, raised=0.0
    var photoAction=0, photoPhase=0.0, keySide=0.0, carrier=false
    var huntCell:Int = -1, huntSide=1.0, huntFlash=0.0
    var suppressCallBubble = false
    var holdSeatedSide = false
    var customBeat: PawCustomAction.Beat?
    var customSheet: UUID?
    // The pet and the separately composited fetch ball share this turn.
    var carryTurn:Double?
}
struct KeyMotion {
    private var left = -100.0, right = -100.0, first = -100.0, latest = -100.0
    private var isLeft = false
    private var initial=0.0
    private let hold=1.26
    private func level(_ time:Double)->Double {
        func curve(_ x:Double)->Double {let v=min(1,max(0,x));return v*v*(3-2*v)}
        return (initial+(1-initial)*curve((time-first)/0.23))*(1-curve((time-latest-hold)/0.54))
    }
    mutating func hit(_ time:Double) {
        if time-latest>hold {
            initial=level(time)
            first=time
        }
        latest=time
        // Let a paw complete its downstroke during very fast typing.
        guard time-max(left,right)>0.077 else {return}
        // Bring the first paw down after the keyboard has unfolded.
        let strike=max(time,first+0.225*(1-initial))
        isLeft.toggle()
        if isLeft {left=strike} else {right=strike}
    }
    func sample(_ time:Double)->(level:Double,left:Double,right:Double,side:Double){
        func ramp(_ s:Double)->Double {let u=max(0,min(1,s));return u*u*(3-2*u)}
        func paw(_ stamp:Double)->Double {
            let u=time-stamp
            return ramp(u/0.086)-1.17*ramp((u-0.09)/0.071)+0.17*ramp((u-0.161)/0.085)
        }
        // Hold the last pressed side until the opposite paw is ready.
        let side:Double=(left>right ? -1:1)*(time<max(left,right) ? -1:1)
        return (level(time),paw(left),paw(right),side)
    }
}
func saved(_ f:()->Void) { NSGraphicsContext.saveGraphicsState(); f(); NSGraphicsContext.restoreGraphicsState() }
func translate(_ x: Double, _ y: Double) { NSGraphicsContext.current!.cgContext.translateBy(x:x,y:y) }
func scale(_ x: Double,_ y: Double) { NSGraphicsContext.current!.cgContext.scaleBy(x:x,y:y) }
func fill(_ path: NSBezierPath, _ color: C?,_ border:C?=nil,_ w: Double=2.6) {
    if let color {color.setFill(); path.fill()}
    if let border {border.setStroke(); path.lineWidth=w; path.lineCapStyle = .round; path.lineJoinStyle = .round; path.stroke()}
}
func oval(_ x: Double,_ y: Double,_ w: Double,_ h: Double) -> NSBezierPath {
    NSBezierPath(ovalIn:NSRect(x:x-w/2,y:y-h/2,width:w,height:h))
}
func label(_ str:String,_ x:Double,_ y:Double,_ size:Double,_ fg:C=ink) {
    let a:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size, weight:.heavy),.foregroundColor:fg]
    let s=str as NSString
    s.draw(at:CGPoint(x:x-s.size(withAttributes:a).width/2,y:y-s.size(withAttributes:a).height/2),withAttributes:a)
}
// Each sheet contains twelve 320-point cells, normalized to a shared paw line.
// Decode them once. All three panels and the status menu share these images.
enum Portraits {
    static var outlined=prefs.bool(forKey:"photoOutline")
    private static var rimReady=false
    static var frames:[[CGImage]] {outlined && rimReady ? sticker:plain}
    static var extra:[[CGImage]] {outlined && rimReady ? stickerMotion:plainMotion}
    static var hunt:[[CGImage]] {outlined && rimReady ? stickerHunt:plainHunt}
    static var flow:[[CGImage]] {outlined && rimReady ? stickerFlow:plainFlow}
    // IDs 48 and 49 belong to Xiaobai's extra sleeping poses.
    static let firstInbetween = 50
    static private(set) var expandedMotion = false
    static func restoreExpansion(from defaults:UserDefaults) {
        // Upgrade the original per-pet preference exactly once.
        if let legacy=defaults.object(forKey:"liu60") as? Bool {
            if defaults.object(forKey:"expandedMotion")==nil {
                defaults.set(legacy,forKey:"expandedMotion")
            }
            defaults.removeObject(forKey:"liu60")
        }
        selectExpandedMotion(defaults.bool(forKey:"expandedMotion"))
    }

    // The builtin sheets are independent. In standard mode none are decoded.
    // Each atlas is cached on first use. A missing extra cannot affect other pets.
    private static let baiBetween = loadBetween("bai")
    private static let liuBetween = loadBetween("liu")
    private static let fanBetween = loadBetween("fan")
    private static func loadBetween(_ name:String) -> [CGImage] {
        guard let sheet=loadPNG(name+"-between",width:1280,height:960) else {return []}
        return cells(sheet)
    }
    private static func between(_ pet:Pet)->[CGImage] {
        switch pet {
        case .bai: return baiBetween
        case .liu: return liuBetween
        case .fan: return fanBetween
        case .guest: return []
        }
    }
    static func selectExpandedMotion(_ enabled:Bool) {
        expandedMotion=enabled
    }
    static func isExpanded(_ pet:Pet, custom:PhotoPet?) -> Bool {
        expandedMotion && hasExtraFrames(pet, custom: custom)
    }
    static func hasExtraFrames(_ pet:Pet, custom:PhotoPet?) -> Bool {
        if let custom {return custom.hasInbetweens}
        return between(pet).count==12
    }

    private static let betweenStickers: [[CGImage]] = ["bai","liu","fan"].map { name in
        guard let source=loadPNG(name+"-between",width:1280,height:960) else {return []}
        return cells(outlineImage(source))
    }
    private static let fallbackIDs=[4,5,6,7,16,17,18,19,39,38,37,36]
    private static var betweenRimReady=false
    static func inbetween(_ pet:Pet, custom:PhotoPet?, id:Int, plain:Bool=false) -> CGImage {
        let index=id-firstInbetween
        // A replacement roster may still have a queued turn from the old pet.
        let key=fallbackIDs.indices.contains(index) ? fallbackIDs[index] : 0
        if let custom {
            return custom.inbetween(index,plain:plain) ?? (plain ? custom.frames[key]:custom.frame(key))
        }
        if !plain && outlined && betweenRimReady && betweenStickers[pet.modelIndex].indices.contains(index) {
            return betweenStickers[pet.modelIndex][index]
        }
        let images=between(pet)
        return images.indices.contains(index) ? images[index] : plainImage(pet:pet,cellID:key)
    }
    static var sleepingBai:CGImage? {outlined && rimReady ? stickerBackSleep:plainBackSleep}
    static var sideSleepingBai:CGImage? {outlined && rimReady ? stickerSideSleep:plainSideSleep}
    private static let plainBackSleep=loadPNG("bai-back-sleep",width:320,height:320)
    private static let plainSideSleep=loadPNG("bai-side-sleep",width:320,height:320)
    private static let stickerBackSleep=plainBackSleep.map {outlineImage($0)}
    private static let stickerSideSleep=plainSideSleep.map {outlineImage($0)}
    private static let plainFlow=load("-flow")
    private static let stickerFlow=load("-flow",outline:true)
    private static let plainHunt=load("-hunt")
    private static let stickerHunt=load("-hunt",outline:true)
    private static let plain=load("")
    private static let plainMotion=load("-motion")
    private static let sticker=load("",outline:true)
    private static let stickerMotion=load("-motion",outline:true)
    private static let context=CIContext(options:[.cacheIntermediates:false])
    static func prepareOutline(refresh:@escaping ()->Void) {
        let includeExtra = expandedMotion && !betweenRimReady
        guard outlined && (!rimReady || includeExtra) else {return}
        DispatchQueue.global(qos:.userInitiated).async {
            guard sticker.count==3,stickerMotion.count==3,stickerHunt.count==3,stickerFlow.count==3 else {return}
            _=stickerBackSleep
            _=stickerSideSleep
            if includeExtra { _=betweenStickers }
            DispatchQueue.main.async {
                rimReady=true
                if includeExtra {betweenRimReady=true}
                refresh()
            }
        }
    }

    // Build the optional white keyline once per sheet. Each frame has 18 px
    // of transparent padding, so neighbouring silhouettes stay independent.
    static func outlineImage(_ source:CGImage)->CGImage {
        let image=CIImage(cgImage:source)
        let alpha=CIVector(x:0,y:0,z:0,w:1)
        let white=image.applyingFilter("CIColorMatrix",parameters:[
            "inputRVector":alpha,"inputGVector":alpha,"inputBVector":alpha,"inputAVector":alpha])
        let rim=white.applyingFilter("CIMorphologyMaximum",parameters:["inputRadius":6.5])
            .applyingGaussianBlur(sigma:0.75)
        let result=image.composited(over:rim).cropped(to:image.extent)
        return context.createCGImage(result,from:image.extent) ?? source
    }
    private static func loadPNG(_ name:String,width:Int,height:Int)->CGImage? {
        guard let url=Bundle.main.url(forResource:name,withExtension:"png",subdirectory:"Portraits"),
              let source=CGImageSourceCreateWithURL(url as CFURL,nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let image=CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
              image.width==width,image.height==height else {return nil}
        return image
    }
    private static func cells(_ sheet:CGImage)->[CGImage] {
        (0..<12).compactMap { i in
            sheet.cropping(to:CGRect(x:(i%4)*320,y:(i/4)*320,width:320,height:320))
        }
    }
    private static func load(_ suffix:String,outline:Bool=false)->[[CGImage]] {
        var result=[[CGImage]]()
        for file in ["bai","liu","fan"] {
            guard let atlas=loadPNG(file+suffix,width:1280,height:960) else {return []}
            let sheet=outline ? outlineImage(atlas):atlas
            let frames=cells(sheet)
            guard frames.count==12 else {return []}
            result.append(frames)
        }
        return result
    }
    static var available:Bool {
        [plain,plainMotion,plainHunt,plainFlow].allSatisfy { $0.count==Pet.allCases.count }
    }

    /// Always returns the un-outlined pure-fur CGImage for accurate silhouette anatomy fitting & garment masking.
    static func plainImage(pet: Pet, cellID: Int) -> CGImage {
        if (firstInbetween..<(firstInbetween+12)).contains(cellID) {
            return inbetween(pet,custom:nil,id:cellID,plain:true)
        }
        switch cellID / 12 {
        case 0: return plain[pet.modelIndex][cellID]
        case 1: return plainMotion[pet.modelIndex][cellID - 12]
        case 2: return plainHunt[pet.modelIndex][cellID - 24]
        case 3: return plainFlow[pet.modelIndex][cellID - 36]
        default:
            let sleep = cellID == 49 ? plainSideSleep : plainBackSleep
            return sleep ?? plain[pet.modelIndex][11]
        }
    }
}

func drawPet(_ pet:Pet,_ p:Pose,transition:PhotoTransition?=nil,clock:Double=0,builtin:Bool=false,night:Bool=false,overrideCustom:PhotoPet?=nil,previewWardrobe:PetWardrobe?=nil) {
    let custom:PhotoPet? = builtin ? nil : (overrideCustom ?? PhotoPet.custom(for: pet))
    let heading = p.heading.isNaN ? (p.right ? 0.78 : -0.78) : p.heading
    let eyesClosed=PhotoMotion.draw(custom?.record.actor ?? Pet.allCases[pet.modelIndex],p,heading,transition:transition,clock:clock,custom:custom,previewWardrobe:previewWardrobe)
    if p.huntCell<0 { PhotoPlay.draw(pet,p) }
    if p.huntFlash>0 { PawHunt.flash(pet,p) }
    if eyesClosed && p.nap>0.54 && p.huntCell<0 && p.photoAction==0 && (p.flip<=0 || p.flip>=1) {
        let d = sin(heading)>0 ? -1.0:1.0
        // Keep both marks above the head, clear of the back and white outline.
        let high=pet.dog ? 29-13*p.belly : (pet == .fan ? 29.0:22.0)-7*p.cuddle
        let dx = -d*(pet.dog ? 19+11*p.belly:20-5*p.cuddle)
        let driftX = -9*d
        let fade=(p.nap-0.84)/0.16
        var opacity=p.sleepMark*min(1,max(0,fade))
        if pet == .liu {opacity*=max(0,1-3*p.cuddle)}
        if pet.dog {opacity*=1-0.9*sin(p.belly * .pi)}
        let drift=sin(p.t*2.1)*1.8
        label("z",dx,-10-high+drift,11,rgb(night ? 0xf7e7ca:0x716655).withAlphaComponent(opacity))
        label("Z",dx+driftX,-20-high+drift,14,rgb(night ? 0xfff5e3:0x615644).withAlphaComponent(opacity))
    }
    if p.call>0.25 && !p.suppressCallBubble {
        let y = -69.0-p.call*3
        let b=oval(0,y,47,21)
        fill(b,.white,rgb(0x222222),1.6)
        label((custom?.record.dog ?? pet.dog) ? "汪!" : "喵!",0,y,14)
    }
}
