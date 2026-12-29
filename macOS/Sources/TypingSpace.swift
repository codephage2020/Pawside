import AppKit

// Only window geometry is used. No window titles, images or keyboard payloads.
struct EditingArea {
    var input=InputGeometry()
    var front:CGRect?
    var popups=[CGRect]()
    var candidates=[CGRect]()

    static func read(pid:pid_t,top:Double)->EditingArea {
        var area=EditingArea()
        let mine=ProcessInfo.processInfo.processIdentifier
        if let rows=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]] {
            for row in rows {
                guard let owner=row[kCGWindowOwnerPID as String] as? Int32,owner != mine,
                      let layer=row[kCGWindowLayer as String] as? Int,layer>=0,
                      let values=row[kCGWindowBounds as String] as? [String:Any],
                      let frame=CGRect(dictionaryRepresentation:values as CFDictionary),
                      frame.width>=36,frame.height>=15,
                      (row[kCGWindowAlpha as String] as? Double ?? 1)>0.01 else {continue}
                let r=CGRect(x:frame.minX,y:top-frame.maxY,width:frame.width,height:frame.height)
                if layer==0 && owner==pid && area.front==nil && r.width>140 && r.height>90 {
                    area.front=r
                }
                // Candidate lists can be above or below the caret. Include
                // elevated helper panels and compact inline popovers alike.
                if r.width<=1150 && r.height<=560 && (layer>0 || area.front==nil) {
                    area.popups.append(r)
                    if layer>0 && r.width>=52 && r.height>=28 && r.height<=435 {
                        area.candidates.append(r)
                    }
                }
            }
        }
        area.input=InputGeometry.read(pid:pid,top:top)
        return area
    }

    func hasCandidate(at pointer:CGPoint)->Bool {
        let focus=input.caret ?? input.field ?? CGRect(origin:pointer,size:CGSize(width:1,height:1))
        let anchor=focus.height>250 ? CGRect(origin:pointer,size:CGSize(width:1,height:1)):focus
        return candidates.contains { $0.intersects(anchor.insetBy(dx:-175,dy:-135)) }
    }

    func region(in visible:CGRect,pointer:CGPoint,click:CGPoint?)->WritingRegion {
        let localField=input.field.map{$0.intersection(visible)}.flatMap{$0.isEmpty ? nil:$0}
        // Insertion points have zero width in many native text fields.
        let caret=input.caret.map{$0.insetBy(dx:-1,dy:-1).intersection(visible)}.flatMap{$0.isEmpty ? nil:$0}
        let compact=localField.flatMap{ $0.height<visible.height*0.54 ? $0:nil }
        let hit=click.flatMap{visible.contains($0) && front?.contains($0) != false ? $0:nil}
        var point=hit ?? pointer
        if let caret {
            point=CGPoint(x:caret.midX,y:caret.midY)
        } else if let field=localField {
            if !field.contains(point) {point=field.contains(pointer) ? pointer:CGPoint(x:field.midX,y:field.midY)}
            if compact != nil {point.y=field.midY}
        }

        // Keep the complete sprite canvases clear of the field and any popup.
        // The ordinary window level also lets a new IME draw over us immediately.
        var blocks=popups.filter{$0.intersects(visible)}.map{$0.insetBy(dx:-10,dy:-10)}
        if let compact {
            blocks.append(compact.insetBy(dx:-9,dy:-8))
        } else {
            // A document-sized text area needs a clear writing line. Without
            // AX bounds, a wider band covers the likely multi-line composer.
            let half=caret.map{max(32,$0.height/2+16)} ?? 62
            let line=localField ?? visible
            blocks.append(CGRect(x:line.minX-9,y:point.y-half,width:line.width+18,height:2*half))
        }
        if let caret {blocks.append(caret.insetBy(dx:-12,dy:-6))}
        return WritingRegion(visible:visible,field:compact,point:point,blocks:blocks)
    }

    func placement(in visible:CGRect,size:CGSize,pointer:CGPoint,click:CGPoint?,previous:CGRect?)->CGRect? {
        region(in:visible,pointer:pointer,click:click).seat(size,previous)
    }
}

struct WritingRegion {
    let visible:CGRect
    let field:CGRect?
    let point:CGPoint
    let blocks:[CGRect]

    func seat(_ size:CGSize,_ previous:CGRect?)->CGRect? {
        Perch.choose(visible:visible,size:size,obstacles:blocks,near:point,previous:previous,field:field)
    }
}

