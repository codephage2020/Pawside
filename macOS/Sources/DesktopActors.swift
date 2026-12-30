import AppKit
import AudioToolbox
import CoreAudio
import QuartzCore

func audioWord(_ device:AudioObjectID, _ prop:AudioObjectPropertySelector, _ scope:AudioObjectPropertyScope, channel:UInt32=0) -> UInt32? {
    var addr=AudioObjectPropertyAddress(mSelector:prop,mScope:scope,mElement:channel)
    var value:UInt32=0, length:UInt32=4
    guard AudioObjectHasProperty(device,&addr), AudioObjectGetPropertyData(device,&addr,0,nil,&length,&value)==0 else {return nil}
    return value
}
struct Output:Equatable {
    let id:UInt32, level:UInt32, muted:Bool
    static func read()->Output? {
        let bus=kAudioDevicePropertyScopeOutput
        guard let id=audioWord(AudioObjectID(kAudioObjectSystemObject),kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal),
              let level=audioWord(id,kAudioHardwareServiceDeviceProperty_VirtualMainVolume,bus) ?? audioWord(id,kAudioDevicePropertyVolumeScalar,bus) ?? audioWord(id,kAudioDevicePropertyVolumeScalar,bus,channel:1) else {return nil}
        return Output(id:id,level:level,muted:audioWord(id,kAudioDevicePropertyMute,bus)==1)
    }
}
final class Sprite:NSView {
    let pet:Pet
    var pose=Pose()
    let transition=PhotoTransition(cacheWardrobe:true)
    var residual=CGPoint.zero
    var caughtTime = -100.0
    var factor=0.5
    var overridePet:Pet?
    var overrideCustom:PhotoPet?
    private(set) var agentWardrobe: PetWardrobe?
#if !PAW_LITE
    private var speaker: String?
    private var codexOutfit: Int?
    private var dressedMember: RosterMember?
    private var wardrobeRevision = -1

    func dress(for source: String?, number: Int?, member: RosterMember, revision: Int) {
        guard source != speaker || number != codexOutfit ||
                (source != nil && (dressedMember != member || wardrobeRevision != revision)) else { return }
        speaker = source
        codexOutfit = number
        dressedMember = member
        wardrobeRevision = revision
        let previous = agentWardrobe
        agentWardrobe = nil
        if let target = number.map(PawLookTarget.codexSlot) ?? source.flatMap(PawLookTarget.named) {
            let looks = PawAgentLooks.load(member)
            if looks.enabled, looks[target] != .daily {
                agentWardrobe = looks.wardrobe(for: target, daily: PawWardrobeStore.shared.wardrobe(for: member))
            }
        }
        if previous != agentWardrobe { needsDisplay = true }
    }
#endif
    var forceBuiltin=false
    var shiftVisual:ShiftOverlayVisual?
    override var isFlipped:Bool {true}
    init(_ pet:Pet, canvasSize:CGSize = CGSize(width:200,height:200)){
        self.pet=pet
        super.init(frame:NSRect(origin:.zero,size:canvasSize))
    }
    required init?(coder:NSCoder){fatalError()}
    override func draw(_ dirtyRect:NSRect){
        NSGraphicsContext.current!.cgContext.clear(bounds)
        let renderPet = overridePet ?? pet
        saved {
            translate(bounds.midX+residual.x,bounds.midY-residual.y)
            scale(factor,factor)
            Effects.behind(renderPet,pose)
            drawPet(renderPet,pose,transition:transition,clock:now(),builtin:forceBuiltin,overrideCustom:overrideCustom,previewWardrobe:overridePet == nil ? agentWardrobe : nil)
            Effects.above(renderPet,pose,caughtAge:pose.t-caughtTime)
            if let shiftVisual {
                ShiftOverlayRenderer.drawMark(shiftVisual, pet: renderPet)
            }
        }
        if let shiftVisual {
            ShiftOverlayRenderer.drawBubble(shiftVisual, in: bounds, factor: factor)
        }
    }
}
// Most movement stays inside a transparent, layer-backed viewport. Moving
// the window itself on every sample can block the main thread in WindowServer.
// The sprite keeps its original drawing area and its own input coordinates.
final class MotionViewport {
    let panel:NSPanel
    private let canvas:NSView
    private let sprite:NSView
    private static let margin=CGSize(width:188,height:112)

