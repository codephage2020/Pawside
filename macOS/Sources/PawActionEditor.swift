import AppKit
import SwiftUI

/// A snapshot keeps the editor and exporter on the same sheet order, including
/// any inbetweens. Never take drawings from another pet sharing the live seat.
struct PawActionArtwork: Identifiable {
    let id = UUID()
    let frames: [CGImage]
    let beginDrawing: Bool

    init?(member: RosterMember, photo: PhotoPet?, includeExtra: Bool = true, beginDrawing: Bool = false) {
        self.beginDrawing = beginDrawing
        var images: [CGImage]
        if let id = member.customID, let photo, photo.record.id == id {
            images = photo.frames
            if photo.hasInbetweens {
                images += (0..<12).compactMap { photo.inbetween($0, plain: true) }
            }
        } else if let pet = member.builtinPet, Portraits.available {
            images = (0..<48).map { Portraits.plainImage(pet: pet, cellID: $0) }
            if (includeExtra || Portraits.expandedMotion) && Portraits.hasExtraFrames(pet, custom: nil) {
                images += (0..<12).map { Portraits.plainImage(pet: pet, cellID: Portraits.firstInbetween + $0) }
            }
        } else { return nil }
        guard images.count == 48 || images.count == 60 else { return nil }
        frames = images
    }
}

struct PawActionEditor: View {
    typealias Action = PawCustomAction
    let member: RosterMember
    let frames: [CGImage]
    @Binding var actions: [Action]
    let petName: String
    let beginDrawing: Bool
    @Environment(\.dismiss) private var dismiss
    @SwiftUI.State private var original: Action?
    @SwiftUI.State private var draft: Action = .blank
    @SwiftUI.State private var baseline: Action = .blank
    @SwiftUI.State private var selected = 0
    @SwiftUI.State private var group = 0
    @SwiftUI.State private var start: Date?
    @SwiftUI.State private var feedback = ""
    @SwiftUI.State private var confirmation: Confirmation?
    @SwiftUI.State private var sheet: PawActionFrames?
    @SwiftUI.State private var composing = false
    @SwiftUI.State private var direct = false
    @SwiftUI.State private var initialized = false
    @SwiftUI.State private var prompt = ""

    private enum Confirmation: Int, Identifiable {
        case close, delete, replace, draw
        var id: Int { rawValue }
    }
    @SwiftUI.State private var pending: Action?
    @SwiftUI.State private var pendingSaved = false

    private var current: Action.Beat? {
        draft.beats.indices.contains(selected) ? draft.beats[selected] : nil
    }
    private var issue: String? {
        if let issue = draft.issue(frameCount: frames.count) { return issue }
        if draft.usesSheet && draft.sheet != sheet?.id { return "找不到新画的图，请重新生成或移除缺失的帧" }
        if actions.contains(where: { $0.name != original?.name && $0.name.lowercased() == draft.name.lowercased() }) {
            return "已有同名动作，请改名"
        }
        if original == nil && actions.count >= Action.limit { return "已存满 24 个动作，请先删除一个" }
        return nil
    }
    private var dirty: Bool { draft != baseline }
    private var selectedTime: Binding<Double> {
        Binding(get: { Double(current?.ms ?? 150) }, set: { value in
            guard current != nil else { return }
            stop()
            draft.beats[selected].ms = Int(value.rounded())
        })
    }

    var body: some View {
        VStack(spacing: 12) {
            if composing {
                PawActionComposer(petName: petName, frames: frames, actions: actions, prompt: $prompt) {
                    if direct { dismiss() } else { composing = false }
                } ready: { action, drawings in
                    sheet = drawings
                    load(action, saved: false)
                    direct = false
                    composing = false
                    selected = 0
                    start = Date()
                    feedback = "已画好 12 帧。可以调整节奏，或直接保存。"
                }
            } else {
                heading
                HStack(spacing: 12) {
                    preview
                    gallery
                }
                timeline
                footer
            }
        }
        .padding(18)
        .frame(width: 664)
        .font(.system(size: 13))
        .foregroundStyle(PawTheme.ink)
        .background(PawAtmosphericCanvas())
        .onAppear {
            guard !initialized else { return }
            initialized = true
            load(actions.first ?? .highFive, saved: !actions.isEmpty)
            direct = beginDrawing
            composing = beginDrawing
        }
        .onExitCommand { if !composing { close() } }
        .interactiveDismissDisabled()
        .alert(item: $confirmation) { choice in
            let deleting = choice == .delete
            return Alert(title: Text(deleting ? "删除「\(original?.name ?? "")」？" : "放弃这次编辑？"),
                         message: Text(deleting ? "已导出的嵌入包会保留这个动作。" : "可以先返回编辑器保存动作。"),
                         primaryButton: .destructive(Text(deleting ? "删除" : "放弃")) {
                             switch choice {
                             case .close: dismiss()
                             case .delete: remove()
                             case .replace: if let pending { load(pending, saved: pendingSaved) }
                             case .draw: composing = true
                             }
                         }, secondaryButton: .cancel(Text("取消")))
        }
    }

