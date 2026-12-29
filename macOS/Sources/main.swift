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
            drawPet(renderPet,pose,transition:transition,clock:now(),builtin:forceBuiltin,overrideCustom:overrideCustom)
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
final class Family:NSObject, NSApplicationDelegate,NSMenuDelegate {
    var buddies=[Buddy]()
    let toySprite=ToySprite(frame:NSRect(x:0,y:0,width:220,height:320))
    private lazy var toyViewport=MotionViewport(toySprite)
    var toyPanel:NSPanel {toyViewport.panel}
    func displayToy(_ state:ToyFrame?,_ clock:Double) {
        guard let state else {
            if toySprite.state != nil {toyPanel.orderOut(nil);toySprite.state=nil}
            return
        }
        toySprite.state=state;toySprite.clock=clock;toySprite.zoom=zoom
        let pt=state.position
        toyViewport.place(at:pt,centered:!toyPanel.isVisible)
        toySprite.needsDisplay=true
        if !toyPanel.isVisible {toyPanel.orderFrontRegardless()}
    }
    var active=[Buddy]()
    var status:NSStatusItem!
    let menu=NSMenu()
    private var house:PawHouseWindowController?
    private var popover:MenuBarPopoverController?
    private let appState = MainActor.assumeIsolated { AppState() }
    private let bridgeHub = MainActor.assumeIsolated { PawBridgeHub(settings: CommandLine.arguments.contains("--check") ? PawBridgeSettings() : nil) }
    private let petOverlay = MainActor.assumeIsolated { PawPetOverlayController() }
    private let playDock = MainActor.assumeIsolated { PawPlayDockController() }
    private let quickPlay = MainActor.assumeIsolated { PawQuickPlayController() }
    private var playHotKey: PawGlobalHotKey?
    private var escWasDown = false
    private var pluginBeatOwner: String?
    private var pluginGestureOwner: String?
    private var bridgeStarted = false
    private var commandReceiverID: String?
    private var textService: PawTextService?
    private var reaction: PawReaction?
    private var lastNotifiedFocusing: Bool?
    private var pendingNotice = ""
    private var activeRoster = ActiveRoster.trio
    private var pendingRoster: ActiveRoster?
    private var rosterSlots = [RosterSlot]()
    private var photoCache = [String: PhotoPet]()
    private let pawCursor = PawCursor()
    private var pawCursorEnabled = prefs.bool(forKey: PawCursor.preferenceKey)
    private var highFrameRate = prefs.object(forKey: "highFrameRate") as? Bool ?? true
    private var optionTouchEnabled = !(prefs.object(forKey:"disableOptionTouch") as? Bool ?? false)
    private var shiftAnimateOnSwitch = (prefs.object(forKey:"pawShiftAnimateOnSwitch") as? Bool) ?? true
    private var shiftSoundEnabled = (prefs.object(forKey:"pawShiftSoundEnabled") as? Bool) ?? true
    private var shiftStyle = ShiftStyle.current
    private var shiftAutoMinutes = prefs.integer(forKey:"pawShiftAutoMinutes")
    private var lastAutoShiftAt = now()
    private var shiftSession: ShiftChangeSession?
    private var lastShiftScenario: ShiftScenario?
    private lazy var shiftOutBuddy = Buddy(.bai, canvasSize: CGSize(width: 260, height: 240))
    private lazy var shiftInBuddy = Buddy(.liu, canvasSize: CGSize(width: 260, height: 240))
    private let photoQueue=OperationQueue()
    private var loadingPhoto:String?
    private var selectionNumber=0
    private var revealAfterRestore=false
    private var loadedPhoto:PhotoPet?
    private var previewing=false
    private var previewStart=0.0
    private var photoRequest:PhotoActivity?
    private var photoStart:Double?
    private var photoTiming=1.0
    private static let zoomFactors=[0.53,0.38,0.76]
    private static func savedIndex(_ key:String,count:Int)->Int {
        let index=prefs.integer(forKey:key)
        return (0..<count).contains(index) ? index:0
    }
    private var corner=Family.savedIndex("photoCorner",count:3)
    private var cornerScreen:NSScreen?
    private var fixed:Bool {(1...2).contains(corner)}
    private var allowPhotoSpin = !prefs.bool(forKey:"skipPhotoSpin")
    var paused=false, quiet=(prefs.object(forKey:"quiet") as? Bool ?? true)
    var mode=Family.savedIndex("mode",count:Pet.allCases.count+1)
    var size=Family.savedIndex("size",count:Family.zoomFactors.count)
    private var squadScaleLimit = Double.infinity
    var zoom:Double { min(Self.zoomFactors[size], squadScaleLimit) }
    var pointer=NSEvent.mouseLocation, last=now(), lastMove=now(), tap = -10.0, roll = -10.0, call = -10.0
    var side=1.0, both=false, voice=0
    private let voices = VoiceLibrary(root:PetRecord.library.appendingPathComponent("Voices",isDirectory:true))
    private var voicePanel: VoicePanel?
    private var callDuration = 0.82
    var output:Output?
    var scene:FamilyScene?
    private let clickInput=ClickInput()
    private var pursuit:PawHunt?
    private var huntStart = -10.0, huntNumber=0
    private var cornerHit:ClickInput.Hit?
    private var cornerRelease = -10.0
    var mousePlay:MousePlay?
    private var bubbles:BubblePlay?
    private let deskTime=DeskTime()
    var throwing=false
    var fetchGame:FetchGame?
    var sceneStart = -10.0
    var director=IdleDirector()
    var nextScene=Double.infinity
    var pendingScene:Int?
    var requestTime = -10.0
    var layerOrder=[Int]()
    var smoke=CommandLine.arguments.contains("--check")
    private let clock=PetClock()
    private var cadence=DesktopCadence()
    private var limitCheck = -1.0
    private var boostAllowed=false
    var keyboardEnabled = !(prefs.object(forKey:"disableTyping") as? Bool ?? true)
    var typing=KeyMotion()
    let writing=TypingSpace()
    var lastClick:CGPoint?
    var clickTime = -100.0
    var clickOwner:pid_t=0
    var companions:TypingGroup?
    var lastTypist:Pet?
    var parked:Bool {companions != nil}
    // Read just the session-wide count. There is no event payload or key identity.
    private var tracksKeys: Bool { keyboardEnabled && clickInput.trackTyping }
    func keyCount()->UInt32 { tracksKeys ? CGEventSource.counterForEventType(.combinedSessionState,eventType:.keyDown) : 0 }
    var previousCount:UInt32=0
    @objc func toggleKeyboard(){
        if !keyboardEnabled && !smoke {
            let alert=NSAlert()
            alert.messageText="打字时让它在旁边陪你？"
            let scope = MainActor.assumeIsolated { self.bridgeHub.plugins.linkedTypingOnly } ? "已关联打字动作的应用" : "所有应用"
            alert.informativeText="生效范围为\(scope)。爪爪在本机使用按键次数和最近一次点击的位置判断何时拍爪、在哪儿避让。已授权辅助功能时，还会读取输入区域和光标位置。\n\n输入内容始终留在原应用。位置和计数只在内存中使用。你可以随时在「设置 → 插件」关闭。"
            alert.addButton(withTitle:"开启打字互动")
            alert.addButton(withTitle:"保持关闭").keyEquivalent="\u{1b}"
            guard alert.runModal() == .alertFirstButtonReturn else {return}
        }
        keyboardEnabled.toggle()
        MainActor.assumeIsolated { self.refreshTypingScope() }
        if !smoke {prefs.set(!keyboardEnabled,forKey:"disableTyping")}
        if !keyboardEnabled {endWriting();lastClick=nil;clickOwner=0}
        typing=KeyMotion()
        previousCount=keyCount()
        syncAppState()
    }
    func applicationDidFinishLaunching(_ notification:Notification){
        guard NSRunningApplication.runningApplications(withBundleIdentifier:Bundle.main.bundleIdentifier ?? "local.pawtrio").count<=1 || smoke else {NSApp.terminate(nil);return}
        guard Portraits.available else {
            if smoke {
                fputs("Missing or invalid 2D portrait sheets\n",stderr)
                exit(EXIT_FAILURE)
            }
            let alert=NSAlert()
            alert.messageText="爪爪的动作图缺失或已损坏"
            alert.informativeText="请重新安装完整的客户端。"
            alert.addButton(withTitle:"退出")
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        clickInput.onPress={ [weak self] in
            guard let self, self.mousePlay == nil, !self.throwing else {return}
            self.frame()
        }
        Portraits.restoreExpansion(from:prefs)
        // Older clients stored a renderer choice. All pets now use the same frame library.
        if !smoke {prefs.removeObject(forKey:"appearance")}
        let welcome = !smoke && !prefs.bool(forKey:"studioWelcomed")
        if welcome && prefs.object(forKey:"mode")==nil {mode=1}
        // Apply the stored per-app scope before sampling any keystroke counts.
        clickInput.trackTyping=false
        photoQueue.maxConcurrentOperationCount=1
        photoQueue.qualityOfService = .userInitiated
        buddies=Pet.allCases.map{ Buddy($0) }
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image=NSImage(systemSymbolName:"pawprint.fill",accessibilityDescription:"爪爪")
        status.button?.target=self
        status.button?.action=#selector(handleStatusClick(_:))
        status.button?.sendAction(on:[.leftMouseUp,.rightMouseUp])
        setupAppState()
        preparePhotoRim()
        menu.delegate=self
        deskTime.picture={ [weak self] in
            guard let pet=self?.active.first?.sprite.pet else {return nil}
            return NSImage(size:NSSize(width:72,height:72),flipped:true){_ in
                saved{translate(36,39);scale(0.63,0.63);drawPet(pet,Pose(t:1.2))}
                return true
            }
        }
        deskTime.onChange={ [weak self] in
            guard let self else {return}
            self.updatePresence()
            self.syncAppState()
            let focusing = self.deskTime.isFocusing
            if self.bridgeStarted && self.lastNotifiedFocusing != focusing {
                self.lastNotifiedFocusing = focusing
                MainActor.assumeIsolated { self.bridgeHub.notifyFocusChanged(focusing: focusing) }
            }
        }
        deskTime.onComplete={ [weak self] _ in
            guard let self, !self.paused else {return}
            self.playPhoto(PhotoActivity.stretch.rawValue)
        }
        deskTime.attach(status,testing:smoke)
        output=quiet ? nil:Output.read()
        let initialRoster = smoke ? ActiveRoster.trio : ActiveRoster.load(from:prefs,records:PetRecord.list(),welcome:welcome)
        applyRoster(initialRoster, persist:false)
        Timer.scheduledTimer(withTimeInterval:0.2,repeats:true){[weak self] _ in self?.checkVolume()}
        if !smoke {
            Timer.scheduledTimer(withTimeInterval:5.0,repeats:true){[weak self] _ in self?.checkAutoShift()}
            setupQuickPlayControls()
        }
        setupBridge()
        if smoke {test();return}
        if let file = MainActor.assumeIsolated({ self.appState.pluginImportURL }) {
            MainActor.assumeIsolated { self.appState.openPlugins(file: file) }
        } else if MainActor.assumeIsolated({ self.appState.pluginMarketID != nil }) || CommandLine.arguments.contains("--plugins") {
            openPlugins()
        } else if CommandLine.arguments.contains("--ai") {
            openAIHub()
        } else if CommandLine.arguments.contains("--wardrobe") {
            openHouse(tab: .wardrobe)
            prefs.set(true,forKey:"studioWelcomed")
        } else if CommandLine.arguments.contains("--studio") || welcome {
            openStudio()
            prefs.set(true,forKey:"studioWelcomed")
        }
    }
    @MainActor @objc private func handleStatusClick(_ sender:NSStatusBarButton){
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover?.close()
            let quick=NSMenu()
            let openItem=quick.addItem(withTitle:"打开爪爪小屋…",action:#selector(openStudio),keyEquivalent:"")
            openItem.target=self
            addStickerItem(to: quick)
            addAIItems(to: quick)
            let shiftItem=NSMenuItem(title:"换班",action:nil,keyEquivalent:"")
            shiftItem.image=NSImage(systemSymbolName:"arrow.left.arrow.right",accessibilityDescription:nil)
            shiftItem.submenu=buildShiftMenu()
            quick.addItem(shiftItem)
            quick.addItem(.separator())
            addMotionOptions(to:quick)
            quick.addItem(.separator())
            let visItem=quick.addItem(withTitle:paused ? "显示桌宠":"隐藏桌宠",action:#selector(togglePause),keyEquivalent:"")
            visItem.target=self
            quick.addItem(.separator())
            let quitItem=quick.addItem(withTitle:"退出爪爪",action:#selector(quit),keyEquivalent:"q")
            quitItem.target=self
            status.menu=quick
            status.button?.performClick(nil)
            status.menu=nil
            return
        }
        MainActor.assumeIsolated {
            if self.popover == nil { self.popover = MenuBarPopoverController(state:self.appState) }
            self.syncAppState()
            self.popover?.toggle(relativeTo:sender)
        }
    }
    private func setupAppState() {
        MainActor.assumeIsolated {
            let state = self.appState
            state.voices = self.voices
            state.refreshRecords()
            state.onSelectRoster = { [weak self] next in self?.applyRoster(next) }
            state.onToggleHidden = { [weak self] in self?.togglePause() }
            state.onSetPawCursor = { [weak self] enabled in self?.setPawCursor(enabled) }
            state.onSetHighFrameRate = { [weak self] enabled in self?.setHighFrameRate(enabled) }
            state.onSetExpandedMotion = { [weak self] enabled in self?.setExpandedMotion(enabled) }
            state.onSetCorner = { [weak self] index in
                let item = NSMenuItem(); item.tag = index
                self?.setCorner(item)
            }
            state.onSetSize = { [weak self] index in
                let item = NSMenuItem(); item.tag = index
                self?.resize(item)
            }
            state.onSetTempo = { [weak self] tempo in
                let item = NSMenuItem(); item.tag = tempo.rawValue
                self?.setPhotoTempo(item)
            }
            state.onToggleOutline = { [weak self] in self?.togglePhotoRim() }
            state.onToggleSpin = { [weak self] in self?.togglePhotoSpin() }
            state.onToggleKeyboard = { [weak self] in self?.toggleKeyboard() }
            state.onToggleQuiet = { [weak self] in self?.toggleSound() }
            state.onToggleOptionTouch = { [weak self] in
                guard let self else {return}
                self.optionTouchEnabled.toggle()
                if !self.smoke { prefs.set(!self.optionTouchEnabled, forKey:"disableOptionTouch") }
                self.syncAppState()
            }
            state.onWardrobeChanged = { [weak self] in
                guard let self else {return}
                for b in self.buddies { b.sprite.needsDisplay = true }
                self.refreshStudio()
            }
            state.onShiftNext = { [weak self] in self?.shiftToNext() }
            state.onShiftToMember = { [weak self] member in self?.shiftToMember(member) }
            state.onSetShiftStyle = { [weak self] style in self?.setShiftStyle(style) }
            state.onSetShiftAutoMinutes = { [weak self] mins in self?.setShiftAutoMinutes(mins) }
            state.onToggleShiftAnimate = { [weak self] in self?.toggleShiftAnimate() }
            state.onToggleShiftSound = { [weak self] in self?.toggleShiftSound() }
            state.onToggleToy = { [weak self] toy in
                guard let self else {return}
                switch toy {
                case .bubbles: self.toggleBubbles()
                case .feather: self.togglePlay()
                case .fetch: self.toggleFetch()
                case .none: self.endPlay()
                }
                self.syncAppState()
            }
            state.onPlayActivity = { [weak self] activity in
                self?.playPhoto(activity.rawValue)
            }
            state.onStartGroupScene = { [weak self] tag in
                let item = NSMenuItem(); item.tag = tag
                self?.startScene(item)
            }
            state.onGreet = { [weak self] in self?.hello() }
            state.onStartFocus = { [weak self] mins in
                guard let self else {return}
                self.endPlay()
                self.deskTime.startFocus(minutes:mins)
                self.syncAppState()
            }
            state.onToggleFocus = { [weak self] in
                self?.deskTime.toggleFocus()
                self?.syncAppState()
            }
            state.onEndFocus = { [weak self] in
                self?.deskTime.endFocus()
                self?.syncAppState()
            }
            state.onVoiceAudition = { [weak self] vpet in
                guard let self, !self.smoke, self.voices.play(self.voices.sound(vpet)) else { return 0.82 }
                return max(0.45, self.voices.player?.duration ?? 0.82)
            }
            state.onStopVoice = { [weak self] in self?.voices.stop() }
            state.onOpenMainWindow = { [weak self] tab in
                self?.openHouse(tab:tab)
            }
            state.onDismissPopover = { [weak self] in
                self?.popover?.close()
            }
            state.onQuit = { [weak self] in self?.quit() }
        }
        syncAppState()
    }
    private func syncAppState() {
        MainActor.assumeIsolated {
            let state = self.appState
            state.roster = self.pendingRoster ?? self.activeRoster
            state.refreshRecords()
            state.assignedSlots = self.rosterSlots.isEmpty ? state.assignedSlots : self.rosterSlots
            state.desktopHidden = self.paused
            state.pawCursorEnabled = self.pawCursorEnabled
            state.highFrameRate = self.highFrameRate
            state.expandedMotion = Portraits.expandedMotion
            state.corner = self.corner
            state.size = self.size
            state.tempo = PhotoTempo.current
            state.outlined = Portraits.outlined
            state.allowPhotoSpin = self.allowPhotoSpin
            state.keyboardEnabled = self.keyboardEnabled
            state.quiet = self.quiet
            state.optionTouchEnabled = self.optionTouchEnabled
            state.shiftAnimateOnSwitch = self.shiftAnimateOnSwitch
            state.shiftSoundEnabled = self.shiftSoundEnabled
            state.shiftStyle = self.shiftStyle
            state.shiftAutoMinutes = self.shiftAutoMinutes
            state.shiftNextText = self.shiftCountdownText()
            state.isShifting = self.shiftSession != nil
            state.activeToy = self.throwing ? .fetch : (self.bubbles != nil ? .bubbles : (self.mousePlay != nil ? .feather : .none))
            state.stageRevision &+= 1
            state.syncFocus(from:self.deskTime)
            let focusOn = self.deskTime.activeFocus != nil && !(self.deskTime.activeFocus?.paused ?? true)
            if PawWardrobeStore.shared.focusSmartActive != focusOn {
                PawWardrobeStore.shared.focusSmartActive = focusOn
                for b in self.buddies { b.sprite.needsDisplay = true }
            }
        }
    }
    private func openHouse(tab:PawTab?=nil) {
        MainActor.assumeIsolated {
            if self.house == nil {
                self.house = PawHouseWindowController(state:self.appState)
            }
            self.syncAppState()
            self.house?.show(tab:tab)
        }
    }
    func applyRoster(_ roster:ActiveRoster, persist:Bool=true, animateShift:Bool?=nil, forceStyle:ShiftStyle?=nil) {
        selectionNumber &+= 1
        let request = selectionNumber
        photoQueue.cancelAllOperations()
        let records = PetRecord.list()
        let slots = roster.assign(records:records)
        let normalized = ActiveRoster(members:slots.map(\.member))
        pendingRoster = normalized
        loadingPhoto = nil

        // Capture outgoing pet identity & live screen position BEFORE replacing roster/cache.
        let wantAnimate = (animateShift ?? shiftAnimateOnSwitch) && !smoke && !paused && slots.count == 1
        var capturedOutgoing: (spec: ShiftActorSpec, pos: CGPoint, hasPos: Bool)? = nil
        if wantAnimate, let incomingSlot = slots.first {
            if let running = shiftSession, running.incoming.member != incomingSlot.member {
                capturedOutgoing = (running.incoming, shiftInBuddy.pos, shiftInBuddy.initialized)
            } else if let currentSlot = rosterSlots.first, currentSlot.member != incomingSlot.member, !active.isEmpty {
                let spec = makeShiftActorSpec(from: currentSlot)
                let leadBuddy = buddies[currentSlot.slot.rawValue]
                capturedOutgoing = (spec, leadBuddy.pos, leadBuddy.initialized)
            }
        }

        let neededRecords = slots.compactMap(\.record).filter { photoCache[$0.id] == nil }
        let applyLoaded = { [weak self] (loaded:[String:PhotoPet]) in
            guard let self, self.selectionNumber == request else {return}
            self.pendingRoster = nil
            MainActor.assumeIsolated { self.appState.loadingIDs.removeAll() }
            // A failed frame set must never display a built-in under the user's name.
            // Keep the previous squad and its saved selection until the load succeeds.
            if let missing = neededRecords.first(where: { loaded[$0.id] == nil }) {
                if self.active.isEmpty {
                    let valid = normalized.members.filter { member in
                        guard let id = member.customID else { return true }
                        return loaded[id] != nil || self.photoCache[id] != nil
                    }
                    self.photoCache.merge(loaded) { _, new in new }
                    self.applyRoster(ActiveRoster(members: valid), persist: false, animateShift: false)
                } else {
                    self.syncAppState()
                }
                MainActor.assumeIsolated {
                    self.appState.showToast("「\(missing.name)」动作文件读取失败，请重新打开爪爪。", error: true, duration: 6)
                }
                return
            }
            self.activeRoster = normalized
            self.rosterSlots = slots
            if persist && !self.smoke { normalized.save(to:prefs) }
            self.lastAutoShiftAt = now()
            for (k,v) in loaded { self.photoCache[k] = v }
            // Keep cache bounded to active custom records so RAM stays lean.
            let activeIDs = Set(slots.compactMap { $0.record?.id })
            self.photoCache = self.photoCache.filter { activeIDs.contains($0.key) }
            PhotoPet.slots.removeAll()
            for s in slots {
                if let rec = s.record, let pet = self.photoCache[rec.id] {
                    PhotoPet.slots[s.slot] = pet
                }
            }
            PhotoPet.current = slots.compactMap { s in s.record.flatMap { self.photoCache[$0.id] } }.first
            self.mode = slots.count >= 3 ? 0 : (slots.first.map { $0.slot.rawValue + 1 } ?? 1)
            self.huntNumber = 0
            if let captured = capturedOutgoing, let incomingSlot = slots.first, !self.paused, !self.smoke {
                let incomingSpec = self.makeShiftActorSpec(from: incomingSlot)
                self.beginShiftChange(outgoing: captured.spec, incoming: incomingSpec, fromSpot: captured.pos, hasSpot: captured.hasPos, forceStyle: forceStyle)
            } else {
                self.show()
            }
            self.refreshStudio()
            if self.bridgeStarted {
                MainActor.assumeIsolated { self.bridgeHub.notifyRosterChanged() }
            }
        }

        if neededRecords.isEmpty {
            applyLoaded([:])
            return
        }
        MainActor.assumeIsolated {
            self.appState.loadingIDs = Set(neededRecords.map(\.id))
            self.appState.roster = normalized
        }
        if smoke {
            var loaded = [String:PhotoPet]()
            for rec in neededRecords {
                if let pet = try? PhotoPet(rec, sheets:rec.sheets()) { loaded[rec.id] = pet }
            }
            applyLoaded(loaded)
            return
        }
        photoQueue.addOperation { [weak self] in
            var loaded = [String:PhotoPet]()
            for rec in neededRecords {
                if let pet = try? PhotoPet(rec, sheets:rec.sheets()) { loaded[rec.id] = pet }
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.selectionNumber == request else {return}
                applyLoaded(loaded)
            }
        }
    }

    // MARK: - Shift Change (宠物换班互动)

    private func allShiftCandidates() -> [RosterMember] {
        let all = PetRecord.list()
        let orderedCustom = all.filter { $0.id != PetRecord.example.id } + all.filter { $0.id == PetRecord.example.id }
        return orderedCustom.map { RosterMember.custom(id: $0.id) } + Pet.allCases.map { RosterMember.builtin($0) }
    }

    private func makeShiftActorSpec(from slot: RosterSlot) -> ShiftActorSpec {
        let customPet = slot.record.flatMap { photoCache[$0.id] ?? PhotoPet.custom(for: slot.slot) }
        let vpet: VoicePet
        if let rec = slot.record {
            vpet = personalVoice(rec)
        } else {
            vpet = VoicePet.trio[slot.slot.modelIndex]
        }
        return ShiftActorSpec(
            member: slot.member,
            slot: slot.slot,
            custom: customPet,
            name: slot.displayName,
            isDog: slot.isDog,
            voicePet: vpet
        )
    }

    func shiftToNext(forceStyle: ShiftStyle? = nil) {
        // A squad has no implicit outgoing member. Let the user choose.
        if (pendingRoster ?? activeRoster).members.count > 1 {
            openHouse()
            MainActor.assumeIsolated { self.appState.showSquadPopover = true }
            return
        }
        let candidates = allShiftCandidates()
        guard candidates.count > 1 else { return }
        let current = (pendingRoster ?? activeRoster).members.first
        let nextMember: RosterMember
        if let current, let idx = candidates.firstIndex(of: current) {
            nextMember = candidates[(idx + 1) % candidates.count]
        } else {
            nextMember = candidates[0]
        }
        shiftToMember(nextMember, forceStyle: forceStyle)
    }

    func shiftToMember(_ member: RosterMember, forceStyle: ShiftStyle? = nil) {
        if paused { paused = false; show() }
        if activeRoster.members == [member] && pendingRoster == nil {
            let name = activeRoster.title(records: PetRecord.list())
            MainActor.assumeIsolated { self.appState.showToast("「\(name)」正在值班中～") }
            return
        }
        applyRoster(ActiveRoster(members: [member]), forceStyle: forceStyle)
    }

    func setShiftStyle(_ style: ShiftStyle) {
        shiftStyle = style
        if !smoke { ShiftStyle.current = style }
        syncAppState()
    }

    func setShiftAutoMinutes(_ minutes: Int) {
        shiftAutoMinutes = max(0, minutes)
        lastAutoShiftAt = now()
        if !smoke { prefs.set(shiftAutoMinutes, forKey: "pawShiftAutoMinutes") }
        syncAppState()
    }

    func toggleShiftAnimate() {
        shiftAnimateOnSwitch.toggle()
        if !smoke { prefs.set(shiftAnimateOnSwitch, forKey: "pawShiftAnimateOnSwitch") }
        syncAppState()
    }

    func toggleShiftSound() {
        shiftSoundEnabled.toggle()
        if !smoke { prefs.set(shiftSoundEnabled, forKey: "pawShiftSoundEnabled") }
        syncAppState()
    }

    private func shiftCountdownText() -> String {
        guard shiftAutoMinutes > 0, activeRoster.members.count == 1, pendingRoster == nil else { return "" }
        let total = Double(shiftAutoMinutes) * 60.0
        let remaining = max(0, total - (now() - lastAutoShiftAt))
        let mins = Int(ceil(remaining / 60.0))
        if mins <= 1 { return "即将自动换班" }
        return "约 \(mins) 分钟后换班"
    }

    private func checkAutoShift() {
        guard !smoke, shiftAutoMinutes > 0 else { return }
        let text = shiftCountdownText()
        MainActor.assumeIsolated {
            if self.appState.shiftNextText != text { self.appState.shiftNextText = text }
        }
        let interval = Double(shiftAutoMinutes) * 60.0
        guard now() - lastAutoShiftAt >= interval else { return }
        // Respect focus mode, toys, typing, hidden state, and multi-pet squads.
        guard !paused, !previewing, shiftSession == nil,
              !deskTime.isFocusing, mousePlay == nil, !throwing,
              pursuit == nil, !parked, activeRoster.members.count == 1, pendingRoster == nil else { return }
        shiftToNext()
    }

    private func beginShiftChange(outgoing: ShiftActorSpec, incoming: ShiftActorSpec, fromSpot: CGPoint, hasSpot: Bool, forceStyle: ShiftStyle?) {
        cancelShiftChange()
        updatePresence()
        endHunt()
        cornerHit = nil
        photoRequest = nil
        endPlay(); endWriting()
        lastClick = nil
        displayToy(nil, 0)
        scene = nil; pendingScene = nil; director.resetDelay(); layerOrder = []
        voices.stop()

        installDesktopSeats()
        for b in buddies {
            b.lastSocial = nil; b.returnStart = -10; b.returnDuration = 0.35; b.nap = 0; b.motion = 0; b.speed = 0; b.wake = -10; b.raised = 0
            b.initialized = false; b.velocity = .zero
            b.sprite.transition.reset()
            b.sprite.transition.discardWardrobe()
            b.panel.orderOut(nil)
        }
        typing = KeyMotion()
        previousCount = paused ? 0 : keyCount()
        if paused || smoke { clickInput.stop() } else { clickInput.start() }

        let cur = NSEvent.mouseLocation
        let screens = NSScreen.screens
        let screen = (hasSpot ? screens.first(where: { $0.frame.contains(fromSpot) }) : nil)
            ?? screens.first(where: { $0.frame.contains(cur) })
            ?? screens.first
        let rect = (fixed ? (cornerScreen ?? screen) : screen)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)

        let deskSpot: CGPoint
        if hasSpot && rect.insetBy(dx: -40, dy: -40).contains(fromSpot) {
            deskSpot = CGPoint(
                x: min(rect.maxX - 40, max(rect.minX + 40, fromSpot.x)),
                y: min(rect.maxY - 60, max(rect.minY + 34, fromSpot.y))
            )
        } else {
            let effectiveCorner = corner == 0 ? 2 : corner
            let f = zoom * incoming.slot.ratio
            if fixed {
                let anchorX = effectiveCorner == 1 ? rect.minX : rect.maxX
                let cornerSide: Double = effectiveCorner == 1 ? 1.0 : -1.0
                deskSpot = CGPoint(x: anchorX + (14 + f * 59) * cornerSide, y: rect.minY + 57 * f)
            } else {
                let cx = min(rect.maxX - 80, max(rect.minX + 80, cur.x))
                let cy = min(rect.maxY - 90, max(rect.minY + 57 * f, cur.y - 41 * f))
                deskSpot = CGPoint(x: cx + (14 + f * 59) * side, y: cy)
            }
        }

        let scenario = ShiftScenario.resolve(style: forceStyle ?? shiftStyle, previous: lastShiftScenario)
        lastShiftScenario = scenario

        shiftOutBuddy.sprite.overridePet = outgoing.slot
        shiftOutBuddy.sprite.overrideCustom = outgoing.custom
        shiftOutBuddy.sprite.forceBuiltin = outgoing.builtin
        shiftOutBuddy.sprite.transition.reset()
        shiftOutBuddy.initialized = false

        shiftInBuddy.sprite.overridePet = incoming.slot
        shiftInBuddy.sprite.overrideCustom = incoming.custom
        shiftInBuddy.sprite.forceBuiltin = incoming.builtin
        shiftInBuddy.sprite.transition.reset()
        shiftInBuddy.initialized = false

        let t = now()
        let finalFacingSide = fixed ? (corner == 1 ? 1.0 : -1.0) : side
        let session = ShiftChangeSession(
            outgoing: outgoing,
            incoming: incoming,
            scenario: scenario,
            deskSpot: deskSpot,
            screenRect: rect,
            finalSide: finalFacingSide,
            zoom: zoom,
            startTime: t
        )
        shiftSession = session
        lastAutoShiftAt = t
        lastMove = t
        MainActor.assumeIsolated {
            self.appState.isShifting = true
            self.appState.showToast("换班中：\(outgoing.name) → \(incoming.name)（\(scenario.title)）", duration: 3.4)
        }
        if !clock.isRunning { startClock() }
        stepShiftChange(t)
        wakeForAction()
    }

    private func stepShiftChange(_ t: Double) {
        guard let session = shiftSession else { return }
        if shiftSoundEnabled && !smoke && voicePanel?.editing != true && !deskTime.isFocusing {
            for vpet in session.consumeVoiceCues(at: t) {
                _ = voices.play(voices.sound(vpet))
            }
        }
        let sample = session.sample(at: t)

        // Render outgoing pet
        shiftOutBuddy.pos = sample.outgoing.pos
        shiftOutBuddy.locate(sample.outgoing.pos)
        shiftOutBuddy.initialized = true
        shiftOutBuddy.sprite.factor = sample.outgoing.factor
        shiftOutBuddy.sprite.pose = sample.outgoing.pose
        shiftOutBuddy.sprite.shiftVisual = sample.outgoing.visual
        shiftOutBuddy.panel.alphaValue = sample.outgoing.alpha
        if sample.outgoing.alpha > 0.01 {
            shiftOutBuddy.sprite.needsDisplay = true
            shiftOutBuddy.panel.orderFrontRegardless()
        } else {
            shiftOutBuddy.panel.orderOut(nil)
        }

        // Render incoming pet on top
        shiftInBuddy.pos = sample.incoming.pos
        shiftInBuddy.locate(sample.incoming.pos)
        shiftInBuddy.initialized = true
        shiftInBuddy.sprite.factor = sample.incoming.factor
        shiftInBuddy.sprite.pose = sample.incoming.pose
        shiftInBuddy.sprite.shiftVisual = sample.incoming.visual
        shiftInBuddy.panel.alphaValue = sample.incoming.alpha
        if sample.incoming.alpha > 0.01 {
            shiftInBuddy.sprite.needsDisplay = true
            shiftInBuddy.panel.orderFrontRegardless()
        } else {
            shiftInBuddy.panel.orderOut(nil)
        }

        updatePetOverlayAnchor(hidden: true)

        if sample.finished {
            finishShiftChange(snapToDesk: false, finalFrame: sample.incoming, at: t)
        }
    }

    private func finishShiftChange(snapToDesk: Bool, finalFrame: ShiftActorFrame? = nil, at t: Double = now()) {
        guard let session = shiftSession else { return }
        let landingPos = snapToDesk ? session.deskSpot : (finalFrame?.pos ?? shiftInBuddy.pos)
        let landingHeading = finalFrame?.pose.heading ?? (session.finalSide * 0.85)
        let landingFactor = finalFrame?.factor ?? (zoom * session.incoming.slot.ratio)

        cancelShiftChange()

        if let lead = active.first {
            lead.pos = landingPos
            lead.locate(landingPos)
            lead.initialized = true
            lead.velocity = .zero
            lead.angle = landingHeading
            lead.nap = 0; lead.motion = 0; lead.speed = 0; lead.raised = 0
            lead.sprite.factor = landingFactor
            lead.sprite.pose = Pose(t: t, heading: landingHeading)
            lead.sprite.needsDisplay = true
            lead.panel.alphaValue = 1
            lead.panel.orderFrontRegardless()
        }
        lastMove = t
        layerOrder = []
        layers(active.reversed().map { $0.sprite.pet.rawValue })
        syncAppState()
    }

    private func cancelShiftChange() {
        guard shiftSession != nil else { return }
        shiftSession = nil
        shiftOutBuddy.panel.orderOut(nil)
        shiftInBuddy.panel.orderOut(nil)
        shiftOutBuddy.sprite.overrideCustom = nil
        shiftInBuddy.sprite.overrideCustom = nil
        shiftOutBuddy.sprite.transition.discardWardrobe()
        shiftInBuddy.sprite.transition.discardWardrobe()
        shiftOutBuddy.sprite.shiftVisual = nil
        shiftInBuddy.sprite.shiftVisual = nil
        MainActor.assumeIsolated { self.appState.isShifting = false }
    }

    private func buildShiftMenu() -> NSMenu {
        let m = NSMenu(title: "换班")
        let nextItem = m.addItem(withTitle: activeRoster.members.count > 1 ? "编辑桌面小队…" : "立即轮换下一位", action: #selector(shiftNextAction), keyEquivalent: "")
        nextItem.target = self
        nextItem.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)
        m.addItem(.separator())

        let records = PetRecord.list()
        let orderedCustom = records.filter { $0.id != PetRecord.example.id } + records.filter { $0.id == PetRecord.example.id }
        for rec in orderedCustom {
            let member = RosterMember.custom(id: rec.id)
            let item = m.addItem(withTitle: rec.name, action: #selector(shiftPickMember(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = member
            item.state = activeRoster.members == [member] ? .on : .off
        }
        if !orderedCustom.isEmpty { m.addItem(.separator()) }
        for pet in Pet.allCases {
            let member = RosterMember.builtin(pet)
            let item = m.addItem(withTitle: "\(pet.name)　\(pet.breed)", action: #selector(shiftPickMember(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = member
            item.state = activeRoster.members == [member] ? .on : .off
            item.image = NSImage(size: NSSize(width: 24, height: 24), flipped: true) { _ in
                saved { translate(12, 13); scale(0.22, 0.22); drawPet(pet, Pose(t: 1.2), builtin: true) }
                return true
            }
        }

        m.addItem(.separator())
        let styleMenu = NSMenu(title: "换班剧情")
        for style in ShiftStyle.allCases {
            let si = styleMenu.addItem(withTitle: style.title, action: #selector(shiftPickStyle(_:)), keyEquivalent: "")
            si.target = self; si.tag = style.rawValue
            si.state = shiftStyle == style ? .on : .off
            si.image = NSImage(systemSymbolName: style.icon, accessibilityDescription: nil)
        }
        let styleItem = NSMenuItem(title: "换班剧情 · \(shiftStyle.shortTitle)", action: nil, keyEquivalent: "")
        styleItem.submenu = styleMenu
        m.addItem(styleItem)

        let autoMenu = NSMenu(title: "自动定时换班")
        for (mins, title) in [(0, "关闭"), (15, "每 15 分钟"), (30, "每 30 分钟"), (60, "每 60 分钟"), (120, "每 2 小时")] {
            let ai = autoMenu.addItem(withTitle: title, action: #selector(shiftPickAutoInterval(_:)), keyEquivalent: "")
            ai.target = self; ai.tag = mins
            ai.state = shiftAutoMinutes == mins ? .on : .off
        }
        let autoTitle = shiftAutoMinutes > 0 ? "自动换班 · 每 \(shiftAutoMinutes) 分钟" : "自动定时换班"
        let autoItem = NSMenuItem(title: autoTitle, action: nil, keyEquivalent: "")
        autoItem.submenu = autoMenu
        m.addItem(autoItem)
        return m
    }

    private func setupQuickPlayControls(registerShortcut:Bool=true) {
        MainActor.assumeIsolated {
            self.playDock.onSelectToy = { [weak self] toy in
                self?.switchToy(toy)
            }
            self.playDock.onStop = { [weak self] in
                self?.endPlay()
            }
            self.quickPlay.onSelectToy = { [weak self] toy in
                self?.switchToy(toy)
            }
            self.quickPlay.onSelectActivity = { [weak self] act in
                self?.playPhoto(act.rawValue)
            }
            self.quickPlay.onShiftNext = { [weak self] in
                self?.shiftToNext()
            }
        }
        guard registerShortcut else { return }
        // Global Option + P: instantly stop active toy, or summon Quick Play launcher right at cursor!
        playHotKey = PawGlobalHotKey(keyCode: 35, modifiers: 0x0800) { [weak self] in // kVK_ANSI_P + optionKey
            guard let self else { return }
            if self.mousePlay != nil || self.throwing {
                self.endPlay()
                return
            }
            let currentToy = self.currentActiveToy()
            MainActor.assumeIsolated {
                self.popover?.close()
                self.quickPlay.toggle(at: NSEvent.mouseLocation, activeToy: currentToy)
            }
        }
    }

    private func currentActiveToy() -> ActiveToy {
        throwing ? .fetch : (bubbles != nil ? .bubbles : (mousePlay != nil ? .feather : .none))
    }

    private func switchToy(_ toy: ActiveToy) {
        switch toy {
        case .bubbles: toggleBubbles()
        case .feather: togglePlay()
        case .fetch: toggleFetch()
        case .none: endPlay()
        }
    }

    private func syncPlayDock(screen: CGRect? = nil) {
        let toy = paused ? .none : currentActiveToy()
        MainActor.assumeIsolated {
            if toy == .none {
                self.playDock.hide()
            } else {
                self.playDock.sync(activeToy: toy, screen: screen)
            }
        }
    }

    private func addStickerItem(to menu: NSMenu, member: RosterMember? = nil) {
        let item = menu.addItem(withTitle: "做表情包…", action: #selector(openStickerMaker(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "face.smiling", accessibilityDescription: nil)
        item.representedObject = member
        item.target = self
    }

    @MainActor @objc private func openStickerMaker(_ item: NSMenuItem) {
        appState.openStickers(for: item.representedObject as? RosterMember)
        openHouse(tab: .stickers)
    }

    private func showPetContextMenu(at screenPoint: CGPoint, pet: Pet) {
        let context = NSMenu(title: displayName(for: pet))
        let member = rosterSlots.first(where: { $0.slot == pet })?.member
            ?? PhotoPet.custom(for: pet).map { RosterMember.custom(id: $0.record.id) }
            ?? .builtin(pet)
        addStickerItem(to: context, member: member)
        let shiftNext = context.addItem(withTitle: "换班 · 轮换下一位", action: #selector(shiftNextAction), keyEquivalent: "")
        shiftNext.target = self
        shiftNext.image = NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: nil)

        let pickSub = NSMenuItem(title: "点名换班", action: nil, keyEquivalent: "")
        pickSub.submenu = buildShiftMenu()
        context.addItem(pickSub)
        addAIItems(to: context)

        context.addItem(.separator())
        let bubbleItem = context.addItem(withTitle: bubbles == nil ? "扑泡泡" : "收起泡泡", action: #selector(toggleBubbles), keyEquivalent: "")
        bubbleItem.target = self
        bubbleItem.image = NSImage(systemSymbolName: "bubbles.and.sparkles", accessibilityDescription: nil)

        let featherOn = mousePlay != nil && bubbles == nil
        let featherItem = context.addItem(withTitle: featherOn ? "收起羽毛" : "挥羽毛", action: #selector(togglePlay), keyEquivalent: "")
        featherItem.target = self
        featherItem.image = NSImage(systemSymbolName: "wind", accessibilityDescription: nil)

        let fetchItem = context.addItem(withTitle: throwing ? "收起小球" : "抛接球", action: #selector(toggleFetch), keyEquivalent: "")
        fetchItem.target = self
        fetchItem.image = NSImage(systemSymbolName: "tennisball.fill", accessibilityDescription: nil)

        context.addItem(.separator())
        let petItem = context.addItem(withTitle: "摸摸头", action: #selector(requestPhoto(_:)), keyEquivalent: "")
        petItem.target = self; petItem.tag = PhotoActivity.petting.rawValue
        petItem.image = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: nil)

        let snackItem = context.addItem(withTitle: "喂零食", action: #selector(requestPhoto(_:)), keyEquivalent: "")
        snackItem.target = self; snackItem.tag = PhotoActivity.snack.rawValue
        snackItem.image = NSImage(systemSymbolName: "fork.knife", accessibilityDescription: nil)

        let greetItem = context.addItem(withTitle: "打个招呼", action: #selector(hello), keyEquivalent: "")
        greetItem.target = self
        greetItem.image = NSImage(systemSymbolName: "hand.wave.fill", accessibilityDescription: nil)

        context.addItem(.separator())
        let openItem = context.addItem(withTitle: "打开爪爪小屋…", action: #selector(openStudio), keyEquivalent: "")
        openItem.target = self

        context.popUp(positioning: nil, at: screenPoint, in: nil)
    }

    @objc private func shiftNextAction() {
        shiftToNext()
    }

    @objc private func shiftPickMember(_ sender: NSMenuItem) {
        if let member = sender.representedObject as? RosterMember {
            shiftToMember(member)
        }
    }

    @objc private func shiftPickStyle(_ sender: NSMenuItem) {
        if let style = ShiftStyle(rawValue: sender.tag) {
            setShiftStyle(style)
        }
    }

    @objc private func shiftPickAutoInterval(_ sender: NSMenuItem) {
        setShiftAutoMinutes(sender.tag)
    }
    private func updatePawCursor() {
        let visible = pawCursorEnabled && !paused && !smoke && !active.isEmpty
        pawCursor.update(visible ? PawCursorStyle(rosterSlots.first) : nil)
    }
    private func startClock(){
        guard !paused, !smoke, !active.isEmpty else {clock.stop();return}
        cadence=DesktopCadence()
        limitCheck = -1
        let screen=NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        clock.run(rate:60,screen:screen) { [weak self] in self?.frame() }
    }
    // An action can start between two sleep ticks. Sample it as soon as
    // the caller has finished setting up its pose, without re-entering frame().
    private func wakeForAction() {
        guard clock.isRunning, cadence.rate<60 else {return}
        DispatchQueue.main.async { [weak self] in
            guard let self, self.clock.isRunning, self.cadence.rate<60 else {return}
            self.frame()
        }
    }
    private func schedule(_ activity:DesktopCadence.Activity, at t:Double, on screen:NSScreen) {
        guard clock.isRunning else {return}
        if t>=limitCheck {
            let system=ProcessInfo.processInfo
            boostAllowed = !system.isLowPowerModeEnabled && system.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            limitCheck=t+0.5
        }
        let maximum=screen.maximumFramesPerSecond
        let ceiling=maximum>0 ? min(boostAllowed && clock.displayLinked ? 120:60,maximum) : 60
        cadence.update(at:t,activity:activity,ceiling:Double(ceiling),displayTick:clock.targetTime != nil,
                       highFrameRate:highFrameRate)
        clock.follow(screen,rate:cadence.rate)
        clickInput.wakeOnMotion(cadence.rate<=30 && !previewing)
    }
    func applicationDidChangeScreenParameters(_ notification:Notification) {
        if !buddies.isEmpty {startClock()}
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            if let file = urls.first(where: { $0.isFileURL && $0.pathExtension.lowercased() == "pawplugin" }) {
                if self.bridgeStarted { self.appState.openPlugins(file: file) }
                else { self.appState.pluginImportURL = file }
            } else if let find = urls.lazy.compactMap({ PawMarketSource.search(from: $0) }).first {
                // Deep links only navigate. Installation still requires local review.
                self.appState.pluginMarketID = find
                if self.bridgeStarted { self.appState.openPlugins() }
            }
            self.bridgeHub.openFromSystem(urls.filter { !$0.isFileURL && $0.host?.lowercased() != "plugins" })
        }
    }
    func applicationWillTerminate(_ notification:Notification) {
        pawCursor.update(nil)
        MainActor.assumeIsolated { self.bridgeHub.stop() }
        clock.stop();clickInput.stop()
    }

    // MARK: - AI Bridge & Embodied Pet Overlay

    private func slotKey(for pet: Pet) -> String {
        switch pet {
        case .bai: return "bai"
        case .liu: return "liu"
        case .fan: return "fan"
        case .guest(let index, _): return "guest-\(index)"
        }
    }

    private func displayName(for pet: Pet) -> String {
        if let slot = rosterSlots.first(where: { $0.slot == pet }) {
            return slot.displayName
        }
        if let custom = PhotoPet.custom(for: pet)?.record {
            return custom.name
        }
        return pet.name
    }

    private func activeRosterDescriptors() -> [PawPetDescriptor] {
        if !rosterSlots.isEmpty {
            return rosterSlots.map { slot in
                PawPetDescriptor(
                    id: slot.record?.id ?? slotKey(for: slot.slot),
                    name: slot.displayName,
                    kind: slot.record?.isGecko == true ? "gecko" : (slot.isDog ? "dog" : "cat"),
                    slot: slotKey(for: slot.slot),
                    isCustom: slot.record != nil
                )
            }
        }
        return active.map { buddy in
            let pet = buddy.sprite.pet
            let custom = PhotoPet.custom(for: pet)?.record
            return PawPetDescriptor(
                id: custom?.id ?? slotKey(for: pet),
                name: custom?.name ?? pet.name,
                kind: custom?.isGecko == true ? "gecko" : ((custom?.dog ?? pet.dog) ? "dog" : "cat"),
                slot: slotKey(for: pet),
                isCustom: custom != nil
            )
        }
    }

    private func resolveBuddy(for selector: String?) -> Buddy? {
        guard let raw = selector?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return active.first
        }
        let lower = raw.lowercased()
        for buddy in active {
            let pet = buddy.sprite.pet
            if slotKey(for: pet) == lower || displayName(for: pet).lowercased() == lower {
                return buddy
            }
            if let slot = rosterSlots.first(where: { $0.slot == pet }) {
                if slot.displayName.lowercased() == lower || slot.record?.id.lowercased() == lower {
                    return buddy
                }
            }
            if let custom = PhotoPet.custom(for: pet)?.record {
                if custom.id.lowercased() == lower || custom.name.lowercased() == lower {
                    return buddy
                }
            }
        }
        return nil
    }

    @objc private func openPlugins() {
        MainActor.assumeIsolated {
            self.popover?.close()
            self.appState.openPlugins()
        }
    }

    @objc private func openAIHub() {
        MainActor.assumeIsolated {
            self.popover?.close()
            self.appState.openAIHub()
        }
    }

    private func addAIItems(to menu: NSMenu) {
        MainActor.assumeIsolated {
            let plugins = menu.addItem(withTitle: "插件…", action: #selector(openPlugins), keyEquivalent: "")
            plugins.target = self
            plugins.image = NSImage(systemSymbolName: "puzzlepiece.extension", accessibilityDescription: nil)
            let count = self.appState.pendingAskCount
            let title = count > 0 ? "AI 互联 · \(count) 个问题待回复…" : "AI 互联…"
            let item = menu.addItem(withTitle: title, action: #selector(openAIHub), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: count > 0 ? "questionmark.bubble.fill" : "bubble.left.and.bubble.right", accessibilityDescription: nil)
            if !self.appState.bridgeQuiet {
                for receiver in self.appState.receivers {
                    let title = (receiver.isDesktopTask ? "补充给 " : "传话给 ") + receiver.displayName + "…"
                    let reply = menu.addItem(withTitle: title, action: #selector(replyFromMenu(_:)), keyEquivalent: "")
                    reply.target = self
                    reply.representedObject = receiver.id
                    reply.image = NSImage(systemSymbolName: "paperplane", accessibilityDescription: nil)
                }
            }
        }
    }

    @objc private func replyFromMenu(_ item: NSMenuItem) {
        guard let id = item.representedObject as? String else { return }
        MainActor.assumeIsolated { self.composeCommand(id: id) }
    }

    @MainActor private func composeCommand(id: String) {
        popover?.close()
        guard !bridgeHub.quiet, let receiver = bridgeHub.receivers.first(where: { $0.id == id }),
              receiver.expiresAt > Date(),
              !petOverlay.commandIsOpen || commandReceiverID == id else {
            openAIHub()
            return
        }
        commandReceiverID = id
        petOverlay.setCommandRecipient(receiver.source, expiresAt: receiver.expiresAt)
        if !petOverlay.commandIsOpen { petOverlay.toggleQuickCommand(receiverID: id) }
        if !paused { frame() }
    }

    @discardableResult
    private func react(_ gesture: PawReaction.Gesture, pet selector: String?) -> Bool {
        guard !paused, !previewing, !parked, !writing.active, !throwing, mousePlay == nil,
              pursuit == nil, photoRequest == nil, shiftSession == nil, scene == nil,
              !deskTime.isFocusing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let buddy = resolveBuddy(for: selector) else { return false }
        let time = now()
        guard typing.sample(time).level == 0 else { return false }
        pluginGestureOwner = nil
        reaction = PawReaction(pet: buddy.sprite.pet, gesture: gesture, start: time,
                               duration: gesture.duration * PhotoTempo.current.factor)
        lastMove = time
        wakeForAction()
        return true
    }

    @MainActor private func refreshTypingScope() {
        let plugins = bridgeHub.plugins
        clickInput.trackTyping = keyboardEnabled && plugins.readsTyping(in: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        previousCount = keyCount()
        lastClick = nil
        clickOwner = 0
        if pluginBeatOwner == nil {
            endWriting()
            typing = KeyMotion()
        }
    }

    // A beat is an application event. It never probes the user's keyboard,
    // starts text-field tracking, ends a game or moves the caret.
    private func playPluginMotion(_ owner: String, action: PawPlugin.Action) -> Bool {
        if action == .type {
            guard !paused, !previewing, !parked, !writing.active, !throwing, mousePlay == nil,
                  pursuit == nil, photoRequest == nil, shiftSession == nil, scene == nil,
                  !deskTime.isFocusing, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
                  !active.isEmpty else { return false }
            let t = now()
            guard pluginBeatOwner == owner || typing.sample(t).level == 0 else { return false }
            reaction = nil
            pluginBeatOwner = owner
            typing.hit(t + (active.first?.nap ?? 0) * 0.14)
            lastMove = t
            wakeForAction()
            return true
        }
        let gesture: PawReaction.Gesture? = action == .think ? .think : PawReaction.Gesture(action: action.rawValue)
        guard let gesture, react(gesture, pet: nil) else { return false }
        pluginGestureOwner = owner
        return true
    }

    private func handleBridgeAct(_ req: PawActRequest) -> Bool {
        let action = req.action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let gesture = PawReaction.Gesture(action: action) {
            return react(gesture, pet: req.pet)
        }
        switch action {

        case "bubbles":
            if bubbles == nil { toggleBubbles() }
            syncAppState()
            return true
        case "feather":
            if mousePlay == nil || bubbles != nil { togglePlay() }
            syncAppState()
            return true
        case "fetch":
            if !throwing { toggleFetch() }
            syncAppState()
            return true
        case "stop_play":
            endPlay()
            syncAppState()
            return true
        case "show":
            if paused { paused = false; show() }
            return true
        case "hide":
            if !paused { paused = true; show() }
            return true
        case "corner":
            let raw = req.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            let tag: Int
            switch raw {
            case "follow", "0": tag = 0
            case "left", "1": tag = 1
            case "right", "2": tag = 2
            default: return false
            }
            let item = NSMenuItem(); item.tag = tag
            setCorner(item)
            return true
        case "focus_start":
            guard deskTime.activeFocus == nil,
                  let minutes = Int(req.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "25"),
                  (1...180).contains(minutes) else { return false }
            endPlay()
            deskTime.startFocus(minutes: minutes)
            syncAppState()
            return deskTime.isFocusing && deskTime.activeFocus?.minutes == minutes
        case "focus_stop":
            deskTime.endFocus()
            syncAppState()
            return true
        case "select_pet":
            let raw = (req.value ?? req.pet)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lower = raw.lowercased()
            guard !lower.isEmpty else { return false }
            switch lower {
            case "trio", "all", "三只一起":
                applyRoster(.trio)
                return true
            case "bai", "小白":
                applyRoster(ActiveRoster(members: [.builtin(.bai)]))
                return true
            case "liu", "66":
                applyRoster(ActiveRoster(members: [.builtin(.liu)]))
                return true
            case "fan", "饭团":
                applyRoster(ActiveRoster(members: [.builtin(.fan)]))
                return true
            default:
                if let rec = PetRecord.list().first(where: { $0.id.lowercased() == lower || $0.name.lowercased() == lower }) {
                    applyRoster(ActiveRoster(members: [.custom(id: rec.id)]))
                    return true
                }
                return false
            }
        default:
            return false
        }
    }

    private func setupBridge() {
        MainActor.assumeIsolated {
            self.bridgeHub.onSnapshotBase = { [weak self] in
                guard let self else {
                    return PawBridgeHub.BaseState(hidden: false, corner: "follow", size: "medium", focusing: false, focusRemaining: nil, roster: [])
                }
                return PawBridgeHub.BaseState(
                    hidden: self.paused,
                    corner: ["follow", "left", "right"][min(2, max(0, self.corner))],
                    size: ["medium", "mini", "large"][min(2, max(0, self.size))],
                    focusing: self.deskTime.isFocusing,
                    focusRemaining: self.deskTime.activeFocus.map { Int($0.remaining(Date())) },
                    roster: self.activeRosterDescriptors()
                )
            }
            self.bridgeHub.plugins.onBindingsChanged = { [weak self] in
                self?.refreshTypingScope()
            }
            self.bridgeHub.plugins.onMotion = { [weak self] owner, action in
                self?.playPluginMotion(owner, action: action) ?? false
            }
            self.bridgeHub.plugins.onStopMotion = { [weak self] owner in
                guard let self else { return }
                if self.pluginBeatOwner == owner {
                    self.typing = KeyMotion()
                    self.pluginBeatOwner = nil
                }
                if self.pluginGestureOwner == owner {
                    self.reaction = nil
                    self.pluginGestureOwner = nil
                }
            }
            self.bridgeHub.onAct = { [weak self] req in
                self?.handleBridgeAct(req) ?? false
            }
            self.bridgeHub.onPlaySoundForPet = { [weak self] selector in
                guard let self else { return }
                let pet = self.resolveBuddy(for: selector)?.sprite.pet ?? self.active.first?.sprite.pet ?? .bai
                _ = self.playVoice(pet, explicit: true)
            }
            self.bridgeHub.onMoodReaction = { [weak self] mood, selector in
                guard let self, !self.smoke,
                      let gesture = PawReaction.Gesture(mood: mood, holdingPosition: self.petOverlay.isHoldingPosition)
                else { return }
                self.react(gesture, pet: selector)
            }

            self.bridgeHub.onStateChanged = { [weak self] in
                self?.syncBridgeToUI()
            }
            self.bridgeHub.onUndelivered = { [weak self] source, messages, count in
                self?.appState.inboxDrafts.restoreUnsent(messages, source: source, unconfirmedCount: count)
            }

            self.petOverlay.onResolveAsk = { [weak self] id, actionId, actionLabel, text in
                self?.bridgeHub.resolveAsk(id: id, status: "answered", actionId: actionId, actionLabel: actionLabel, text: text)?.status == "answered"
            }
            self.petOverlay.onDismissAsk = { [weak self] id in
                _ = self?.bridgeHub.resolveAsk(id: id, status: "dismissed")
            }
            self.petOverlay.onPickIME = { [weak self] hintId, action in
                self?.bridgeHub.pickIMESuggestion(hintId: hintId, action: action)
            }
            self.petOverlay.onDismissIME = { [weak self] in
                self?.bridgeHub.dismissIMEHint()
            }
            self.petOverlay.onDismissPluginStatus = { [weak self] status in
                self?.bridgeHub.dismissPluginStatus(status)
            }
            self.petOverlay.onComposeCommand = { [weak self] id in
                self?.composeCommand(id: id)
            }
            self.petOverlay.desktopTaskURL = { [weak self] id in self?.bridgeHub.codex.threadURL(for: id) }
            self.petOverlay.localTaskName = { [weak self] source in self?.bridgeHub.codex.taskName(for: source) }
            self.petOverlay.onUnsentTaskDraft = { [weak self] source, text in
                guard let self, self.bridgeHub.isRunning, self.bridgeHub.settings.allowCodexTasks else { return }
                self.appState.inboxDrafts.restoreUnsent([text], source: source)
            }
            self.petOverlay.onSubmitQuickCommand = { [weak self] text in
                guard let self, let id = self.commandReceiverID,
                      self.bridgeHub.sendCommand(text, to: id) else { return false }
                self.commandReceiverID = nil
                return true
            }

            self.appState.bridgeHub = self.bridgeHub
            self.appState.onComposeCommand = { [weak self] id in self?.composeCommand(id: id) }

            self.lastNotifiedFocusing = self.deskTime.isFocusing
            if !self.smoke {
                let path = PawBridgePaths.bundledCLIPath
                if let executable = PawAgentSetup(cliPath: path).desktopCodex {
                    let setup = PawCodexSetup(cliPath: path)
                    self.bridgeHub.codex.inspectThread = { id in
                        await withCheckedContinuation { continuation in
                            DispatchQueue.global(qos: .utility).async {
                                let context = setup.threadInfo(id, codex: executable).map {
                                    PawTaskContext.codex(title: $0.name, model: $0.model, effort: $0.reasoningEffort)
                                }
                                continuation.resume(returning: context)
                            }
                        }
                    }
                }
                self.bridgeHub.codex.bindLiveTurn = { await PawCodexSteering.bind(threadID: $0) }
            }
            self.bridgeHub.start(testing: self.smoke)
            self.refreshTypingScope()
            if !self.smoke {
                let service = PawTextService(hub: self.bridgeHub, openHub: { [weak self] in self?.openAIHub() })
                self.textService = service
                NSApp.servicesProvider = service
            }
            self.bridgeStarted = true
            self.syncBridgeToUI()
        }
    }

    private func syncBridgeToUI() {
        MainActor.assumeIsolated {
            let hub = self.bridgeHub
            let state = self.appState
            let quiet = hub.quiet || !hub.settings.enabled
            // An installed input source rule runs locally even with the AI bridge off.
            let overlayQuiet = hub.quiet || (!hub.settings.enabled && !hub.hasLocalInputHint)
            let allowsReplies = hub.settings.enabled && hub.settings.allowInteractiveAsk
            let progress = hub.displayStatuses
            if hub.quiet { self.reaction = nil }
            if quiet || !allowsReplies {
                self.commandReceiverID = nil
            } else if let id = self.commandReceiverID {
                let receiver = hub.receivers.first { $0.id == id }
                self.petOverlay.setCommandRecipient(receiver?.source, expiresAt: receiver?.expiresAt)
            }
            self.petOverlay.sync(
                bubble: quiet ? nil : hub.activeBubble,
                statuses: quiet ? [] : progress,
                ask: hub.pendingAsk,
                imeHint: overlayQuiet ? nil : hub.activeIMEHint,
                receivers: hub.receivers,
                allowsReplies: allowsReplies,
                allowsCodexTasks: hub.settings.allowCodexTasks,
                quiet: overlayQuiet,
                askOutcome: hub.resolvedAskStatus(id:)
            )
            if state.bridgeRunning != hub.isRunning { state.bridgeRunning = hub.isRunning }
            if state.bridgeQuiet != quiet { state.bridgeQuiet = quiet }
            state.inboxDrafts.sync(hub)
            let note = quiet ? nil : PawMeadowNote(hub: hub) { self.resolveBuddy(for: $0)?.sprite.pet }
            if state.meadowNote != note { state.meadowNote = note }
            if state.activeAgentCount != hub.activeStatuses.count { state.activeAgentCount = hub.activeStatuses.count }
            let summary = progress.primaryStatus.map { "\(hub.codex.localName(for: $0.source)) · \($0.label)" }
            if state.activeAgentSummary != summary { state.activeAgentSummary = summary }
            if state.pendingAskCount != hub.questions.count || state.receivers != hub.receivers {
                state.pendingAskCount = hub.questions.count
                state.receivers = hub.receivers
                self.pendingNotice = state.pendingAskCount > 0 || !hub.receivers.isEmpty ? " · " + state.bridgeNotice : ""
                let symbol = state.pendingAskCount > 0 ? "questionmark.bubble.fill"
                    : (!state.receivers.isEmpty ? "paperplane.fill" : "pawprint.fill")
                self.status.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "爪爪")
                self.updatePresence()
            }
        }
    }

    private func updatePetOverlayAnchor(screen: CGRect? = nil, isTyping: Bool = false, hidden: Bool? = nil) {
        let shouldHide = hidden ?? (paused || previewing)
        MainActor.assumeIsolated {
            let selector = self.bridgeHub.targetPetSelector(
                visibleReceivers: self.petOverlay.visibleReceivers,
                editingReceiverID: self.petOverlay.commandIsOpen ? self.commandReceiverID : nil
            )
            guard let buddy = self.resolveBuddy(for: selector) ?? self.active.first else {
                let fallbackScreen = screen ?? NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
                self.petOverlay.updateAnchor(
                    petPoint: CGPoint(x: fallbackScreen.midX, y: fallbackScreen.midY),
                    petScale: self.zoom,
                    screen: fallbackScreen,
                    avoidRects: self.writing.currentAvoidRects,
                    isTyping: isTyping,
                    hidden: true
                )
                return
            }
            let targetScreen = screen
                ?? NSScreen.screens.first(where: { $0.frame.contains(buddy.pos) })?.visibleFrame
                ?? NSScreen.main?.visibleFrame
                ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            let track = !shouldHide && self.petOverlay.usesThoughtCloud
            for companion in self.active {
                let enabled = track && companion === buddy
                if companion.sprite.transition.tracksThought != enabled {
                    companion.sprite.transition.tracksThought = enabled
                }
            }
            self.petOverlay.updateAnchor(
                petPoint: buddy.pos,
                petScale: buddy.sprite.factor,
                screen: targetScreen,
                avoidRects: self.writing.currentAvoidRects,
                isTyping: isTyping,
                hidden: shouldHide,
                caretRect: self.writing.currentCaret,
                crownOffset: buddy.sprite.transition.thoughtCrown
            )
        }
    }
    private func addMotionOptions(to place:NSMenu) {
        let fast = place.addItem(withTitle:"高帧率跟随",action:#selector(toggleHighFrameRate),keyEquivalent:"")
        fast.target=self
        fast.state=highFrameRate ? .on:.off
        fast.toolTip="快速跟随最高 120 Hz，关闭后最高 60 Hz。静止时自动降帧。"
        let extra = place.addItem(withTitle:"动作扩帧",action:#selector(toggleExpandedMotion),keyEquivalent:"")
        extra.target=self
        extra.state=Portraits.expandedMotion ? .on:.off
        extra.toolTip="小白、66、饭团各增加 12 张原画，走路、跑步和转身保持原有速度。"
        let cursor = place.addItem(withTitle:"爪爪指针", action:#selector(togglePawCursor), keyEquivalent:"")
        cursor.target = self
        cursor.state = pawCursorEnabled ? .on : .off
        cursor.toolTip="左上尖端是点击位置。输入文字、调整大小和拖拽时使用系统指针。"
    }
    private func desktopSettings() -> NSMenu {
        let place=NSMenu(title:"桌面设置")
        for (index,title) in ["跟随鼠标","左下角","右下角"].enumerated() {
            let option=place.addItem(withTitle:title,action:#selector(setCorner(_:)),keyEquivalent:"")
            option.target=self;option.tag=index;option.state=corner==index ? .on:.off
        }
        place.addItem(.separator())
        let tempoMenu=NSMenu(title:"动作节奏")
        for tempo in PhotoTempo.allCases {
            let option=tempoMenu.addItem(withTitle:tempo.title,action:#selector(setPhotoTempo(_:)),keyEquivalent:"")
            option.target=self;option.tag=tempo.rawValue
            option.state=PhotoTempo.current==tempo ? .on:.off
        }
        let timing=place.addItem(withTitle:tempoMenu.title,action:nil,keyEquivalent:"")
        timing.submenu=tempoMenu
        addMotionOptions(to:place)
        let spin=place.addItem(withTitle:"滚动时翻滚",action:#selector(togglePhotoSpin),keyEquivalent:"")
        spin.target=self;spin.state=allowPhotoSpin ? .on:.off
        let rim=place.addItem(withTitle:"白色描边",action:#selector(togglePhotoRim),keyEquivalent:"")
        rim.target=self;rim.state=Portraits.outlined ? .on:.off
        place.addItem(.separator())
        let sub=NSMenu(title:"大小")
        for (idx,name) in ["适中","迷你","放大"].enumerated(){
            let i=NSMenuItem(title:name,action:#selector(resize(_:)),keyEquivalent:"");i.target=self;i.tag=idx;i.state=size==idx ? .on:.off;sub.addItem(i)
        }
        let sz=NSMenuItem(title:"大小",action:nil,keyEquivalent:"");sz.submenu=sub;place.addItem(sz)
        let keyboard=place.addItem(withTitle:"打字时拍键盘",action:#selector(toggleKeyboard),keyEquivalent:"")
        keyboard.target=self;keyboard.state=keyboardEnabled ? .on:.off
        keyboard.toolTip="只在本机使用按键次数和光标位置，关闭后停止检测"
        let sound=place.addItem(withTitle:"调音量时叫一声",action:#selector(toggleSound),keyEquivalent:"")
        sound.target=self;sound.state=quiet ? .off:.on
        if !active.isEmpty {
            place.addItem(.separator())
            place.addItem(deskTime.menuItem())
            let play=place.addItem(withTitle:bubbles == nil ? "扑泡泡":"收起泡泡",action:#selector(toggleBubbles),keyEquivalent:"")
            play.target=self
            play.image=NSImage(systemSymbolName:"bubbles.and.sparkles",accessibilityDescription:nil)
        }
        return place
    }
    func menuNeedsUpdate(_ m:NSMenu){
        m.removeAllItems()
        func item(_ title:String,_ action:Selector,_ tag:Int=0,_ checked:Bool=false,_ key:String="")->NSMenuItem {
            let i=NSMenuItem(title:title,action:action,keyEquivalent:key);i.target=self;i.tag=tag;i.state=checked ? .on:.off;m.addItem(i);return i
        }
        let preview=item("打开爪爪…",#selector(openStudio))
        preview.image=NSImage(systemSymbolName:"rectangle.on.rectangle",accessibilityDescription:nil)
        if active.isEmpty {
            preview.title="正在载入桌宠…"
            _=item("退出爪爪",#selector(quit),0,false,"q")
            return
        }
        addStickerItem(to: m)
        let sounds=item("宠物叫声…",#selector(editVoices))
        sounds.image=NSImage(systemSymbolName:"waveform",accessibilityDescription:nil)
        m.addItem(.separator())
        let shiftItem=NSMenuItem(title:"换班",action:nil,keyEquivalent:"")
        shiftItem.image=NSImage(systemSymbolName:"arrow.left.arrow.right",accessibilityDescription:nil)
        shiftItem.submenu=buildShiftMenu()
        m.addItem(shiftItem)
        _=item("三只一起",#selector(selectPet(_:)),0,activeRoster.isBuiltInTrio)
        for pet in Pet.allCases {
            let i=item("\(pet.name)　\(pet.breed)",#selector(selectPet(_:)),pet.rawValue+1,activeRoster.members == [.builtin(pet)])
            i.image=NSImage(size:NSSize(width:32,height:32),flipped:true){_ in
                saved{translate(16,17);scale(0.297,0.297);drawPet(pet,Pose(t:1.2),builtin:true)};return true
            }
        }
        m.addItem(.separator())
        let play=NSMenu(title:"桌面互动")
        for action in PhotoActivity.allCases {
            let option=play.addItem(withTitle:action.title,action:#selector(requestPhoto(_:)),keyEquivalent:"")
            option.target=self;option.tag=action.rawValue
            option.image=NSImage(systemSymbolName:action.icon,accessibilityDescription:nil)
        }
        let playItem=NSMenuItem(title:play.title,action:nil,keyEquivalent:"")
        playItem.image=NSImage(systemSymbolName:"heart",accessibilityDescription:nil)
        playItem.submenu=play;m.addItem(playItem)
        let settings=desktopSettings()
        let spot=NSMenuItem(title:settings.title,action:nil,keyEquivalent:"")
        spot.image=NSImage(systemSymbolName:"slider.horizontal.3",accessibilityDescription:nil)
        spot.submenu=settings;m.addItem(spot)
        m.addItem(.separator())
        m.addItem(deskTime.menuItem())
        let foam=item(bubbles == nil ? "扑泡泡":"收起泡泡",#selector(toggleBubbles),0,bubbles != nil)
        foam.image=NSImage(systemSymbolName:"bubbles.and.sparkles",accessibilityDescription:nil)
        foam.toolTip="移动鼠标吹出泡泡，停下让伙伴轮流扑。再移动就能继续，开启打字互动后，打字会自动收起。"
        let playing=mousePlay != nil && bubbles == nil
        let teaser=item(playing ? "收起羽毛":"挥动羽毛",#selector(togglePlay),0,playing)
        teaser.toolTip="移动鼠标甩羽毛，停下让宠物扑。再次选择即可收起。"
        let ball=item(throwing ? "收起小球":"抛接球",#selector(toggleFetch),0,throwing)
        ball.toolTip="慢移瞄准，快速甩动鼠标把球扔出去。等球叼回来就能再甩，再次选择即可收起。"
        if active.count == 3 {
            let group=NSMenu(title:"一起玩")
            for (tag,title) in [(1,"自由玩耍"),(3,"满屏追逐"),(4,"扔个球"),(5,"逗猫羽毛"),(2,"一起睡觉")] {
                let option=group.addItem(withTitle:title,action:#selector(startScene(_:)),keyEquivalent:"")
                option.tag=tag;option.target=self
            }
            let option=m.addItem(withTitle:group.title,action:nil,keyEquivalent:"")
            option.submenu=group
        }
        _=item("打个招呼",#selector(hello))
        _=item(paused ? "显示桌宠":"隐藏桌宠",#selector(togglePause))
        m.addItem(.separator())
        _=item("退出爪爪",#selector(quit),0,false,"q")
    }
    func endPlay() {
        guard mousePlay != nil || throwing else {return}
        mousePlay=nil;fetchGame=nil;throwing=false
        bubbles=nil;toySprite.bubbles=nil
        displayToy(nil,0)
        escWasDown = false
        lastMove=now();director.resetDelay()
        for b in active {
            b.sprite.caughtTime = -100
            b.lastSocial=b.sprite.pose;b.returnStart = -10;b.returnDuration=0
        }
        syncPlayDock()
        syncAppState()
    }
    func beginPlay() {
        cancelShiftChange()
        endHunt()
        photoRequest=nil
        endPlay()
        if paused {paused=false;show()}
        endWriting()
        scene=nil;pendingScene=nil;displayToy(nil,0)
        lastMove=now();typing=KeyMotion()
        wakeForAction()
    }
    @objc func toggleFetch() {
        if throwing {endPlay();return}
        beginPlay()
        throwing=true
        syncPlayDock()
        syncAppState()
    }
    @objc func toggleBubbles() {
        if bubbles != nil {endPlay();return}
        guard !active.isEmpty else {return}
        beginPlay()
        mousePlay=MousePlay(pets:active.map{$0.sprite.pet},positions:active.map{$0.pos},start:lastMove)
        bubbles=BubblePlay(start:lastMove,reduced:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        syncPlayDock()
        syncAppState()
    }
    @objc func togglePlay() {
        if mousePlay != nil && bubbles == nil {endPlay();return}
        beginPlay()
        mousePlay=MousePlay(pets:active.map{$0.sprite.pet},positions:active.map{$0.pos},start:lastMove)
        syncPlayDock()
        syncAppState()
    }
    func playFrame(_ t:Double,_ dt:Double,_ cursor:CGPoint,_ rect:CGRect,_ clicked:Bool, paint:Bool=true) {
        let frame:(pets:[StagePet],toy:ToyFrame?,caught:Pet?)
        if throwing {
            if fetchGame?.visible != rect {
                fetchGame=FetchGame(pets:active.map { $0.sprite.pet },positions:active.map { $0.pos },visible:rect)
                for b in active {b.sprite.caughtTime = -100}
            }
            guard let game=fetchGame else {return}
            let raw=game.sample(dt:dt,cursor:cursor,zoom:zoom)
            let activeSet=Set(active.map{$0.sprite.pet})
            frame=(raw.pets.filter{activeSet.contains($0.pet)}, raw.toy, raw.caught.flatMap{activeSet.contains($0) ? $0 : nil})
        } else if var bubble=bubbles, var chase=mousePlay {
            frame=bubble.sample(&chase,t:t,dt:dt,cursor:cursor,visible:rect,zoom:zoom,clicked:clicked)
            bubbles=bubble;toySprite.bubbles=bubble;mousePlay=chase
            if frame.caught != nil {deskTime.catchBubble()}
        } else {
            guard let play=mousePlay?.sample(t:t,dt:dt,cursor:cursor,visible:rect,zoom:zoom,clicked:clicked) else {return}
            frame=play
        }
        displayToy(frame.toy,t)
        presentPets(frame.pets.sorted{$0.up>$1.up},caught:frame.caught,paint:paint)
    }
    private func presentPets(_ stage:[StagePet],caught:Pet?=nil,paint:Bool=true) {
        for mark in stage {
            let b=buddies[mark.pet.rawValue],p=mark.pose
            let pos=CGPoint(x:mark.x,y:mark.up)
            if !b.initialized || b.pos != pos {b.pos=pos;b.locate(pos)}
            b.initialized=true;b.velocity = .zero;b.nap=0;b.raised=0;b.angle=p.heading
            b.speed=p.run;b.stride=p.stride;b.motion=p.walk
            if caught==mark.pet {b.sprite.caughtTime=p.t}
            b.sprite.factor=zoom*mark.pet.ratio;b.sprite.pose=p
            if paint || caught==mark.pet || p.huntFlash>0 {b.sprite.needsDisplay=true}
        }
        layers(stage.map{$0.pet.rawValue})
    }
    private func endHunt(resumeFollowing:Bool=false) {
        guard pursuit != nil else {return}
        pursuit=nil
        for b in active {
            b.lastSocial=b.sprite.pose;b.returnStart = -10;b.returnDuration=resumeFollowing ? 0.35:0
        }
    }
    private func hunt(_ hit:ClickInput.Hit, in area:CGRect, at t:Double) {
        let samePress=hit.correction && pursuit?.button==hit.button
        let repeatHit = (hit.count>1 || t-huntStart<NSEvent.doubleClickInterval)
            && pursuit.map{hypot($0.target.x-hit.point.x,$0.target.y-hit.point.y)<18} == true
        if !repeatHit && !samePress {huntNumber+=1}
        scene=nil;pendingScene=nil;photoRequest=nil;displayToy(nil,t)
        director.resetDelay();typing=KeyMotion()
        tap = -10;roll = -10;call = -10
        for b in active {b.sprite.caughtTime = -100;b.lastSocial=nil}
        let pets=active.map{$0.sprite.pet}
        let incoming=pursuit?.velocities(at:t-huntStart,for:pets) ?? active.map{$0.velocity}
        pursuit=PawHunt(pets:pets,positions:active.map{$0.pos},target:hit.point,
                        area:area,zoom:zoom,serial:huntNumber-1,count:hit.count,
                        velocities:incoming,button:hit.button,
                        repeating:repeatHit && !samePress ? pursuit?.pressCell:nil)
        if !samePress {huntStart=t}
    }
    @objc func startScene(_ sender:NSMenuItem){
        endHunt()
        photoRequest=nil
        endPlay()
        endWriting()
        if paused {paused=false;show()}
        pendingScene=sender.tag;requestTime=now()
        // Let the release of the menu click finish before starting the scene.
        scene=nil
        pointer=NSEvent.mouseLocation
        lastMove=now()
        typing=KeyMotion()
    }
    func beginScene(_ time:Double,in field:Playfield,command:Int?=nil){
        let timing=PhotoTempo.current.factor
        let stretch=timing-1
        var event=director.next(idle:time-lastMove,command:command,photoTiming:timing)
        event.rate /= 1+0.5*stretch
        event.entry=scene?.exit
        if event.duration.isFinite {event.exit=Stance.random()}
        event.place(in:field)
        scene=event
        sceneStart=time
        let gap=2*stretch+(Bool.random() ? 0.0:Double.random(in:0.32...1.85))
        nextScene=time+event.duration+gap
    }
    func layers(_ order:[Int]){
        guard !previewing else {return}
        guard layerOrder != order else {return}
        layerOrder=order
        for id in order {buddies[id].panel.orderFrontRegardless()}
        if toySprite.state != nil {toyPanel.orderFrontRegardless()}
    }
    @objc func quit(){NSApp.terminate(nil)}
    @objc func togglePause(){paused.toggle();show()}
    @objc func setCorner(_ item:NSMenuItem){
        guard (0...2).contains(item.tag) else {return}
        corner=item.tag
        writing.reset()
        cornerScreen=NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)}
        if !smoke {prefs.set(corner,forKey:"photoCorner")}
        show()
    }
    @objc private func toggleHighFrameRate() { setHighFrameRate(!highFrameRate) }
    private func setHighFrameRate(_ enabled:Bool) {
        guard highFrameRate != enabled else {return}
        // The next display callback adjusts the existing clock in place.
        highFrameRate=enabled
        if !smoke {prefs.set(enabled,forKey:"highFrameRate")}
        MainActor.assumeIsolated { self.appState.highFrameRate = enabled }
    }
    @objc private func toggleExpandedMotion() { setExpandedMotion(!Portraits.expandedMotion) }
    private func setExpandedMotion(_ enabled:Bool) {
        guard Portraits.expandedMotion != enabled else {return}
        Portraits.selectExpandedMotion(enabled)
        if Portraits.expandedMotion {preparePhotoRim()}
        if !smoke {prefs.set(Portraits.expandedMotion,forKey:"expandedMotion")}
        MainActor.assumeIsolated { self.appState.expandedMotion = enabled }
        for buddy in active {
            buddy.sprite.needsDisplay=true
        }
    }
    @objc func setPhotoTempo(_ item:NSMenuItem){
        guard let tempo=PhotoTempo(rawValue:item.tag), tempo != PhotoTempo.current else {return}
        PhotoTempo.current=tempo
        if !smoke {prefs.set(tempo.rawValue,forKey:"photoTempo")}
        syncAppState()
    }
    private func setPawCursor(_ enabled: Bool) {
        pawCursorEnabled = enabled
        if !smoke { prefs.set(enabled, forKey: PawCursor.preferenceKey) }
        updatePawCursor()
        MainActor.assumeIsolated { self.appState.pawCursorEnabled = enabled }
    }
    @objc private func togglePawCursor() { setPawCursor(!pawCursorEnabled) }
    @objc func togglePhotoSpin(){
        allowPhotoSpin.toggle()
        if !smoke {prefs.set(!allowPhotoSpin,forKey:"skipPhotoSpin")}
        syncAppState()
    }
    @objc func togglePhotoRim(){
        Portraits.outlined.toggle()
        if !smoke {prefs.set(Portraits.outlined,forKey:"photoOutline")}
        preparePhotoRim()
        refreshStudio()
    }
    private func preparePhotoRim(){
        Portraits.prepareOutline{ [weak self] in self?.refreshStudio() }
    }
    @objc func requestPhoto(_ item:NSMenuItem){playPhoto(item.tag)}
    private func playPhoto(_ tag:Int) {
        guard let action=PhotoActivity(rawValue:tag) else {return}
        if action == .petting { deskTime.recordPetting() }
        else if action == .snack { deskTime.recordSnack() }
        beginPlay()
        writing.reset()
        tap = -10;roll = -10;call = -10
        photoTiming=PhotoTempo.current.factor
        photoRequest=action
        // For a panel selection start on the first visible desktop tick.
        photoStart=nil
    }
    private func personalVoice(_ record: PetRecord) -> VoicePet {
        .personal(id:record.id, name:record.name, dog:record.dog)
    }
    private func voiceFor(_ pet: Pet) -> VoicePet {
        if let record = rosterSlots.first(where: { $0.slot == pet })?.record { return personalVoice(record) }
        if let record = PhotoPet.custom(for: pet)?.record { return personalVoice(record) }
        return VoicePet.trio[pet.modelIndex]
    }
    @objc private func editVoices() {
        MainActor.assumeIsolated {
            let member = self.appState.primarySlot?.member ?? .builtin(.bai)
            self.appState.openPetDetail(member)
        }
    }
    private func playVoice(_ pet:Pet, explicit:Bool) -> Double {
        guard !smoke, explicit || (!quiet && voicePanel?.editing != true),
              voices.play(voices.sound(voiceFor(pet))) else {return 0.82}
        return max(0.45,voices.player?.duration ?? 0.82)
    }
    @objc func toggleSound(){
        quiet.toggle()
        if !smoke {prefs.set(quiet,forKey:"quiet")}
        output=quiet ? nil:Output.read()
        if quiet {voices.stop()}
        syncAppState()
    }
    private func updatePresence(){
        let title = rosterSlots.isEmpty ? (PhotoPet.current?.record.name ?? (mode==0 ? "小白、66 和饭团":Pet.allCases[mode-1].name)) : activeRoster.title(records:PetRecord.list())
        let label="爪爪 · "+title+(paused ? " · 已隐藏":"")
        let presence=label+deskTime.tooltip+pendingNotice
        status.button?.toolTip=presence
        status.button?.setAccessibilityLabel(presence)
    }
    func refreshStudio(){
        updatePresence()
        syncAppState()
        for b in buddies {b.sprite.needsDisplay=true}
    }
    @objc func openStudio(){
        openHouse(tab:.home)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        openStudio()
        return false
    }
    private func choose(cast:Int) {
        guard (0...Pet.allCases.count).contains(cast) else {return}
        selectionNumber &+= 1
        loadingPhoto=nil
        rosterSlots=[]
        PhotoPet.slots.removeAll()
        PhotoPet.current=nil
        activeRoster = cast == 0 ? .trio : ActiveRoster(members:[.builtin(Pet.allCases[cast-1])])
        mode=cast
        if !smoke {
            prefs.set(mode,forKey:"mode")
            prefs.removeObject(forKey:"selectedPhotoPet")
            activeRoster.save(to:prefs)
        }
        show()
        refreshStudio()
    }
    @objc func selectPet(_ sender:NSMenuItem){
        choose(cast:sender.tag)
    }
    @objc func resize(_ sender:NSMenuItem){
        guard Self.zoomFactors.indices.contains(sender.tag),sender.tag != size else {return}
        size=sender.tag
        if !smoke {prefs.set(size,forKey:"size")}
        show()
    }
    // Reserve the legacy panels for the built-ins. Extra panels exist only
    // while their members are selected, including when a load is cancelled.
    private func installDesktopSeats() {
        let base = Pet.allCases.count
        let count = max(base, rosterSlots.count)
        while buddies.count > count { buddies.removeLast().panel.orderOut(nil) }
        for seat in rosterSlots where seat.slot.rawValue >= base {
            let index = seat.slot.rawValue
            if index == buddies.count { buddies.append(Buddy(seat.slot)) }
            else if buddies[index].sprite.pet != seat.slot {
                buddies[index].panel.orderOut(nil)
                buddies[index] = Buddy(seat.slot)
            }
        }
        if rosterSlots.isEmpty { active = mode == 0 ? buddies : [buddies[mode - 1]] }
        else { active = rosterSlots.map { buddies[$0.slot.rawValue] } }
        squadScaleLimit = .infinity
    }

    func show(){
        cancelShiftChange()
        updatePresence()
        endHunt()
        cornerHit=nil
        if paused || smoke {clickInput.stop()} else {clickInput.start()}
        photoRequest=nil
        endPlay();endWriting()
        lastClick=nil
        displayToy(nil,0)
        installDesktopSeats()
        syncAppState()
        reaction = nil
        if bridgeStarted { syncBridgeToUI() }
        scene=nil;pendingScene=nil;director.resetDelay();layerOrder=[]
        for b in buddies {
            b.lastSocial=nil;b.returnStart = -10;b.returnDuration=0.35;b.nap=0;b.motion=0;b.speed=0;b.wake = -10;b.raised=0
            b.initialized=false;b.velocity = .zero
            b.sprite.transition.reset()
            if paused || !active.contains(where: { $0 === b }) { b.sprite.transition.discardWardrobe() }
            b.panel.orderOut(nil)
        }
        typing=KeyMotion()
        previousCount=paused ? 0:keyCount()
        lastMove=now();call = -10;tap = -10;roll = -10;voice=active.count-1
        voices.stop()
        if paused {
            pawCursor.update(nil)
            clock.stop()
            syncPlayDock()
            updatePetOverlayAnchor(hidden: true)
            return
        }
        if !clock.isRunning {startClock()}
        frame()
        layers(active.reversed().map{$0.sprite.pet.rawValue})
    }
    @objc func hello(){
        if paused {paused=false;show()}
        greet()
    }
    func greet() {
        endHunt()
        cornerHit=nil
        photoRequest=nil
        endPlay();endWriting()
        scene=nil;pendingScene=nil;director.resetDelay()
        voice=(voice+1)%active.count
        call=now();lastMove=call;both=true;tap=call
        callDuration=playVoice(active[voice].sprite.pet,explicit:false)
        wakeForAction()
    }
    func checkVolume(){
        guard !quiet,!paused,!smoke else {return}
        let current=Output.read()
        defer {output=current}
        guard let prev=output,let current,prev.id==current.id,prev != current,!paused,!quiet,
              !active.isEmpty,!previewing,!overControls(NSEvent.mouseLocation),
              !parked,!writing.active,typing.sample(now()).level==0,
              photoRequest==nil,pursuit==nil,cornerHit==nil,mousePlay==nil,!throwing,
              pendingScene==nil,scene?.sleeping(now()-sceneStart) != false,
              voicePanel?.editing != true,voices.player?.isPlaying != true,
              !current.muted,current.level>0,now()-call>0.92 else {return}
        greet()
    }
    // The entire sprite canvas, including tails, raised paws, and shadows,
    // stays in one safe rectangle. A single pet uses the same placement rule.
    func parkForWriting(_ t:Double) {
        let first = !parked
        if first {
            let inMotion=scene != nil || active.contains{$0.lastSocial != nil || $0.speed>0.25}
            let order=inMotion ? active.sorted{$0.pos.x<$1.pos.x}.map{$0.sprite.pet}:nil
            companions=TypingGroup(pets:active.map{$0.sprite.pet},zoom:zoom,start:t,previous:lastTypist,approach:order)
            if active.count > 1 {lastTypist=companions?.lead}
            scene=nil;pendingScene=nil;director.resetDelay()
            displayToy(nil,t)
            for b in active {
                b.arrival=TypingArrival(source:b.pos,pose:b.sprite.pose)
                // A new IME panel can open between two geometry samples.
                b.panel.level = .normal
                b.nap=0;b.motion=0;b.speed=0;b.raised=0;b.velocity = .zero
                b.returnStart = -10;b.lastSocial=nil;b.returnDuration=0.35
            }
            layerOrder=[]
        }
        guard let group=companions else {return}
        if first {layers(group.seats.sorted{$0.depth>$1.depth}.map{$0.pet.rawValue})}
        let placement=writing.parking(t,size:group.size)
        guard let box=placement.box else {
            for b in active {b.panel.alphaValue=0}
            return
        }
        for seat in group.seats {
            let id=seat.pet.rawValue,b=buddies[id]
            var pos=CGPoint(x:box.minX+seat.center.x,y:box.minY+seat.center.y)
            let age=t-group.start
            var pose=seat.pose(at:t,age:age,motion:typing)
            var alpha=placement.alpha
            if age<0.62, var entry=b.arrival {
                pos=entry.sample(age:age,seat:seat,to:pos,space:writing,target:&pose,alpha:&alpha)
                b.arrival=entry
            } else {b.arrival=nil}
            let changed=first || b.pos != pos
            if changed {
                b.pos=pos;b.locate(pos);b.initialized=true
            }
            if b.panel.alphaValue != alpha {b.panel.alphaValue=alpha}
            b.angle=pose.heading
            b.sprite.factor=seat.scale;b.sprite.pose=pose;b.sprite.needsDisplay=true
        }
    }
    func endWriting() {
        writing.reset()
        guard parked else {return}
        companions=nil
        typing=KeyMotion()
        for b in active {
            b.arrival=nil
            b.panel.level=NSWindow.Level(rawValue:Int(CGWindowLevelForKey(.cursorWindow))-1)
            b.panel.alphaValue=1
            b.lastSocial=b.sprite.pose;b.returnStart = -10;b.returnDuration=0
        }
        layerOrder=[]
        layers(active.reversed().map{$0.sprite.pet.rawValue})
    }
    // Sheets and a separate creation window can take key status from the studio.
    // Keep the desktop live outside our controls, including in other apps.
    private func overControls(_ point:CGPoint)->Bool {
        if clickInput.trackingMenu {return true}
        guard NSApp.isActive else {return false}
        if NSApp.modalWindow?.frame.contains(point)==true {return true}
        return NSApp.windows.contains { window in
            guard window.isVisible,!window.isMiniaturized,!window.ignoresMouseEvents else {return false}
            if window is PawOverlayPanel && window.styleMask.contains(.nonactivatingPanel) {return false}
            return window.frame.contains(point) || window.attachedSheet?.frame.contains(point)==true
        }
    }
    @objc func frame(){
        if pawCursorEnabled { updatePawCursor() }
        guard !paused, !active.isEmpty else {return}
        let t=now(),frameInterval=max(0.001,min(t-last,0.08));last=t
        let timing=PhotoTempo.current.factor
        let gaitTiming=1+0.5*(timing-1)
        let cur=NSEvent.mouseLocation
        let screens=NSScreen.screens
        guard let screen=screens.first(where:{$0.frame.contains(cur)}) ?? screens.first else {return}
        var display=screen
        if active.count > Pet.allCases.count {
            // The row can extend to either side of the pointer, even at mid-screen.
            let available = (fixed ? cornerScreen ?? screen : screen).visibleFrame.width
            let units = active.reduce(0.0) { $0 + $1.sprite.pet.ratio * 118 }
            squadScaleLimit = max(0.01, (available * (fixed ? 1.0 : 0.5) - 36 - Double(active.count)) / units)
        }
        var activity=DesktopCadence.Activity.animating
        var paint=cadence.shouldPaint(at:clock.targetTime)
        defer { schedule(activity,at:t,on:display) }
        let (overCard, editing, holding, composing) = MainActor.assumeIsolated {
            (self.petOverlay.contains(cur), self.petOverlay.isEditing,
             self.petOverlay.isHoldingPosition, self.petOverlay.commandIsOpen)
        }
        if !overCard && !editing && !composing && overControls(cur) {
            activity = .still
            if !previewing {
                endHunt()
                previewing=true
                previewStart=t
                for b in active {b.panel.orderOut(nil)}
                shiftOutBuddy.panel.orderOut(nil)
                shiftInBuddy.panel.orderOut(nil)
                toyPanel.orderOut(nil)
                layerOrder=[]
            }
            clickInput.reset()
            previousCount=keyCount()
            updatePetOverlayAnchor(hidden: true)
            return
        }else if previewing {
            previewing=false
            if photoRequest != nil, let start=photoStart {photoStart=start+(t-previewStart)}
            shiftSession?.shiftClock(by: t - previewStart)
            // The regular volume timer can be suspended by a modal run loop.
            output=quiet ? nil:Output.read()
            lastMove=t
            if shiftSession == nil {
                for b in active {b.initialized=false;b.sprite.transition.reset()}
                layers(active.reversed().map{$0.sprite.pet.rawValue})
            }
        }
        let moved=cur != pointer
        if moved {
            lastMove=t;pointer=cur
            if t-requestTime>1.25 {pendingScene=nil}
        }
        let down=NSEvent.pressedMouseButtons & 7
        var hit=clickInput.sample(now:t,point:cur)
        if overCard || (hit.map { press in MainActor.assumeIsolated { self.petOverlay.contains(press.point) } } ?? false) {
            clickInput.reset()
            hit = nil
        }
        if hit?.correction==true && pursuit==nil && cornerHit==nil {hit=nil}
        let clicked=hit?.correction==false
        if let hit {
            if tracksKeys && hit.button==0 && !writing.pickingCandidate(hit.point) {
                lastClick=hit.point;clickTime=t
                clickOwner=NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            }
            if fixed {
                if !hit.correction {tap=t;cornerRelease=t+PawHunt.minimumPress}
                cornerHit=hit;both=hit.button != 0
                photoRequest=nil;pendingScene=nil
            }
            lastMove=t
        }
        if down != 0 {lastMove=t}
        let count=keyCount()
        let localKeys=editing || (NSApp.isActive && (NSApp.keyWindow != nil || NSApp.modalWindow != nil))
        var keyPressed=tracksKeys && count != previousCount && count != clickInput.controlKeyCount && !localKeys && !clicked
        if keyPressed {
            keyPressed = MainActor.assumeIsolated {
                let plugins = self.bridgeHub.plugins
                guard plugins.linkedTypingOnly || plugins.hasTypingBindings else { return true }
                return plugins.shouldMirrorTyping(in: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
            }
            if keyPressed { pluginBeatOwner = nil }
        } else if pluginBeatOwner != nil && typing.sample(t + 0.18).level == 0 {
            pluginBeatOwner = nil
        }
        previousCount=count
        if hit != nil || keyPressed {paint=true}
        if shiftSession != nil {
            if keyPressed || mousePlay != nil || throwing {
                finishShiftChange(snapToDesk: true, at: t)
            } else {
                stepShiftChange(t)
                return
            }
        }
        let scroll=eventTime(.scrollWheel,t)
        if !overCard,!editing,allowPhotoSpin,hit==nil,!keyPressed,scroll>max(clickInput.scrollBaseline,huntStart,tap),
           t-scroll<0.08,t-roll>0.9*timing {roll=t;lastMove=t}
        if keyPressed || clicked || mousePlay != nil || throwing || shiftSession != nil {
            reaction = nil
        }
        if keyPressed {
            endHunt()
            photoRequest=nil
            endPlay()
            pendingScene=nil
            let recent=t-clickTime<45 && !writing.active && clickOwner==NSWorkspace.shared.frontmostApplication?.processIdentifier
            if !fixed {writing.hit(t,at:cur,click:recent ? lastClick:nil)}
            if keyboardEnabled {typing.hit(t + (active.first?.nap ?? 0)*0.14)}
            lastMove=t
        }
        let focusing = deskTime.isFocusing
        let atCorner=(fixed || focusing) && mousePlay==nil && !throwing
        if atCorner && !screens.contains(where:{$0==cornerScreen}) {cornerScreen=screen}
        if atCorner, let cornerScreen {display=cornerScreen}
        let rect=display.visibleFrame
        if optionTouchEnabled, let hit, !hit.correction, NSEvent.modifierFlags.contains(.option),
           mousePlay == nil, !throwing,
           let touched = active.first(where:{ $0.spriteFrame.insetBy(dx:-18,dy:-18).contains(hit.point) }) {
            if hit.button == 1 {
                showPetContextMenu(at: hit.point, pet: touched.sprite.pet)
                return
            }
            playPhoto(PhotoActivity.petting.rawValue)
            let petName = displayName(for: touched.sprite.pet)
            MainActor.assumeIsolated { self.bridgeHub.notifyUserPetted(petName: petName) }
        }
        if let hit, !keyPressed, writing.active, !writing.pickingCandidate(hit.point) {endWriting()}
        if tracksKeys && !atCorner && writing.update(t,visible:rect,top:screens[0].frame.maxY,point:cur,clicked:clicked) {
            parkForWriting(t)
            updatePetOverlayAnchor(screen: rect, isTyping: true)
            return
        }
        if parked {endWriting();lastMove=t}
        if mousePlay != nil || throwing {
            // Instant dismiss: press Esc or right-click anywhere (outside the dock) to put the toy away!
            let escDown = CGEventSource.keyState(.combinedSessionState, key: 53)
            // The key window handles its own Escape, including editors and sheets.
            let escPressed = escDown && !escWasDown && !localKeys
            escWasDown = escDown
            let overDock = MainActor.assumeIsolated { self.playDock.contains(cur) }
            if escPressed || (!overDock && hit?.correction == false && hit?.button == 1) {
                endPlay()
                updatePetOverlayAnchor(screen: rect, isTyping: false)
                return
            }
            if !smoke { syncPlayDock(screen: rect) }
            let leftClicked = !overDock && hit?.correction == false && hit?.button == 0
            let previousToy=toySprite.state?.position
            let dt=cadence.motionStep(frameInterval,idle:0)
            playFrame(t,dt,cur,rect,leftClicked,paint:paint)
            if active.contains(where:{$0.speed>0.25}) {activity = .fast}
            if let previousToy, let toy=toySprite.state?.position,
               hypot(toy.x-previousToy.x,toy.y-previousToy.y)>dt*240 {activity = .fast}
            updatePetOverlayAnchor(screen: rect, isTyping: false)
            return
        }
        escWasDown = false
        if let hit, !atCorner, !keyPressed, !NSEvent.modifierFlags.contains(.option), let field=screens.first(where:{$0.frame.contains(hit.point)}) {
            hunt(hit,in:field.frame,at:t)
        }
        if let button=pursuit?.button, down & (1 << button) != 0 {
            pursuit?.hold(at:t-huntStart)
        }
        if let pursuit {
            let age=t-huntStart
            let away=hypot(cur.x-pursuit.target.x,cur.y-pursuit.target.y)>18
            let follow=away && age>(down != 0 ? 1.0/60:PawHunt.minimumPress)
            lastMove=t
            if age<pursuit.duration && !follow && roll<huntStart {
                activity = .fast
                presentPets(pursuit.sample(age),paint:paint)
                if hit != nil, let lead=active.first(where:{$0.sprite.pose.huntFlash>0}) {
                    lead.sprite.displayIfNeeded()
                }
                updatePetOverlayAnchor(screen: rect, isTyping: false)
                return
            }
            endHunt(resumeFollowing:follow)
        }
        if let action=photoRequest {
            let start=photoStart ?? (t+0.09)
            photoStart=start
            lastMove=t
            if (t-start)/photoTiming>action.duration+Double(active.count-1)*0.16 {photoRequest=nil}
        }
        if let cue = reaction, cue.phase(at: t) >= 1 { reaction = nil }
        if holding || reaction != nil { lastMove = t }
        let idle=down==0 ? t-lastMove:0
        let dt=cadence.motionStep(frameInterval,idle:idle)
        let quietTime=idle/timing
        let effectiveCorner = corner == 0 ? 2 : corner
        let anchorX=atCorner ? (effectiveCorner==1 ? rect.minX:rect.maxX) : min(rect.maxX,max(rect.minX,cur.x))
        let maxScale=zoom*(active.map { $0.sprite.pet.ratio }.max() ?? 1)
        let width=active.reduce(14.0){ $0 + zoom*$1.sprite.pet.ratio*118+1 }
        if anchorX+width>rect.maxX {side = -1}
        else if anchorX-width<rect.minX || anchorX+width+70<rect.maxX {side=1}
        let baseline=atCorner ? rect.minY+17*maxScale : min(rect.maxY-132*maxScale,max(rect.minY+17*maxScale,cur.y-81*maxScale))
        let field=Playfield(rect:rect,origin:CGPoint(x:anchorX+14*side,y:baseline),side:side,zoom:zoom)
        if active.count==3 && !focusing {
            if let game=scene?.chase,game.field.rect != rect {lastMove=t;scene=nil;director.resetDelay();displayToy(nil,t);updatePetOverlayAnchor(screen: rect, isTyping: false);return}
            if scene != nil && lastMove>=sceneStart {
                scene=nil
                director.resetDelay()
            }
            if let command=pendingScene, idle>0.36, active.allSatisfy({$0.lastSocial==nil || $0.returnDuration<=0.35}) {
                beginScene(t,in:field,command:command)
                pendingScene=nil
            }else if !atCorner && (scene == nil ? idle>=director.delay*timing : t>=nextScene) {
                beginScene(t,in:field)
            }else if atCorner, scene != nil, t>=nextScene {
                scene=nil;displayToy(nil,t)
            }
        }
        let elapsed=t-sceneStart
        if let scene=scene {
            let stage:[StagePet]
            if let chase=scene.chase {
                activity = .fast
                let frame=chase.sample(t:elapsed*scene.rate,clock:t)
                stage=frame.pets
                displayToy(frame.toy,t)
            } else {
                displayToy(nil,t)
                stage=scene.sample(elapsed,clock:t,side:side,zoom:zoom)
            }
            for mark in stage {
                let b=buddies[mark.pet.rawValue], f=zoom*mark.pet.ratio, p=mark.pose
                let target=CGPoint(x:anchorX+(14+zoom*mark.x)*side,y:baseline+40*f+zoom*mark.up)
                if !b.initialized || b.pos != target {b.locate(target)}
                b.pos=target;b.initialized=true;b.velocity = .zero
                b.angle=p.heading;b.nap=p.nap;b.raised=0;b.stride=p.stride.truncatingRemainder(dividingBy:2 * .pi);b.speed=0;b.motion=p.walk
                b.lastSocial=p;b.returnStart = -10
                if case .chase=scene.action {b.returnDuration=0;b.speed=p.run}
                else {b.returnDuration=0.35}
                b.sprite.factor=f;b.sprite.pose=p
                if paint {b.sprite.needsDisplay=true}
            }
            if scene.sleeping(elapsed), scene.sleeping(elapsed+0.12),
               active.allSatisfy({$0.nap>=1 && !$0.sprite.transition.active}) {
                activity = .asleep
            }
            layers(stage.map{$0.pet.rawValue})
            updatePetOverlayAnchor(screen: rect, isTyping: false)
            return
        }
        displayToy(nil,t)
        for b in active where b.lastSocial != nil && b.returnStart<0 {b.returnStart=t}
        if active.first?.lastSocial==nil {layers(active.reversed().map{$0.sprite.pet.rawValue})}
        if atCorner, let press=cornerHit {
            if down & (1 << press.button) != 0 {cornerRelease=max(cornerRelease,t+1.0/60)}
            if t-cornerRelease>0.28*timing {cornerHit=nil}
        }
        var spacing=14.0
        // Keep the next striker at the pointer. Ease back into the shared
        // scene slots before an automatic activity starts.
        let readyIndex=huntNumber % active.count
        let readiness = !atCorner ? (active.count==1 ? 1 : ease((director.delay*timing-idle)/1.15)) : 0
        for (i,b) in active.enumerated(){
            let pet=b.sprite.pet, f=zoom*pet.ratio
            spacing += f*59
            let delay=Double(i)*0.09

            var target=CGPoint(x:anchorX+spacing*side,y:baseline+f*40)
            if readiness>0 && i==readyIndex {
                // Follow with the lifted paw aimed at the cursor. A stationary
                // click changes the pose in place, including at fractional zoom.
                let toe=PawHunt.contact(pet,cell:10,side:-side)
                target.x+=(anchorX-toe.x*f-target.x)*readiness
                let y=max(rect.minY+57*f,min(rect.maxY-92*f,cur.y+toe.y*f))
                target.y+=(y-target.y)*readiness
            } else if readiness>0 && i<readyIndex {
                target.x+=side*(118*zoom*active[readyIndex].sprite.pet.ratio+1)*readiness
            }
            spacing += f*59+1
            // Keep a stable target while moving the pointer from a pet to its reply buttons.
            if holding && b.initialized && !atCorner && screens.contains(where: { $0.visibleFrame.contains(b.pos) }) {
                target = b.pos
                b.velocity = .zero
            }
            let dx=target.x-b.pos.x,dy=target.y-b.pos.y,distance=hypot(dx,dy)
            let age=t-b.returnStart
            if b.returnDuration==0 {
                b.returnDuration=distance>30 ? min(1.02,0.53+distance/3200)*gaitTiming:0.35
            }
            let regroup=b.returnDuration>0.35
            let answering = t-tap<0.5 || typing.sample(t+0.18).level>0
            // On waking, plant the paws through the turn. Begin the first step
            // just as the shoulders come up, even on a long pointer jump.
            if b.nap>0.75 && idle==0 && b.wake<t-0.5 {b.wake=t}
            let waking = !answering && !regroup && t-b.wake<0.70 && distance>12
            let pushOff=waking ? ease((t-b.wake-0.24*timing)/0.20) : 1
            let returning=b.lastSocial != nil && rect.insetBy(dx:-128,dy:-128).contains(b.pos)
            let snap = !b.initialized || (!returning && !rect.insetBy(dx:-10,dy:-10).contains(b.pos))
            let upright=1-ease(b.nap/0.55)
            let previous=b.pos
            if snap || (distance<0.65 && hypot(b.velocity.x,b.velocity.y)<16) {
                b.pos=target;b.velocity = .zero
            }else if regroup {
                // Ease the remaining distance to the live pointer. Limit late course changes.
                let before=ease((age-dt)/b.returnDuration)
                var k=(ease(age/b.returnDuration)-before)/max(1e-8,1-before)
                if distance>24 {k=min(k,1-exp(-dt/0.058))}
                b.pos.x+=k*dx;b.pos.y+=k*dy;b.velocity = .zero
            } else {
                let step=dt*(0.1+0.9*upright)*pushOff
                b.follow(target,dt:step,index:i,screen:rect.width,upright:upright)
            }
            let mx=b.pos.x-previous.x,my=b.pos.y-previous.y
            let pace=snap ? 0.0:hypot(mx,my)/dt
            if pace>240 {activity = .fast}
            if !b.initialized || b.pos != previous {b.locate(b.pos)}
            b.initialized=true
            let running = pace>9 && (!answering || (regroup ? age<b.returnDuration-0.10 : age>=0.76))
            let walking=waking && pushOff<1 ? 1 : running ? ease((pace-9)/78):0.0
            b.motion += (walking-b.motion)*(1-exp(-dt*(walking>b.motion ? 13.6:10.2)/gaitTiming))
            b.speed += ((running ? ease((pace-125)/460):0.0)-b.speed)*(1-exp(-dt*8.4))
            b.stride += dt*(pet.dog ? 10.2:11.8)*(0.76+0.78*b.speed)/gaitTiming
            let time=(t-tap-delay)/(atCorner ? timing:1), spin=(t-roll-delay)/(0.77*timing)
            let paw=time<0 ? 0.0 : ease(time/0.112)*(down != 0 ? 1.0 : (1-ease((time-0.18)/0.26)))
            let bark=i==voice ? ease((t-call)/0.09)*ease((callDuration-(t-call))/0.18):0
            let aim = atCorner ? side : cur.x>b.pos.x ? 1.0 : -1.0
            let rest = aim*(0.85+0.09*sin(t*1.55+Double(i))*(1-b.nap))
            let key=typing.sample(t-0.035*Double(i))
            let keyWeight=regroup ? max(1-b.motion,0.62*ease((b.returnDuration-age)/0.10)):1-b.motion
            let type=key.level*keyWeight*(1-paw)*(1-bark)*(1-b.nap)*(spin>0 && spin<1 ? 0:1)
            let doze = (active.count == 1 || atCorner) && (focusing || !b.sprite.transition.tracksThought)
            let rollOver=pet.dog && active.count==1 && PhotoPet.current==nil
            let settle=PhotoRest(quietTime-delay*4,doze:doze,roll:rollOver)
            let soloRoll=settle.belly
            let turn=rest*(1-soloRoll)+aim*1.2*soloRoll
            let targetAngle = waking ? atan2(dx,-dy) : running && pace>42 && distance>4 ? atan2(mx,-my) : turn*(1-0.78*paw)*(1-0.96*type)
            let delta=atan2(sin(targetAngle-b.angle),cos(targetAngle-b.angle))
            let turnLimit=dt*(running ? 9.2:7.4)
            b.angle=snap ? rest : b.angle+max(-turnLimit,min(turnLimit,delta*(1-exp(-dt*(running ? 11.5:8.0)))))
            if abs(b.angle) > 2 * .pi {b.angle=b.angle.truncatingRemainder(dividingBy:2 * .pi)}
            b.nap=max(settle.nap,b.nap-dt*(!answering ? 3.8:5))
            // Keep the paw chosen at press time throughout a drag.
            if paw<=0 { b.raised=0 }
            else if b.raised==0 { b.raised=sin(b.angle)>0 ? -1:1 }
            var pose=Pose(t:t+Double(i)*0.93,walk:b.motion,stride:b.stride,nap:b.nap,tap:paw,flip:ease(spin),call:bark,look:settle.look,both:both,heading:b.angle,stretch:settle.stretch,run:b.speed,typing:type,pawL:key.left,pawR:key.right,raised:b.raised)
            pose.belly=soloRoll
            pose.keySide=key.side
            if soloRoll>0 {
                b.lastSocial=pose;b.returnStart = -10
            }else if let prior=b.lastSocial {
                let contact=1-ease(age/0.145)
                let turn=regroup ? 1-ease(age/0.09) : 1-ease((age-0.055)/0.16)
                let release=1-ease(age/0.32)
                pose.typing=max(pose.typing,prior.typing*release)
                pose.pawL+=prior.pawL*release;pose.pawR+=prior.pawR*release
                pose.sleepMark=prior.sleepMark
                pose.belly=prior.belly*contact
                pose.cuddle=prior.cuddle*contact
                pose.watch=prior.watch*contact
                pose.duck=prior.duck*contact
                pose.bat=prior.bat*contact
                pose.nap=max(pose.nap,prior.nap*(1-ease((age-0.055)/0.16)))
                pose.walk*=1-pose.nap
                pose.run*=1-pose.nap
                pose.heading += atan2(sin(prior.heading-pose.heading),cos(prior.heading-pose.heading))*turn
                // The first regroup tick has zero travel. Keep the actor on
                // its feet while it turns toward the next step.
                if prior.huntCell>=0 && regroup && age<0.19 && !answering && distance>20 {
                    pose.walk=max(pose.walk,0.62)
                    if abs(dx)>10 {pose.heading=dx>0 ? 1.45:-1.45}
                }
                if age>=b.returnDuration {b.lastSocial=nil;b.returnDuration=0.35}
            }
            if let action=photoRequest,let start=photoStart {
                let u=((t-start)/photoTiming-Double(i)*0.16)/action.duration
                if u >= 0 {
                    pose=Pose(t:pose.t,heading:aim*0.62,photoAction:action.rawValue,photoPhase:min(1,u))
                }
            } else if atCorner, let press=cornerHit {
                let dir:Double=press.point.x<b.pos.x ? -1:1
                let high=press.point.y>b.pos.y
                let cell=t<cornerRelease ? (high ? 9:3) : (high ? 8:0)
                let flash=1-ease((t-tap)/PawHunt.minimumPress)
                pose=Pose(t:pose.t,heading:dir*1.49,huntCell:cell,huntSide:dir,huntFlash:flash)
            }
            if let cue = reaction, cue.pet == pet, photoRequest == nil, cornerHit == nil,
               b.motion < 0.12, type == 0, !focusing {
                pose = cue.gesture.pose(phase: cue.phase(at: t), clock: pose.t, heading: aim * 0.62)
            }
            b.sprite.factor=f;b.sprite.pose=pose
            if paint {b.sprite.needsDisplay=true}
        }
        // Only steady poses can slow down. Let the last footfall, turn,
        // stretch, sleep roll or interrupted action finish at normal cadence.
        if idle>0.55, activity != .fast, photoRequest==nil, cornerHit==nil,
           t-roll>0.77*timing+0.2, t-call>callDuration, t-tap>0.44*timing+0.2,
           active.allSatisfy({ !$0.sprite.transition.active && !$0.sprite.transition.blinking &&
                               $0.motion<0.02 && $0.speed<0.04 }) {
            if quietTime>10, active.allSatisfy({$0.nap>=1}) {
                activity = .asleep
            } else if active.allSatisfy({ b in
                b.lastSocial==nil && b.nap==0 && b.sprite.pose.typing==0 &&
                b.sprite.pose.stretch==0 && b.sprite.pose.tap==0
            }) {
                activity = .still
            }
        }
        updatePetOverlayAnchor(screen: rect, isTyping: false)
    }
    private func testPawCursor() {
        MainActor.assumeIsolated {
            precondition(!self.pawCursorEnabled && !self.appState.pawCursorEnabled)
            // A window that keeps its arrow gets a click-through paw.
            let handoff = PawCursor.Handoff()
            let panel = handoff.viewport.panel
            precondition(panel.ignoresMouseEvents && !panel.isVisible && !panel.canBecomeKey)
            precondition(panel.styleMask.contains(.nonactivatingPanel))
            precondition(handoff.needsWindowCheck(at: .zero, time: 0))
            for frame in 0..<1440 {
                precondition(!handoff.needsWindowCheck(at: .zero, time: Double(frame)/120))
            }
            var probes = 0
            for frame in 1...120 {
                let p = NSPoint(x: frame, y: 0)
                if handoff.needsWindowCheck(at: p, time: 12 + Double(frame)/120) { probes += 1 }
            }
            precondition((15...20).contains(probes))
            for style in PawCursorStyle.allCases {
                guard let cursor = style.cursor else { preconditionFailure("Missing paw image for \(style)") }
                precondition(cursor.image.size == style.pointSize && cursor.image.representations.count == 3)
                if [.bai,.liu,.fan].contains(style) { precondition(cursor.hotSpot == NSPoint(x:1,y:1)) }
                for rep in cursor.image.representations {
                    let image = NSImage(size:style.pointSize)
                    image.addRepresentation(rep.copy() as! NSImageRep)
                    precondition(PawCursor.matches(NSCursor(image:image,hotSpot:style.hotSpot),cursor))
                }
                precondition(cursor.hotSpot == style.hotSpot && !PawCursor.matches(cursor, .arrow))
            }
            for cursor in [NSCursor.iBeam,.pointingHand,.openHand,.closedHand,.crosshair,
                           .dragCopy,.dragLink,.operationNotAllowed,.resizeLeftRight,.resizeUpDown] {
                precondition(!PawCursor.matches(cursor,.arrow))
            }
            self.appState.onSetPawCursor?(true)
            precondition(self.pawCursorEnabled && self.desktopSettings().item(withTitle: "爪爪指针")?.state == .on)
            self.togglePawCursor()
            precondition(!self.appState.pawCursorEnabled && self.desktopSettings().item(withTitle: "爪爪指针")?.state == .off)
            print("Paw cursor defaults, assets, hotspots, settings and menu sync OK (1x/2x/4x, protected cursors, stable handoff, same-window recovery, click-through paw)")
        }
    }
    private func testArtwork(_ pet:Pet) {
        let ctx=CGContext(data:nil,width:320,height:320,bitsPerComponent:8,bytesPerRow:1280,
                          space:CGColorSpace(name:CGColorSpace.sRGB)!,
                          bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rect=CGRect(x:0,y:0,width:320,height:320)
        let start=Portraits.firstInbetween
        var distinct=Set<Data>()
        for id in Array(0..<48)+Array(start..<(start+12)) {
            let image=Portraits.plainImage(pet:pet,cellID:id)
            precondition(image.width==320 && image.height==320)
            ctx.clear(rect)
            ctx.draw(image,in:rect)
            let pixels=Data(bytes:ctx.data!,count:320*1280)
            precondition(distinct.insert(pixels).inserted)
            if id>=start {
                let bottom=(0..<320).last { y in
                    (0..<320).contains { x in pixels[(y*320+x)*4+3]>128 }
                }
                precondition(bottom==301)
                let fit=PawWardrobeRenderer.anatomy(for:.builtin(pet),cell:id,mask:image,isDog:pet.dog)
                precondition(rect.contains(fit.eyeCenter) && rect.contains(fit.neckCenter))
            }
        }
    }
    private func testFetchTurn(_ pet:Pet) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {return}
        // Reverse the carrier mid-stride. The ball must cross the face with
        // the intermediate poses instead of jumping to the opposite cheek.
        let game=FetchGame(pets:[pet],positions:[CGPoint(x:430,y:380)],
                           visible:CGRect(x:0,y:0,width:1512,height:900),seed:97)
        var lastX:Double?,sawFront=false,delivered=false
        for i in 0..<360 {
            let u=max(0,min(1,(Double(i)/60-0.65)/0.095))
            let frame=game.sample(dt:1.0/60,cursor:CGPoint(x:550+150*u,y:390),zoom:0.76)
            let pose=frame.pets[0].pose
            if pose.carrier,let ball=frame.toy,ball.scaleFactor < (pet.dog ? 0.761:0.647) {
                if let x=lastX {precondition(abs(ball.position.x-x)<24)}
                lastX=ball.position.x
                if abs(pose.carryTurn ?? 7)<0.6 {sawFront=true}
            } else {lastX=nil}
            if sawFront && game.phase==0 {delivered=true}
        }
        precondition(sawFront && delivered)
    }
    private func testFrameOptions() {
        MainActor.assumeIsolated {
            let state=self.appState
            precondition(state.highFrameRate && !state.expandedMotion)
            let testID="PawExpansionCheck-"+UUID().uuidString
            let trial=UserDefaults(suiteName:testID)!
            trial.set(true,forKey:"liu60")
            Portraits.restoreExpansion(from:trial)
            precondition(Portraits.expandedMotion && trial.bool(forKey:"expandedMotion") && trial.object(forKey:"liu60")==nil)
            trial.set(false,forKey:"expandedMotion")
            trial.set(true,forKey:"liu60")
            Portraits.restoreExpansion(from:trial)
            precondition(!Portraits.expandedMotion && trial.object(forKey:"liu60")==nil)
            trial.removePersistentDomain(forName:testID)
            var timing=DesktopCadence()
            func checkRate(_ activity:DesktopCadence.Activity, _ expected:Double, ceiling:Double=120) {
                timing.update(at:1,activity:activity,ceiling:ceiling,displayTick:false,highFrameRate:self.highFrameRate)
                precondition(timing.rate == expected)
            }
            checkRate(.fast,120)
            checkRate(.fast,60,ceiling:60)
            checkRate(.fast,120)
            let paints=(0..<120).filter { timing.shouldPaint(at:1 + Double($0)/120) }
            precondition(paints.count==60)
            state.onSetHighFrameRate?(false)
            checkRate(.fast,60)
            checkRate(.still,30)
            checkRate(.asleep,12)
            state.onSetExpandedMotion?(true)
            precondition(state.expandedMotion && !state.highFrameRate)
            for pet in Pet.allCases {
                precondition(Portraits.isExpanded(pet,custom:nil))
                self.testArtwork(pet)
                self.testFetchTurn(pet)
            }
            let menu=self.desktopSettings()
            func select(_ title:String, _ expected:NSControl.StateValue) {
                let index=menu.indexOfItem(withTitle:title)
                precondition(index>=0 && menu.item(at:index)?.state==expected)
                menu.performActionForItem(at:index)
            }
            select("高帧率跟随",.off)
            precondition(state.highFrameRate && state.expandedMotion)
            checkRate(.fast,120)
            for expanded in [true,false] {
                if !expanded {select("动作扩帧",.on)}
                precondition(state.expandedMotion == expanded)
                for pet in Pet.allCases {
                    for run in [0.0,1.0] {
                        let cells=(0..<8).map { n in
                            PhotoMotion.debugCellName(pet,Pose(walk:1,stride:(Double(n)+0.5) * .pi/4,run:run))
                        }
                        precondition(Set(cells).count == (expanded ? 8:4))
                    }
                }
            }
            print("60/120 Hz tracking, 60 FPS painting, idle rates, 48/60 artwork and menu sync OK")
        }
    }
    func test(){
        testPawCursor()
        testFrameOptions()
        let originalMode=mode
        precondition(Portraits.available)
        precondition(Portraits.sleepingBai != nil && Portraits.sideSleepingBai != nil)
        precondition(PetRecord.list().isEmpty && PhotoPet.custom(for: .bai) == nil)
        for sheet in [Portraits.frames,Portraits.extra,Portraits.hunt,Portraits.flow] {
            precondition(sheet.count==Pet.allCases.count)
            for row in sheet {
                precondition(row.count==12 && row.allSatisfy { $0.width==320 && $0.height==320 })
            }
        }
        if let area=NSScreen.main?.frame {
            let targets=[CGPoint(x:area.minX+1,y:area.maxY-1),CGPoint(x:area.maxX-1,y:area.minY+1),
                         CGPoint(x:area.midX,y:area.midY)]
            choose(cast:0)
            for point in targets {
                let time=now()
                hunt(.init(point:point,time:time,count:1,button:0),in:area,at:time)
                let h=pursuit!, stage=h.sample(0)
                precondition(h.impact==0 && h.button==0)
                presentPets(stage)
                let mark=stage.last!, b=buddies[mark.pet.rawValue]
                let toe=PawHunt.contact(mark.pet,cell:mark.pose.huntCell,side:mark.pose.huntSide)
                let bounds=b.spriteFrame, scale=b.sprite.factor
                precondition(hypot(bounds.midX+toe.x*scale-point.x,bounds.midY-toe.y*scale-point.y)<0.8)
                precondition(b.panel.ignoresMouseEvents && mark.pose.huntFlash>0)
                b.sprite.displayIfNeeded()
            }
            endHunt()
            print("Panel placement (upper left, lower right, centre) and click passthrough OK")
        }
        for selection in [0,1,2,3,originalMode] {
            menuNeedsUpdate(menu)
            let entry=menu.items.first{$0.action == #selector(selectPet(_:)) && $0.tag==selection}!
            selectPet(entry)
            let cast=active.map{$0.sprite.pet}
            precondition(cast == (selection==0 ? Pet.allCases:[Pet.allCases[selection-1]]))
            menuNeedsUpdate(menu)
            precondition(menu.items.first{$0.action == #selector(selectPet(_:)) && $0.state == .on}?.tag==selection)
            precondition(menu.item(withTitle:"桌面互动")?.submenu?.items.count==PhotoActivity.allCases.count)
            for b in active {b.sprite.displayIfNeeded()}
        }
        menuNeedsUpdate(menu)
        precondition(menu.items.allSatisfy { !$0.title.contains("订单") && !$0.title.contains("照片") && !$0.title.contains("档案") })
        precondition(menu.item(withTitle:"宠物叫声…") != nil)
        MainActor.assumeIsolated {
            let actions = NSMenu()
            self.addAIItems(to: actions)
            precondition(actions.items.contains { $0.title.contains("AI 互联") })
            precondition(self.appState.bridgeHub === self.bridgeHub && !self.bridgeHub.settings.enabled)
            precondition(SettingsTab.allCases == [.desktop, .ai, .plugins])
        }
        print("Free AI hub, plugins and opt-in connection OK")
        print("144 portrait frames + 36 extra poses for all three, trio selection and clean menu OK")
        choose(cast:originalMode)
        for action in PhotoActivity.allCases {
            playPhoto(action.rawValue)
            photoStart=now()-action.duration*photoTiming*0.52
            frame()
            precondition(active.allSatisfy{$0.sprite.pose.photoAction==action.rawValue})
            for b in active {b.sprite.displayIfNeeded()}
        }
        toggleBubbles()
        precondition(bubbles != nil && mousePlay != nil)
        if let area=NSScreen.main?.visibleFrame {
            playFrame(lastMove+0.04,0.04,CGPoint(x:area.midX,y:area.midY),area,false)
            precondition(toyPanel.ignoresMouseEvents && toySprite.bubbles != nil)
            toySprite.displayIfNeeded()
        }
        togglePlay()
        precondition(mousePlay != nil && bubbles==nil && toySprite.bubbles==nil)
        toggleFetch()
        precondition(mousePlay==nil && throwing)
        endPlay()
        print("Photo interactions and toy handoff OK")
        MainActor.assumeIsolated {
            let beforePets = self.deskTime.today.pets
            let beforeSnacks = self.deskTime.today.snacks
            self.playPhoto(PhotoActivity.petting.rawValue)
            self.playPhoto(PhotoActivity.snack.rawValue)
            precondition(self.deskTime.today.pets == beforePets + 1)
            precondition(self.deskTime.today.snacks == beforeSnacks + 1)

            self.deskTime.startFocus(minutes:25)
            precondition(self.deskTime.isFocusing)
            self.frame()
            self.deskTime.endFocus()
            precondition(!self.deskTime.isFocusing)

            let houseWin = PawHouseWindowController(state:self.appState)
            houseWin.window.contentView?.layoutSubtreeIfNeeded()
            for tab in PawTab.allCases {
                self.appState.selectedTab = tab
                houseWin.window.contentView?.layoutSubtreeIfNeeded()
            }
            self.appState.selectedTab = .settings
            for page in SettingsTab.allCases {
                self.appState.settingsTab = page
                houseWin.window.contentView?.layoutSubtreeIfNeeded()
            }
            self.appState.settingsTab = .desktop
            self.syncAppState()
            self.appState.startMeadowDemo()
            guard let prompt = self.appState.meadowNote?.question, let choice = prompt.actions.first else {
                preconditionFailure("Missing offline question")
            }
            precondition(self.appState.reply(prompt, choice: choice))
            precondition(self.appState.meadowNote?.question == nil && !self.bridgeHub.isRunning)
            self.appState.endMeadowDemo()
            precondition((try? PawPlugin.bundledCodex())?.isCodex == true)
            for name in ["writer", "notes", "terminal", "preview", "finder", "reminders"] {
                guard let url = Bundle.main.url(forResource: name, withExtension: "pawplugin", subdirectory: "Integrations/plugins"),
                      (try? PawPlugin.read(url)) != nil else { preconditionFailure("Invalid bundled plugin: \(name)") }
            }
            print("Offline reply, settings pages and 7 bundled plugins OK")
            let pop = MenuBarPopoverController(state:self.appState)
            precondition(!pop.isShown)
            self.applyRoster(.trio, persist:false)

            let testArea = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
            let outSpec = ShiftActorSpec(member: .builtin(.bai), slot: .bai, custom: nil, name: "小白", isDog: true, voicePet: VoicePet.trio[0])
            let inSpec = ShiftActorSpec(member: .builtin(.fan), slot: .fan, custom: nil, name: "饭团", isDog: false, voicePet: VoicePet.trio[2])
            for scenario in ShiftScenario.allCases {
                let s = ShiftChangeSession(outgoing: outSpec, incoming: inSpec, scenario: scenario,
                                           deskSpot: CGPoint(x: testArea.midX, y: testArea.midY),
                                           screenRect: testArea, finalSide: 1, zoom: self.zoom, startTime: 100.0)
                var sawVoiceCue = false
                var sawBubble = false
                for step in 0...12 {
                    let t = 100.0 + s.duration * Double(step) / 12.0 + (step == 12 ? 0.01 : 0)
                    if !s.consumeVoiceCues(at: t).isEmpty { sawVoiceCue = true }
                    let f = s.sample(at: t)
                    if f.incoming.visual.bubbleText != nil || f.outgoing.visual.bubbleText != nil { sawBubble = true }
                    self.shiftOutBuddy.sprite.overridePet = outSpec.slot
                    self.shiftOutBuddy.sprite.forceBuiltin = true
                    self.shiftOutBuddy.sprite.pose = f.outgoing.pose
                    self.shiftOutBuddy.sprite.shiftVisual = f.outgoing.visual
                    self.shiftOutBuddy.sprite.displayIfNeeded()
                    self.shiftInBuddy.sprite.overridePet = inSpec.slot
                    self.shiftInBuddy.sprite.forceBuiltin = true
                    self.shiftInBuddy.sprite.pose = f.incoming.pose
                    self.shiftInBuddy.sprite.shiftVisual = f.incoming.visual
                    self.shiftInBuddy.sprite.displayIfNeeded()
                    if step == 12 { precondition(f.finished) }
                }
                precondition(sawVoiceCue && sawBubble)
            }
            self.shiftOutBuddy.sprite.shiftVisual = nil
            self.shiftInBuddy.sprite.shiftVisual = nil
            self.setShiftStyle(.bicker)
            precondition(self.appState.shiftStyle == .bicker)
            self.applyRoster(.trio, persist: false)
            self.setShiftAutoMinutes(30)
            precondition(self.appState.shiftAutoMinutes == 30 && self.appState.shiftNextText.isEmpty)
            self.applyRoster(ActiveRoster(members: [.builtin(.bai)]), persist: false)
            precondition(!self.appState.shiftNextText.isEmpty)
            self.setShiftAutoMinutes(0)
            self.setShiftStyle(.random)
            self.shiftToNext()
            precondition(self.activeRoster.members.count == 1 && self.activeRoster.members[0] != .builtin(.bai))
            self.applyRoster(.trio, persist: false)

            let testDock = PawPlayDockController()
            testDock.sync(activeToy: .bubbles, screen: testArea)
            testDock.hide()
            let testQuick = PawQuickPlayController()
            precondition(!testQuick.isVisible)

            let sampleLook = PetWardrobe(hat: .beret, eyewear: .roundGold, neck: .plaidScarf, outfit: .knitSweater)
            self.appState.updateWardrobe(sampleLook, for: .builtin(.bai))
            precondition(PawWardrobeStore.shared.wardrobe(for: .builtin(.bai)) == sampleLook)
            for pet in Pet.allCases {
                for cellID in [0, 3, 4, 8, 10, 11] {
                    let img = Portraits.plainImage(pet: pet, cellID: cellID)
                    let a = PetAnatomyCache.shared.anatomy(cacheKey: "check-\(pet.rawValue)-\(cellID)", image: img, cellID: cellID, isDog: pet.dog)
                    precondition(a.headWidth >= 40 && a.neckWidth >= 28 && a.torsoRect.width >= 30 && a.torsoRect.height >= 30)
                }
            }
            self.buddies[0].sprite.displayIfNeeded()
            let theme = OOTDTheme.forToday()
            let eval = RunwayResult.evaluate(wardrobe: sampleLook, theme: theme, petName: "小白")
            precondition((50...100).contains(eval.score) && !eval.comment.isEmpty)
            self.appState.updateWardrobe(.empty, for: .builtin(.bai))
            precondition(PawWardrobeStore.shared.wardrobe(for: .builtin(.bai)).isEmpty)
        }
        print("Trio roster, Wardrobe, ShiftChange (3 scenarios), PawHouseWindow, Popover and focus OK")
        menuNeedsUpdate(menu)
        let defaults=VoicePet.trio.compactMap(voices.original)
        let durations=defaults.compactMap{NSSound(data:$0)?.duration}
        precondition(Set(defaults).count==3 && durations.count==3 && durations.allSatisfy{(0.05...2.5).contains($0)})
        precondition(active.allSatisfy{$0.panel.isVisible && $0.panel.ignoresMouseEvents})
        hello()
        DispatchQueue.main.asyncAfter(deadline:.now()+0.34){
            self.togglePause()
            precondition(self.buddies.allSatisfy{!$0.panel.isVisible})
            self.togglePause()
            print("mouse passthrough, greeting and pause/resume OK",self.active.map{$0.panel.frame.origin})
            NSApp.terminate(nil)
        }
    }
}
let app=NSApplication.shared
let family=Family()
app.setActivationPolicy(.accessory)
app.delegate=family
app.run()