    init(_ sprite:NSView) {
        self.sprite=sprite
        let pad=Self.margin
        let bounds=NSRect(origin:.zero,size:CGSize(width:sprite.bounds.width+2*pad.width,
                                                   height:sprite.bounds.height+2*pad.height))
        canvas=NSView(frame:bounds)
        canvas.wantsLayer=true
        sprite.wantsLayer=true
        sprite.layerContentsRedrawPolicy = .onSetNeedsDisplay
        sprite.setFrameOrigin(CGPoint(x:pad.width,y:pad.height))
        canvas.addSubview(sprite)
        let panel=NSPanel(contentRect:bounds,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        self.panel=panel
        panel.contentView=canvas
        panel.backgroundColor = .clear
        panel.isOpaque=false; panel.hasShadow=false
        panel.ignoresMouseEvents=true;panel.hidesOnDeactivate=false
        panel.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.cursorWindow))-1)
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.stationary,.ignoresCycle]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed=false
    }

    var spriteFrame:CGRect {
        let shift=canvas.layer?.sublayerTransform ?? CATransform3DIdentity
        let origin=panel.frame.origin
        return sprite.frame.offsetBy(dx:origin.x+shift.m41,dy:origin.y+shift.m42)
    }

    @discardableResult
    func place(at point:CGPoint, centered:Bool=false) -> CGPoint {
        let pad=Self.margin
        let frame=panel.frame
        let scale=panel.backingScaleFactor
        let x=round(point.x*scale)/scale, y=round(point.y*scale)/scale
        var dx=x-frame.midX, dy=y-frame.midY
        if centered || abs(dx)>pad.width || abs(dy)>pad.height {
            let origin=CGPoint(x:round(x-frame.width/2),y:round(y-frame.height/2))
            if origin != frame.origin {panel.setFrameOrigin(origin)}
            dx=x-panel.frame.midX
            dy=y-panel.frame.midY
        }
        if let layer=canvas.layer, layer.sublayerTransform.m41 != dx || layer.sublayerTransform.m42 != dy {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.sublayerTransform=CATransform3DMakeTranslation(dx,dy,0)
            CATransaction.commit()
        }
        return CGPoint(x:point.x-x,y:point.y-y)
    }
}

final class ToySprite:NSView {
    var state:ToyFrame?
    var bubbles:BubblePlay?
    var clock=0.0, zoom=0.53
    override var isFlipped:Bool {true}
    override func draw(_ dirtyRect:NSRect){
        NSGraphicsContext.current!.cgContext.clear(bounds)
        guard let state else {return}
        saved {
            translate(bounds.midX,bounds.midY)
            scale(zoom,zoom)
            if let bubbles {bubbles.draw(clock:clock,lift:state.lift);return}
            drawToy(state.kind,clock:clock,angle:state.angle,lift:state.lift,alpha:state.alpha,
                    scaleFactor:state.scaleFactor,shadow:state.shadow)
        }
    }
}
final class Buddy {
    let sprite:Sprite
    private let viewport:MotionViewport
    var panel:NSPanel {viewport.panel}
    var spriteFrame:CGRect {viewport.spriteFrame}
    var pos=CGPoint.zero, initialized=false, raised=0.0
    var velocity=CGPoint.zero
    // Critical damping keeps the previous direction through a bend and settles
    // without overshoot. A moving virtual target caps cross-screen sprints.
    func follow(_ target:CGPoint,dt:Double,index:Int,screen:CGFloat,upright:Double){
        let dx=target.x-pos.x,dy=target.y-pos.y
        let d=hypot(dx,dy)
        let omega=19.3/(1+0.217*Double(index))
        let limit=max(1120,screen*0.83)*(1+0.88*ease((d-250)/630))
        let fraction=min(1,2*limit/(omega*max(0.01,d)))
        let h=dt*(0.13+0.87*upright)
        let decay=exp(-omega*h)
        let a=1-(1+omega*h)*decay,b=h*decay
        let x=dx*fraction,y=dy*fraction
        pos.x+=x*a+velocity.x*b;pos.y+=y*a+velocity.y*b
        velocity.x=(velocity.x*(1-omega*h)+x*omega*omega*h)*decay
        velocity.y=(velocity.y*(1-omega*h)+y*omega*omega*h)*decay
    }
    var lastSocial:Pose?
    var arrival:TypingArrival?
    var returnStart = -10.0, returnDuration=0.35
    var stride=0.0, motion=0.0, angle=0.0, speed=0.0, nap=0.0, wake = -10.0
    init(_ pet:Pet, canvasSize:CGSize = CGSize(width:200,height:200)) {
        sprite=Sprite(pet, canvasSize:canvasSize)
        viewport=MotionViewport(sprite)
    }
    func locate(_ pt:CGPoint) {
        sprite.residual=viewport.place(at:pt,centered:!initialized)
    }
}
let now = { ProcessInfo.processInfo.systemUptime }
func ease(_ s:Double)->Double {let x=min(1,max(0,s));return x*x*(3-2*x)}
func eventTime(_ e:CGEventType,_ t:Double)->Double { t-CGEventSource.secondsSinceLastEventType(.combinedSessionState,eventType:e) }