    private var heading: some View {
        HStack(spacing: 12) {
            Text("自定义动作").font(.system(size: 18, weight: .bold))
            TextField("动作名，如「击掌」", text: $draft.name)
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .padding(.horizontal, 12).frame(height: 34)
                .background(NeuInsetSurface(radius: 12, depth: 2))
                .accessibilityLabel("动作名")
                .onChange(of: draft.name) { _, _ in feedback = "" }
            Menu {
                ForEach(actions) { action in
                    Button(action.name) { choose(action, saved: true) }
                }
                if !actions.isEmpty { Divider() }
                Button("从「击掌」示例开始") { choose(.highFive) }
                if original != nil {
                    Button("另存为新动作") {
                        var copy = draft
                        copy.name = String(copy.name.prefix(14)) + "副本"
                        load(copy, saved: false)
                    }
                    Button("删除此动作…", role: .destructive) { confirmation = .delete }
                }
                Divider()
                Menu("交换原画编排") {
                    Button("复制原画说明") {
                        copy(Action.prompt(frameCount: frames.count), message: "已复制原画说明")
                    }
                    Button("粘贴动作 JSON") { paste() }
                    Button("复制当前动作 JSON") {
                        if let data = try? JSONEncoder().encode(draft) {
                            copy(String(decoding: data, as: UTF8.self), message: "已复制，可粘贴给另一只伙伴")
                        }
                    }.disabled(issue != nil || draft.sheet != nil)
                }
            } label: {
                Text("我的动作 · \(actions.count)")
            }
            .fixedSize()
            Button { choose(.blank) } label: { Label("新建", systemImage: "plus") }
                .buttonStyle(PawSoftButtonStyle(compact: true))
            Button {
                stop()
                if dirty { confirmation = .draw } else { composing = true }
            } label: { Label("AI 画动作", systemImage: "sparkles") }
            .buttonStyle(PawSoftButtonStyle(active: true, compact: true)).fixedSize()
        }
    }

    private var preview: some View {
        ZStack {
            if let sky = NSImage(named: "Day") {
                Image(nsImage: sky).resizable().scaledToFill()
                    .frame(width: 222, height: 218)
            }
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: start == nil)) { clock in
                let index = previewIndex(at: clock.date)
                let beat = draft.beats.indices.contains(index) ? draft.beats[index] : Action.Beat(frame: 1, ms: 400)
                drawing(beat, size: 151)
                    .shadow(color: .black.opacity(0.13), radius: 3, y: 4)
                    .offset(y: -14)
            }
            VStack {
                Spacer()
                Button {
                    if start != nil {
                        selected = previewIndex(at: Date())
                        start = nil
                    } else { start = Date() }
                } label: {
                    Label(start == nil ? "循环试播" : "暂停", systemImage: start == nil ? "play.fill" : "pause.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14).frame(height: 30)
                        .pawGlass(in: Capsule(), interactive: true, scenic: true)
                }
                .disabled(draft.beats.isEmpty)
                .buttonStyle(.plain).padding(.bottom, 10)
            }
        }
        .frame(width: 222, height: 218)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func previewIndex(at date: Date) -> Int {
        guard let start, draft.duration > 0 else { return selected }
        let portion = max(0, date.timeIntervalSince(start)) * 1000 / Double(draft.duration)
        return draft.index(at: portion.truncatingRemainder(dividingBy: 1))
    }

    private func frame(_ beat: Action.Beat) -> CGImage? {
        if let index = beat.paintedIndex { return sheet?.image(index, outline: false) }
        return frames.indices.contains(beat.frame - 1) ? frames[beat.frame - 1] : nil
    }