// One background query at a time. The first key uses a conservative fallback
// immediately. Ignore late replies from a previous app, screen or session.
final class TypingSpace {
    private let queue=DispatchQueue(label:"local.pawtrio.layout",qos:.userInitiated)
    private var generation=0, busy=false, lastCheck = -100.0
    private var area=EditingArea()
    private var owner:pid_t=0
    private var display=CGRect.zero
    private(set) var active=false
    private var lastKey = -100.0
    private var firstKey = -100.0
    private var pointer=CGPoint.zero
    private var lastClick:CGPoint?
    private var previous:CGRect?
    private var lastPlacement:CGSize?
    private var dirty=true
    private var safeRegion:WritingRegion?
    var currentAvoidRects: [CGRect] { active ? (safeRegion?.blocks ?? []) : [] }
    var currentCaret: CGRect? { active ? area.input.caret : nil }
    func allows(_ path:CGRect)->Bool {
        guard let region=safeRegion else {return false}
        return region.visible.contains(path) && !region.blocks.contains(where:path.intersects)
    }
    private var shownAt = -100.0
    private var glideFrom:CGRect?
    private var glideStart = -100.0

    func reset() {
        generation+=1
        active=false;safeRegion=nil;previous=nil;glideFrom=nil;lastPlacement=nil;area=EditingArea()
        lastCheck = -100;owner=0;lastClick=nil;dirty=true
    }

    func hit(_ t:Double,at point:CGPoint,click:CGPoint?) {
        if !active {
            reset()
            firstKey=t;pointer=point;lastClick=click
        }
        lastKey=t;active=true
    }

    func pickingCandidate(_ point:CGPoint)->Bool {
        active && area.candidates.contains(where:{$0.insetBy(dx:-10,dy:-10).contains(point)})
    }

    func update(_ t:Double,visible:CGRect,top:Double,point:CGPoint,clicked:Bool) -> Bool {
        guard active else {return false}
        let age=t-lastKey
        // Keep the group parked across short pauses and candidate selection.
        let composing=area.hasCandidate(at:lastClick ?? pointer)
        let selectedElsewhere=clicked && !pickingCandidate(point)
        if (age>3.4 && !composing) ||
            (age>0.85 && (selectedElsewhere || (!composing && hypot(point.x-pointer.x,point.y-pointer.y)>100))) {
            reset();return false
        }
        if selectedElsewhere || visible != display {
            if selectedElsewhere {lastClick=point}
            pointer=point;previous=nil;glideFrom=nil;dirty=true
        } else if clicked {
            // Selecting a candidate leaves the insertion point where it was.
            pointer=point
        }
        if t-lastCheck >= (age>3.4 ? 0.28:0.115) || visible != display || clicked {
            let pid=NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            if pid != owner || display != visible {
                if owner != 0 && pid != owner && !selectedElsewhere {lastClick=nil;pointer=point}
                generation+=1;owner=pid;display=visible;area=EditingArea();dirty=true
                previous=nil;glideFrom=nil
            }
            if !busy {
                busy=true;lastCheck=t
                let id=generation
                queue.async { [weak self] in
                    let snapshot=EditingArea.read(pid:pid,top:top)
                    DispatchQueue.main.async {
                        guard let self else {return}
                        self.busy=false
                        guard self.active && id==self.generation else {return}
                        self.area=snapshot
                        self.dirty=true
                    }
                }
            }
        }
        return true
    }

    private func currentFrame(_ t:Double)->CGRect? {
        guard let to=previous,let from=glideFrom else {return previous}
        let u=FamilyScene.ramp((t-glideStart)/0.22)
        if u>=1 {glideFrom=nil;return to}
        return from.offsetBy(dx:(to.minX-from.minX)*u,dy:(to.minY-from.minY)*u)
    }

    func parking(_ t:Double,size:CGSize)->(box:CGRect?,alpha:Double) {
        if dirty || size != lastPlacement {
            let focus=area.input.caret ?? area.input.field
            let screen=focus.flatMap { f in
                NSScreen.screens.first{$0.frame.contains(CGPoint(x:f.midX,y:f.midY))}?.visibleFrame
            } ?? display
            let region=area.region(in:screen,pointer:pointer,click:lastClick)
            safeRegion=region
            let current=currentFrame(t)
            let target=region.seat(size,previous)
            if let current,let target,current != target {
                let path=current.union(target)
                let distance=hypot(current.midX-target.midX,current.midY-target.midY)
                // A small move along the edge can glide. If a candidate opens
                // in our path, clear its entire area in this same frame.
                if distance<270 && screen.contains(path) && !region.blocks.contains(where:path.intersects) {
                    if target != previous {glideFrom=current;glideStart=t}
                } else {
                    glideFrom=nil
                    if distance>60 {shownAt=t}
                }
            } else {
                glideFrom=nil
                if current==nil {shownAt=t}
            }
            previous=target;lastPlacement=size;dirty=false
        }
        let fade=FamilyScene.ramp((t-max(firstKey+0.03,shownAt))/0.21)
        return (currentFrame(t),fade)
    }
}