    @ViewBuilder private func drawing(_ beat: Action.Beat, size: CGFloat) -> some View {
        if let image = frame(beat) {
            Image(decorative: image, scale: 1)
                .resizable().interpolation(.high).scaledToFit().frame(width: size, height: size)
                .scaleEffect(x: beat.mirror == true ? -1 : 1, y: 1)
        } else {
            Image(systemName: "photo.badge.exclamationmark")
                .foregroundStyle(PawTheme.danger).frame(width: size, height: size)
        }
    }

    private var gallery: some View {
        PawCard(padding: 12, radius: 20) {
            VStack(spacing: 9) {
                HStack(spacing: 4) {
                    ForEach(Array(0..<(frames.count / 12)) + (sheet == nil ? [] : [5]), id: \.self) { index in
                        Button(["日常","跑跳","互动","转身","扩帧","新画"][index]) { group = index }
                            .buttonStyle(PawSoftButtonStyle(active: group == index, compact: true))
                    }
                    Spacer(minLength: 0)
                    if sheet == nil { Text("\(frames.count) 帧").font(.caption).foregroundStyle(PawTheme.muted) }
                }
                Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                    ForEach(0..<2, id: \.self) { row in
                        GridRow {
                            ForEach(0..<6, id: \.self) { col in
                                let n = group * 12 + row * 6 + col + 1
                                let label = "\(n) · \(Action.Beat(frame: n, ms: 150).label)"
                                Button {
                                    insert(.init(frame: n, ms: draft.beats.isEmpty ? 400 : 150))
                                } label: {
                                    drawing(.init(frame: n, ms: 150), size: 55)
                                        .frame(maxWidth: .infinity).frame(height: 61)
                                        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 10))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(label).accessibilityLabel("添加原画 \(label)")
                                .disabled(draft.beats.count >= Action.beatLimit)
                            }
                        }
                    }
                }
                Text(draft.beats.isEmpty ? "点一下原画，添加第一帧" : "点原画插到选中帧之后，可重复添加")
                    .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(height: 218)
    }

    private var timeline: some View {
        PawCard(padding: 12, radius: 20) {
            VStack(spacing: 7) {
                HStack(spacing: 5) {
                    Text("动作顺序").font(.system(size: 14, weight: .semibold))
                    Text("\(draft.beats.count) 帧 · \(String(format: "%.2f", Double(draft.duration) / 1000)) 秒")
                        .monospacedDigit().foregroundStyle(PawTheme.muted)
                    Spacer()
                    PawTool(icon: "arrow.left", label: "向前移动一帧", size: 28) { move(-1) }
                        .disabled(selected <= 0)
                    PawTool(icon: "arrow.right", label: "向后移动一帧", size: 28) { move(1) }
                        .disabled(selected + 1 >= draft.beats.count)
                    PawTool(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", label: "左右翻转", size: 28,
                            selected: current?.mirror == true) {
                        guard let current else { return }
                        stop()
                        draft.beats[selected].mirror = current.mirror == true ? nil : true
                    }.disabled(current == nil)
                    PawTool(icon: "plus.square.on.square", label: "复制这一帧", size: 28) {
                        if let current { insert(current) }
                    }.disabled(current == nil || draft.beats.count >= Action.beatLimit)
                    PawTool(icon: "trash", label: "移除这一帧", size: 28) {
                        guard current != nil else { return }
                        stop()
                        draft.beats.remove(at: selected)
                        selected = min(selected, max(0, draft.beats.count - 1))
                    }.disabled(current == nil)
                }
                strip
                HStack(spacing: 10) {
                    Text(current.map { "第 \(selected + 1) 帧 · \($0.label)" } ?? "选中一帧")
                        .lineLimit(1).frame(width: 145, alignment: .leading)
                    Slider(value: selectedTime, in: 50...3000, step: 50).tint(PawTheme.mint)
                        .accessibilityLabel("停留毫秒数")
                    Text("\(current?.ms ?? 0) 毫秒").monospacedDigit().frame(width: 76, alignment: .trailing)
                    Stepper("停留时间", value: selectedTime, in: 50...3000, step: 50).labelsHidden()
                }
                .disabled(current == nil)
            }
        }
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 7) {
                    ForEach(Array(draft.beats.enumerated()), id: \.offset) { i, beat in
                        Button {
                            stop()
                            selected = i
                        } label: {
                            VStack(spacing: 0) {
                                drawing(beat, size: 46)
                                Text("\(beat.ms) ms").font(.system(size: 10, weight: .medium)).monospacedDigit()
                            }
                            .frame(width: 57, height: 68)
                            .background(selected == i ? PawTheme.mintSoft : PawTheme.well,
                                        in: RoundedRectangle(cornerRadius: 11))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(
                                selected == i ? PawTheme.mint : Color.clear, lineWidth: 1.5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).id(i)
                        .accessibilityLabel("第 \(i + 1) 帧，\(beat.label)，\(beat.ms) 毫秒")
                        .accessibilityAddTraits(selected == i ? .isSelected : [])
                    }
                }
            }
            .frame(height: 70)
            .overlay {
                if draft.beats.isEmpty {
                    Text("点原画添加一帧，或用 AI 画新动作").foregroundStyle(PawTheme.muted)
                }
            }
            .onChange(of: selected) { _, index in proxy.scrollTo(index) }
        }
    }

    private var footer: some View {
        HStack {
            Text(!feedback.isEmpty ? feedback : issue ?? (original == nil ?
                "保存后，可在桌面播放，也会随嵌入包一起导出。" : "编辑后重新导出，可更新网站里的动作。"))
                .font(.system(size: 12)).lineLimit(2)
                .foregroundStyle(feedback.isEmpty && issue != nil ? PawTheme.danger : PawTheme.muted)
            Spacer()
            Button("取消", action: close).buttonStyle(PawSoftButtonStyle())
            Button("保存动作", action: save)
                .buttonStyle(PawPrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(issue != nil)
        }
    }

    private func stop() { start = nil; feedback = "" }

    private func insert(_ beat: Action.Beat) {
        guard draft.beats.count < Action.beatLimit else { return }
        stop()
        selected = min(draft.beats.count, selected + 1)
        draft.beats.insert(beat, at: selected)
    }

    private func move(_ offset: Int) {
        guard draft.beats.indices.contains(selected + offset) else { return }
        stop()
        draft.beats.swapAt(selected, selected + offset)
        selected += offset
    }

    private func choose(_ action: Action, saved: Bool = false) {
        if dirty {
            pending = action
            pendingSaved = saved
            confirmation = .replace
        } else { load(action, saved: saved) }
    }

    private func load(_ action: Action, saved: Bool) {
        stop()
        original = saved ? action : nil
        draft = action
        baseline = saved || action == .highFive ? action : .blank
        selected = max(0, action.beats.count - 1)
        if sheet?.id != action.sheet {
            sheet = action.sheet.flatMap { PawActionFrames.load($0, owner: member.id) }
        }
        group = sheet == nil ? 0 : 5
    }

    private func close() {
        if dirty { confirmation = .close } else { dismiss() }
    }

    private func save() {
        guard issue == nil else { return }
        var next = Action.load(member.id, from: prefs)
        if let original { next.removeAll { $0 == original } }
        var action = draft
        if !action.usesSheet { action.sheet = nil }
        next.insert(action, at: 0)
        persist(next)
    }

    private func remove() {
        guard let original else { return }
        persist(Action.load(member.id, from: prefs).filter { $0 != original })
    }

    private func persist(_ next: [Action]) {
        do {
            let existing = Action.load(member.id, from: prefs)
            let fresh = existing.contains(where: { $0.sheet == sheet?.id }) ? nil : sheet
            try PawActionFrames.save(next, owner: member.id, new: fresh)
            actions = next
            dismiss()
        } catch { feedback = error.localizedDescription }
    }

    private func copy(_ text: String, message: String) {
        NSPasteboard.general.clearContents()
        feedback = NSPasteboard.general.setString(text, forType: .string) ? message : "复制失败"
    }

    private func paste() {
        do {
            let text = NSPasteboard.general.string(forType: .string) ?? ""
            choose(try Action.parse(text, frameCount: frames.count))
        } catch {
            feedback = error.localizedDescription
        }
    }
}

extension MeadowStageView {
    func customPreview(_ action: PawCustomAction?, nonce: Int) -> Self {
#if PAW_LITE
        return self
#else
        var stage = self
        stage.previewGesture = action.map(PawReaction.Gesture.custom)
        stage.reactionNonce = nonce
        return stage
#endif
    }
}
