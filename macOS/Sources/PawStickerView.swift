import AppKit
import SwiftUI

/// Save the compact recipes for this pet, and regenerate the images with its current outfit.
@MainActor final class PawStickerDraft: ObservableObject {
    enum Shelf: Int, CaseIterable, Identifiable {
        case common, mood, daily, mine

        var id: Int { rawValue }
        var title: String {
            switch self {
            case .common: return PawL10n.tr("常用", "Favorites")
            case .mood: return PawL10n.tr("心情", "Moods")
            case .daily: return PawL10n.tr("日常", "Daily")
            case .mine: return PawL10n.tr("我的", "Mine")
            }
        }
    }

    private let creationsPreference: String
    @Published private(set) var featured = PawStickerCard.featured
    @Published private(set) var creations: [PawStickerCard]
    @Published private(set) var showingMine = false
    @Published private(set) var index = 0
    // Unapplied work belongs to the pet, not to the lifetime of a tab.
    // Only an explicit save writes a recipe to preferences.
    enum InputMode: String, CaseIterable, Identifiable {
        case choose = "选动作", describe = "写描述"
        var id: String { rawValue }
    }

    struct Edit {
        let id = UUID()
        var scene: PawStickerScene
        var caption: String
        var mode: InputMode
        var prompt: String
    }

    @Published var edit: Edit?
    @Published var generator: Task<Void, Never>?

    func beginEditing(_ mode: InputMode = .choose) {
        edit = Edit(scene: editableScene, caption: selected.caption, mode: mode, prompt: selected.prompt)
    }

    func stopGenerating() {
        generator?.cancel()
        generator = nil
    }

    func cancelCurrentAction() {
        if generator != nil { stopGenerating() }
        else { edit = nil }
    }

    private var lastFeatured = 0
    private var lastCreated = 0
    private var lastOnShelf: [Shelf: Int] = [:]

    init(member: RosterMember) {
        creationsPreference = "PawStickerCreations.v1." + member.id
        let stored = prefs.data(forKey: creationsPreference).flatMap { try? JSONDecoder().decode([PawStickerCard].self, from: $0) } ?? []
        creations = stored.filter {
            if case .scene(let scene) = $0.art { return (1...3).contains(scene.beats.count) }
            return false
        }
    }

    var collection: [PawStickerCard] { showingMine ? creations : featured }
    var selected: PawStickerCard { collection[min(index, collection.count - 1)] }
    var page: Int { index / 6 }
    var pageCount: Int { (collection.count + 5) / 6 }
    var visible: ArraySlice<PawStickerCard> { collection.dropFirst(page * 6).prefix(6) }
    var shelves: [Shelf] { Shelf.allCases.filter { $0 != .mine || !creations.isEmpty } }
    var shelf: Shelf { showingMine ? .mine : Shelf(rawValue: page) ?? .common }

    func refreshLanguage() {
        // Preserve captions edited by the user, including an intentionally empty one.
        let edited = Dictionary(uniqueKeysWithValues: featured.filter { $0.caption != $0.original }.map { ($0.id, $0.caption) })
        featured = PawStickerCard.featured.map { item in
            var card = item
            if let caption = edited[item.id] { card.caption = caption }
            return card
        }
    }

    func browse(_ destination: Shelf) {
        guard destination != shelf, shelves.contains(destination) else { return }
        show(mine: destination == .mine)
        if !showingMine, destination != shelf {
            select(lastOnShelf[destination] ?? destination.rawValue * 6)
        }
    }

    func show(mine: Bool) {
        guard mine != showingMine, !mine || !creations.isEmpty else { return }
        if showingMine { lastCreated = index } else { lastFeatured = index }
        showingMine = mine
        select(mine ? lastCreated : lastFeatured)
    }

    func select(_ position: Int) {
        index = min(max(0, position), collection.count - 1)
        if !showingMine { lastOnShelf[shelf] = index }
    }

    func editCaption(_ value: String) {
        let text = String(value.prefix(12))
        if showingMine {
            creations[index].caption = text
            persist()
        } else {
            featured[index].caption = text
        }
    }

    func insert(_ card: PawStickerCard) {
        if !showingMine { lastFeatured = index }
        creations.insert(card, at: 0)
        showingMine = true
        select(0)
        persist()
    }

    // The six hand-drawn classics start a new recipe with the corresponding
    // gesture and colours. Editing the recipe leaves the original art intact.
    var editableScene: PawStickerScene {
        switch selected.art {
        case .scene(let scene): return scene
        case .classic(let item):
            let move: PawStickerScene.Move
            let effect: PawStickerScene.Effect
            let palette: PawStickerScene.Palette
            switch item {
            case .hello: (move, effect, palette) = (.wave, .surprise, .honey)
            case .love: (move, effect, palette) = (.heart, .hearts, .pink)
            case .typing: (move, effect, palette) = (.type, .none, .mint)
            case .cheer: (move, effect, palette) = (.leap, .party, .lemon)
            case .rush: (move, effect, palette) = (.sprint, .speed, .ice)
            case .sleep: (move, effect, palette) = (.sleep, .sleep, .night)
            }
            return PawStickerScene(
                beats: [.init(move: move, mood: .plain)], effect: effect, palette: palette, prop: .none,
                tempo: item == .sleep ? .slow : .regular, left: false)
        }
    }

    func adjust(_ scene: PawStickerScene, caption: String? = nil) {
        guard (1...3).contains(scene.beats.count) else { return }
        let text = String((caption ?? selected.caption).prefix(12))
        if showingMine {
            creations[index].art = .scene(scene)
            creations[index].caption = text
            persist()
        } else {
            let prompt = selected.prompt.isEmpty ? scene.description : selected.prompt
            insert(PawStickerCard(scene: scene, prompt: prompt, caption: text))
        }
    }

    func remove(_ card: PawStickerCard) {
        guard showingMine, let position = creations.firstIndex(where: { $0.id == card.id }) else { return }
        if creations.count == 1 { show(mine: false) }
        creations.remove(at: position)
        if showingMine { select(position < index ? index - 1 : index) }
        persist()
    }

    private func persist() {
        if creations.isEmpty {
            prefs.removeObject(forKey: creationsPreference)
        } else if let data = try? JSONEncoder().encode(creations) {
            prefs.set(data, forKey: creationsPreference)
        }
    }
}

struct PawStickerView: View {
    @ObservedObject var state: AppState
    @PawViewState private var loaded: PawPortraitSource?
    @PawViewState private var loadFailed = false
    @PawViewState private var retry = 0
    @PawViewState private var busy = false

    private struct Request: Equatable {
        let member: RosterMember
        let retry: Int
    }

    var body: some View {
        GeometryReader { viewport in
            studio
                .frame(maxWidth: min(1240, max(920, viewport.size.height * 1.6)), maxHeight: 844)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var studio: some View {
        let member = state.selectedStickerMember
        let record = member.customID.flatMap { state.record(for: $0) }
        let name = record?.name ?? member.builtinPet?.name ?? PawL10n.tr("伙伴", "Pet")
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                PawLookPicker(
                    state: state,
                    selection: Binding(
                        get: { state.selectedStickerMember }, set: { state.stickerMember = $0 }
                    ))
                PawTool(icon: "tshirt", label: PawL10n.tr("给\(name)换装，保留配文", "Dress \(name) without losing the caption"), size: 40) {
                    state.selectTab(.wardrobe)
                }
                .pawGlass(in: Circle())
                NeuSegmentedPicker(
                    items: PawStickerFormat.allCases, selection: $state.stickerFormat,
                    title: { $0.rawValue }, icon: { $0 == .gif ? "play.rectangle" : "photo" },
                    compact: true, floatingGlass: true
                ).frame(width: 164)
            }
            if let loaded, loaded.member == member {
                PawStickerEditor(
                    state: state, source: loaded, name: name,
                    draft: state.stickerDraft(for: member), busy: $busy
                )
                .id(member)
            } else {
                VStack(spacing: 14) {
                    if loadFailed {
                        Text(PawL10n.tr("暂时无法读取\(name)的动作", "Could not load \(name)’s poses")).foregroundStyle(PawTheme.ink)
                        Button(PawL10n.tr("重新加载", "Reload")) { retry += 1 }.buttonStyle(PawSoftButtonStyle())
                    } else {
                        PetAvatarView(member: member, record: record, size: 68)
                        ProgressView(PawL10n.tr("正在读取\(name)的动作…", "Loading \(name)’s poses…"))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .disabled(busy)
        .padding(.horizontal, 22)
        .padding(.top, 70)
        .padding(.bottom, 16)
        .task(id: Request(member: member, retry: retry)) {
            loadFailed = false
            loaded = nil
            let pet: PhotoPet?
            if let record { pet = await PetAvatarCache.shared.previewPet(record) }
            else { pet = nil }
            guard !Task.isCancelled else { return }
            loaded = PawPortraitSource(member: member, custom: pet)
            loadFailed = loaded == nil
        }
    }
}

private struct PawStickerEditor: View {
    @ObservedObject var state: AppState
    let source: PawPortraitSource
    let name: String
    @ObservedObject var draft: PawStickerDraft
    @Binding var busy: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composing: Bool
    @PawViewState private var hoveredCard: String?
    @PawViewState private var notice = ""
    @PawViewState private var error = false
    @PawViewState private var saved: URL?
    @PawViewState private var previewFrames: [CGImage] = []
    @PawViewState private var previewID: String?
    @PawViewState private var loopStart = Date()

    private var selected: PawStickerCard { draft.selected }
    private var format: PawStickerFormat { state.stickerFormat }
    private var playing: Bool { format == .gif && !reduceMotion }
    private var pack: PawStickerPack { PawStickerPack(source: source, look: state.wardrobe(for: source.member)) }
    private var generating: Bool { draft.generator != nil }
    private var writing: Bool { draft.edit?.mode == .describe }

    // A live preview never overwrites a preset or a saved sticker before Apply.
    private var displayed: PawStickerCard {
        var card = selected
        if let edit = draft.edit, !writing {
            card.art = .scene(edit.scene)
            card.caption = edit.caption
        }
        return card
    }

    var body: some View {
        VStack(spacing: 12) {
            GeometryReader { proxy in
                let size = proxy.size
                // The export is 480 square. Keep the preview within its native
                // size plus the five-point inset on either edge.
                let side = max(60, floor(min(490, size.width * 0.44, size.height - 48)))
                HStack(spacing: 16) {
                    VStack(spacing: 10) {
                        preview
                            .frame(width: side - 10, height: side - 10)
                            .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                            .padding(5)
                            .background(NeuInsetSurface(radius: 26, depth: 3))
                            .accessibilityLabel(PawL10n.tr("\(name)的表情预览，\(displayed.caption)", "Sticker preview of \(name), \(displayed.caption)"))
                        captionEditor
                    }
                    .frame(width: side)
                    VStack(spacing: 10) {
                        if let edit = draft.edit {
                            // SwiftUI may query a departing menu after a cancellation.
                            // Its binding must never write over a new session.
                            creationPanel(edit: Binding(
                                get: { draft.edit?.id == edit.id ? draft.edit ?? edit : edit },
                                set: { if draft.edit?.id == edit.id { draft.edit = $0 } }
                            ))
                        } else {
                            shelfBar
                            GeometryReader { area in
                                let count = draft.visible.count
                                let columns = area.size.height > area.size.width || count == 2 || count == 4 ? 2 : 3
                                let rows = max(1, (count + columns - 1) / columns)
                                let width = (area.size.width - CGFloat(columns - 1) * 8) / CGFloat(columns)
                                let height = (area.size.height - CGFloat(rows - 1) * 8) / CGFloat(rows)
                                gallery(size: max(24, floor(min(width, height))), columns: columns)
                                    .frame(width: area.size.width, height: area.size.height)
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LiquidGlassSurface(radius: 24, elevation: 8))
                }
                .frame(width: size.width, height: size.height)
            }
            actions
        }
        .onChange(of: format) { _, _ in resetNotice() }
        .onDisappear { draft.stopGenerating() }
        .onChange(of: draft.edit?.id) { _, current in
            if current == nil {
                composing = false
                if error { resetNotice() }
            }
        }
        .task(id: PreviewKey(card: displayed, animated: playing, look: pack.look)) {
            let card = displayed
            let snapshot = pack
            do {
                if previewID == card.id { try await Task.sleep(for: .milliseconds(110)) }
                let frames = try await snapshot.render(card, animated: playing)
                try Task.checkCancellation()
                previewFrames = frames
                previewID = card.id
                loopStart = Date()
            } catch is CancellationError {} catch { report(error) }
        }
    }

    private var shelfBar: some View {
        HStack(spacing: 10) {
            NeuSegmentedPicker(
                items: draft.shelves,
                selection: Binding(
                    get: { draft.shelf },
                    set: { draft.browse($0); resetNotice() }
                ),
                title: { $0.title },
                compact: true
            )
            Button {
                edit(writing: false)
            } label: {
                Label(PawL10n.tr("自定义", "Customize"), systemImage: "wand.and.stars")
            }
            .buttonStyle(PawSoftButtonStyle(compact: true))
            .fixedSize()
            .help(PawL10n.tr("选动作、表情和背景，也可以用文字描述", "Choose moves, moods and a background or describe your sticker"))
            if draft.showingMine {
                Menu {
                    Button(PawL10n.tr("用这句描述再做一张", "Make another with this description")) {
                        edit(writing: true)
                    }
                    Divider()
                    Button(PawL10n.tr("删除这张创作", "Delete this sticker"), role: .destructive) {
                        draft.remove(selected)
                        resetNotice()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(PawTheme.ink)
                        .frame(width: 32, height: 32)
                }
                .menuStyle(.button).buttonStyle(PawToolStyle()).menuIndicator(.hidden)
                .pawHint(PawL10n.tr("管理创作", "Manage stickers"))
            }
        }
    }

    private func edit(writing: Bool) {
        draft.beginEditing(writing ? .describe : .choose)
        resetNotice()
    }

    private func cancelEditing() {
        draft.cancelCurrentAction()
        composing = false
        resetNotice()
    }

    @ViewBuilder private func creationPanel(edit: Binding<PawStickerDraft.Edit>) -> some View {
        let scene = edit.scene
        HStack(spacing: 10) {
            NeuSegmentedPicker(
                items: PawStickerDraft.InputMode.allCases, selection: edit.mode,
                title: { $0 == .choose ? PawL10n.tr("选动作", "Choose") : PawL10n.tr("写描述", "Describe") }, icon: { $0 == .choose ? "slider.horizontal.3" : "pencil" },
                compact: true
            )
            .onChange(of: edit.wrappedValue.mode) { _, _ in resetNotice() }
            .disabled(generating)
            PawTool(icon: "xmark", label: generating ? PawL10n.tr("取消生成", "Stop") : PawL10n.tr("取消编辑", "Cancel"), size: 32) {
                cancelEditing()
            }
            .accessibilityHint("Esc")
        }
        if writing {
            promptBar(edit.prompt)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(PawStickerCard.ideas.indices, id: \.self) { i in
                        let idea = PawStickerCard.ideas[i].0
                        Button {
                            edit.prompt.wrappedValue = idea
                            resetNotice()
                            composing = true
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "lightbulb").foregroundStyle(PawTheme.gold)
                                Text(idea).lineLimit(1).foregroundStyle(PawTheme.ink)
                                Spacer(minLength: 0)
                                Image(systemName: "arrow.up.left").foregroundStyle(PawTheme.muted)
                            }
                            .font(.system(size: 12.5, weight: .medium))
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                        }
                        .buttonStyle(PawToolStyle())
                        .pawHint(PawL10n.tr("使用灵感「\(idea)」", "Use “\(idea)”"))
                    }
                }
            }
            .disabled(generating)
        } else {
            GeometryReader { bounds in
                let spacing = min(22, max(8, (bounds.size.height - 340) / 10))
                ScrollView {
                    PawStickerAdjustment(scene: scene, spacing: spacing)
                        .padding(.horizontal, spacing - 4)
                        .frame(minHeight: bounds.size.height > 430 ? bounds.size.height - 12 : nil)
                        .padding(.vertical, 6)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func promptBar(_ prompt: Binding<String>) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "sparkles").foregroundStyle(PawTheme.accent)
            TextField(
                PawL10n.tr("选下方灵感，或描述动作和表情", "Pick an idea or describe a move and mood"),
                text: Binding(
                    get: { prompt.wrappedValue },
                    set: {
                        prompt.wrappedValue = String($0.prefix(160))
                        resetNotice()
                    }
                )
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(PawTheme.ink)
            .focused($composing)
            .accessibilityLabel(PawL10n.tr("描述动作和表情", "Describe a move and mood"))
            .onAppear { composing = true }
            .onSubmit { if state.houseWindow?.isComposing != true { generate() } }
            .disabled(generating)
            if !prompt.wrappedValue.isEmpty && !generating {
                PawTool(icon: "xmark.circle.fill", label: PawL10n.tr("清空描述", "Clear description"), size: 30) {
                    prompt.wrappedValue = ""
                    resetNotice()
                    composing = true
                }
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 40)
        .background(NeuInsetSurface(radius: 13, depth: 2))
        .overlay(
            RoundedRectangle(cornerRadius: 13).strokeBorder(PawTheme.accent.opacity(composing ? 0.75 : 0.25), lineWidth: 1.3)
                .allowsHitTesting(false)
        )
        .help(PawL10n.tr("可组合 1–3 个动作，加上情绪、背景和配文，例如「先挥爪，再害羞地飞吻，粉色背景，配文『想你』」", "Combine up to three moves with a mood, background and caption. Try “Wave, then a shy kiss, pink background, caption ‘Miss you’”."))
    }

    private func generate() {
        guard !generating, let edit = draft.edit else { return }
        let text = edit.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            composing = true
            report(PetFailure(PawL10n.tr("选一句灵感，或写下动作和表情。", "Pick an idea or describe a move and mood.")))
            return
        }
        composing = false
        resetNotice()
        draft.generator = Task {
            defer { if !Task.isCancelled { draft.generator = nil } }
            do {
                let result = try await PawStickerComposer.compose(text)
                try Task.checkCancellation()
                guard draft.edit?.id == edit.id else { return }
                draft.edit = nil
                draft.insert(result)
                notice = PawL10n.tr("已生成 · ", "Created · ") + result.title
                PawHaptics.press()
            } catch is CancellationError {} catch { if !Task.isCancelled { report(error) } }
        }
    }

    private var pageBar: some View {
        HStack(spacing: 4) {
            pageArrow(-1)
            Text("\(draft.page + 1) / \(draft.pageCount)")
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(PawTheme.ink)
            pageArrow(1)
        }
        .padding(3)
        .pawGlass(in: Capsule())
    }

    private func pageArrow(_ delta: Int) -> some View {
        PawTool(icon: delta == 1 ? "chevron.right" : "chevron.left", label: delta == 1 ? PawL10n.tr("下一页表情", "Next page") : PawL10n.tr("上一页表情", "Previous page"), size: 32) {
            resetNotice()
            let page = (draft.page + delta + draft.pageCount) % draft.pageCount
            draft.select(page * 6)
        }
    }

    @ViewBuilder private func gallery(size: CGFloat, columns: Int) -> some View {
        if draft.showingMine, draft.visible.count == 1, case .scene(let scene) = selected.art {
            HStack(spacing: 15) {
                poses(size: min(155, size * 1.42), columns: 1).fixedSize()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(scene.beats.indices, id: \.self) { i in
                        let beat = scene.beats[i]
                        HStack(spacing: 6) {
                            Text("\(i+1)")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(PawTheme.accent)
                                .frame(width: 20, height: 20)
                                .background(Circle().fill(PawTheme.accentSoft))
                            Text(PawStickerScene.label(beat.move.rawValue))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(PawTheme.ink)
                            Text(PawStickerScene.label(beat.mood.rawValue))
                                .foregroundStyle(PawTheme.muted)
                        }
                    }
                    Text(
                        [
                            PawStickerScene.label(scene.palette.rawValue), scene.effect == .none ? nil : PawStickerScene.label(scene.effect.rawValue),
                            scene.prop == .none ? nil : PawStickerScene.label(scene.prop.rawValue),
                        ].compactMap { $0 }.joined(separator: " · ")
                    )
                    .foregroundStyle(PawTheme.muted).lineLimit(2)
                }
                .font(.system(size: 12, weight: .medium))
            }.frame(maxWidth: .infinity)
        } else {
            poses(size: size, columns: columns)
        }
    }

    private func poses(size: CGFloat, columns: Int) -> some View {
        let items = draft.visible
        let grid = Array(repeating: GridItem(.fixed(size), spacing: 8), count: min(columns, items.count))
        return LazyVGrid(columns: grid, spacing: 8) {
            ForEach(Array(items), id: \.id) { card in
                Button {
                    choose(card)
                } label: {
                    PawStickerTile(card: card, pack: pack)
                        .frame(width: size - 8, height: size - 8)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(4)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(selected.id == card.id ? PawTheme.accent : Color.clear, lineWidth: 2.5))
                }
                .buttonStyle(.plain)
                .help(card.prompt.isEmpty ? card.original : card.prompt)
                .accessibilityLabel(card.caption.isEmpty ? card.title : card.caption)
                .accessibilityAddTraits(selected.id == card.id ? .isSelected : [])
                .accessibilityAction(named: Text(PawL10n.tr("复制 \(format.rawValue)", "Copy \(format.rawValue)"))) { choose(card, copy: true) }
                .overlay(alignment: .topTrailing) {
                    if hoveredCard == card.id {
                        PawTool(icon: "doc.on.doc", label: PawL10n.tr("直接复制这张 \(format.rawValue) 表情", "Copy this \(format.rawValue) sticker"), size: 30) {
                            choose(card, copy: true)
                        }
                        .pawGlass(in: Circle())
                        .padding(9)
                    }
                }
                .onHover { inside in
                    if inside { hoveredCard = card.id }
                    else if hoveredCard == card.id { hoveredCard = nil }
                }
            }
        }
        .disabled(generating)
    }

    private func choose(_ card: PawStickerCard, copy: Bool = false) {
        guard let position = draft.visible.firstIndex(where: { $0.id == card.id }) else { return }
        draft.select(position)
        resetNotice()
        if copy { export(.copy) }
    }

    private func setCaption(_ value: String) {
        if draft.edit != nil {
            draft.edit?.caption = String(value.prefix(12))
        } else {
            draft.editCaption(value)
        }
        resetNotice()
    }

    private var captionEditor: some View {
        HStack(spacing: 6) {
            Menu {
                Button(PawL10n.tr("恢复默认配文", "Restore original caption")) { setCaption(selected.original) }
                    .disabled(displayed.caption == selected.original)
                Button(PawL10n.tr("去掉配文", "Remove caption")) { setCaption("") }.disabled(displayed.caption.isEmpty)
                Divider()
                ForEach(PawL10n.isEnglish ? ["Got it!", "Thank you", "Yay!", "Well done", "Hugs", "Miss you", "Good night", "Go for it!"]
                        : ["收到！", "谢谢你", "好耶！", "辛苦啦", "抱抱", "想你了", "晚安啦", "加油呀"], id: \.self) { text in
                    Button(text) { setCaption(text) }
                }
            } label: {
                Image(systemName: "text.bubble")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .pawHint(PawL10n.tr("选择常用配文", "Choose a caption"))
            let session = draft.edit?.id
            let card = displayed
            TextField(PawL10n.tr("添加配文", "Add a caption"), text: Binding(
                get: { card.caption },
                set: {
                    guard draft.edit?.id == session, draft.selected.id == card.id else { return }
                    setCaption($0)
                }
            ))
                .textFieldStyle(.plain)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(PawTheme.ink)
                .accessibilityLabel(PawL10n.tr("表情配文", "Sticker caption"))
            Text("\(displayed.caption.count)/12")
                .font(.system(size: 10.5).monospacedDigit()).foregroundStyle(PawTheme.muted)
            let blank = displayed.caption.isEmpty
            PawTool(icon: blank ? "arrow.counterclockwise" : "xmark.circle",
                    label: blank ? PawL10n.tr("恢复默认配文", "Restore original caption") : PawL10n.tr("去掉配文", "Remove caption"), size: 30) {
                setCaption(displayed.caption.isEmpty ? selected.original : "")
            }
            .disabled(blank && selected.original.isEmpty)
        }
        .padding(.leading, 12)
        .padding(.trailing, 5)
        .frame(height: 38)
        .background(NeuInsetSurface(radius: 12, depth: 2))
        .disabled(generating || (draft.edit != nil && writing))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if busy || generating { ProgressView().controlSize(.small) }
            Text(notice.isEmpty ? statusLine : notice)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(error ? PawTheme.danger : PawTheme.muted)
                .lineLimit(2)
                .help(notice.isEmpty ? statusLine : notice)
            if let saved {
                Button(PawL10n.tr("查看文件", "Show file")) { NSWorkspace.shared.activateFileViewerSelecting([saved]) }
                    .buttonStyle(.link).fixedSize()
            }
            Spacer(minLength: 0)
            if let edit = draft.edit {
                if writing {
                    Button(generating ? PawL10n.tr("取消生成", "Stop") : PawL10n.tr("生成", "Create")) {
                        if generating {
                            cancelEditing()
                        } else {
                            generate()
                        }
                    }
                    .buttonStyle(PawPrimaryButtonStyle())
                    .fixedSize()
                } else {
                    Button(draft.showingMine ? PawL10n.tr("应用", "Apply") : PawL10n.tr("存到我的", "Save to Mine")) {
                        let message = draft.showingMine ? PawL10n.tr("已更新", "Updated") : PawL10n.tr("已存到「我的」", "Saved to Mine")
                        draft.adjust(edit.scene, caption: edit.caption)
                        draft.edit = nil
                        resetNotice()
                        notice = message + " · " + edit.scene.description
                        PawHaptics.press()
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(PawPrimaryButtonStyle())
                    .fixedSize()
                }
            } else {
                if draft.showingMine && draft.pageCount > 1 { pageBar }
                HStack(spacing: 2) {
                    PawTool(icon: "square.and.arrow.down", label: PawL10n.tr("保存这张 \(format.rawValue) 表情", "Save this \(format.rawValue) sticker"), size: 34) {
                        export(.one)
                    }
                    if draft.visible.count > 1 {
                        PawTool(icon: "square.stack", label: PawL10n.tr("保存本页 \(draft.visible.count) 张 \(format.rawValue) 表情", "Save all \(draft.visible.count) \(format.rawValue) stickers on this page"), size: 34) {
                            export(.set)
                        }
                    }
                }
                .padding(3)
                .pawGlass(in: Capsule())
                Button {
                    export(.copy)
                } label: {
                    Label(PawL10n.tr("复制 \(format.rawValue)", "Copy \(format.rawValue)"), systemImage: "doc.on.doc")
                }
                .buttonStyle(PawPrimaryButtonStyle())
                .fixedSize()
                .help(format == .gif ? PawL10n.tr("复制完整的 GIF 文件，可粘贴到微信", "Copy the animated GIF file to paste into a chat") : PawL10n.tr("复制 JPG 图片", "Copy JPG image"))
            }
        }
        .frame(height: 40)
    }

    private var statusLine: String {
        if generating { return PawL10n.tr("正在编排动作和表情…", "Putting the moves together…") }
        if draft.edit != nil, writing { return PawL10n.tr("可组合 1–3 个动作，指定背景和配文", "Combine 1–3 moves with a background and caption") }
        return displayed.prompt.isEmpty && draft.edit == nil ? PawL10n.tr("480 × 480 像素 · 本机生成", "480 × 480 px · On-device") : displayed.title
    }

    @ViewBuilder private var preview: some View {
        if previewID == selected.id, let first = previewFrames.first {
            if playing, previewFrames.count > 1 {
                let images = previewFrames
                let period = displayed.delay
                TimelineView(.periodic(from: loopStart, by: period)) { tick in
                    let index = Int(max(0, tick.date.timeIntervalSince(loopStart)) / period + 0.001) % images.count
                    Image(decorative: images[index], scale: 1).resizable().interpolation(.high).scaledToFit()
                }
            } else {
                Image(decorative: first, scale: 1).resizable().interpolation(.high).scaledToFit()
            }
        } else if error {
            PawTheme.well.overlay { Image(systemName: "exclamationmark.triangle").foregroundStyle(PawTheme.danger) }
        } else {
            PawTheme.well.overlay { ProgressView().controlSize(.small) }
        }
    }

    private enum Destination { case copy, one, set }

    private func resetNotice() {
        notice = ""
        saved = nil
        error = false
    }
    private func report(_ problem: Error) {
        saved = nil
        error = true
        notice = problem.localizedDescription
    }

    private func export(_ target: Destination) {
        guard !busy, !generating else { return }
        let snapshot = pack
        let format = format
        let card = selected
        let page = Array(draft.visible)
        var url: URL?
        if target == .one {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [format.type]
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = "爪爪-\(card.fileTitle).\(format.suffix)"
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        } else if target == .set {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.message = PawL10n.tr("在所选位置新建文件夹，保存本页 \(page.count) 张 \(format.rawValue) 表情。", "Create a folder here for all \(page.count) \(format.rawValue) stickers on this page.")
            panel.prompt = PawL10n.tr("保存本页", "Save page")
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        }
        resetNotice()
        busy = true
        notice = PawL10n.tr("正在生成…", "Creating…")
        Task {
            defer { busy = false }
            do {
                if let url {
                    saved = try await snapshot.write(card, format: format, destination: url, group: target == .set ? page : nil)
                    notice = target == .set ? PawL10n.tr("已保存 \(page.count) 张 \(format.rawValue)", "Saved \(page.count) \(format.rawValue) files") : PawL10n.tr("已保存 \(format.rawValue)", "Saved \(format.rawValue)")
                } else {
                    let data = try await snapshot.data(card, format: format)
                    saved = try PawStickerClipboard.copy(data, format: format, title: card.fileTitle)
                    notice = format == .gif ? PawL10n.tr("已复制 GIF 文件 · 到微信按 ⌘V", "GIF copied · Press ⌘V to paste") : PawL10n.tr("已复制 JPG", "JPG copied")
                }
                PawHaptics.press()
            } catch { report(error) }
        }
    }
}

private struct PreviewKey: Equatable {
    let card: PawStickerCard
    let animated: Bool
    let look: PetWardrobe
}

private struct PawStickerTile: View {
    let card: PawStickerCard
    let pack: PawStickerPack
    @PawViewState private var image: CGImage?
    @PawViewState private var failure = ""
    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
            } else if !failure.isEmpty {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(PawTheme.danger).help(failure)
            } else {
                PawTheme.well.overlay { ProgressView().controlSize(.small) }
            }
        }
        .task(id: PreviewKey(card: card, animated: false, look: pack.look)) {
            do {
                if image != nil { try await Task.sleep(for: .milliseconds(100)) }
                let first = try await pack.render(card, animated: false).first
                try Task.checkCancellation()
                image = first
                failure = ""
            } catch is CancellationError {} catch { failure = error.localizedDescription }
        }
    }
}

extension PawStickerPack {
    fileprivate func render(_ item: PawStickerCard, animated: Bool) async throws -> [CGImage] {
        try frames(for: item, animated: animated)
    }
    fileprivate func data(_ item: PawStickerCard, format: PawStickerFormat) async throws -> Data {
        try encoded(item, format: format)
    }
    fileprivate func write(_ item: PawStickerCard, format: PawStickerFormat, destination: URL, group: [PawStickerCard]?)
        async throws -> URL
    {
        if let group { return try saveSet(in: destination, format: format, cards: group) }
        try encoded(item, format: format).write(to: destination, options: .atomic)
        return destination
    }
}

extension PawStickerScene.Tempo: Identifiable {
    var id: String { rawValue }
}

private struct PawStickerAdjustment: View {
    @Binding var scene: PawStickerScene
    let spacing: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            HStack {
                Text(PawL10n.tr("动作顺序", "Sequence")).font(.headline)
                Spacer()
                Text("\(scene.beats.count)/3")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(PawTheme.muted)
                PawTool(icon: "plus.circle", label: PawL10n.tr("添加动作", "Add move"), size: 30) {
                    guard scene.beats.count < 3 else { return }
                    scene.beats.append(.init(move: .wave, mood: .joy))
                }
                .disabled(scene.beats.count >= 3)
            }
            ForEach(scene.beats.indices, id: \.self) { i in
                HStack(spacing: 8) {
                    Text("\(i+1)").font(.body.monospacedDigit()).foregroundStyle(PawTheme.muted)
                        .frame(width: 20)
                    option(PawL10n.tr("第 \(i+1) 个动作", "Move \(i+1)"), icon: "figure.run", selection: binding(i, \.move))
                    option(PawL10n.tr("第 \(i+1) 个表情", "Mood \(i+1)"), icon: "face.smiling", selection: binding(i, \.mood))
                    PawTool(icon: "minus.circle", label: PawL10n.tr("移除第 \(i+1) 个动作", "Remove move \(i+1)"), size: 30) {
                        guard scene.beats.count > 1, scene.beats.indices.contains(i) else { return }
                        scene.beats.remove(at: i)
                    }
                    .disabled(scene.beats.count == 1)
                }
            }
            NeuGrooveDivider()
            palette
            HStack {
                option(PawL10n.tr("特效", "Effect"), icon: "sparkles", selection: $scene.effect)
                option(PawL10n.tr("道具", "Prop"), icon: "gift", selection: $scene.prop)
            }
            HStack(spacing: 10) {
                Image(systemName: "speedometer").frame(width: 22).pawHint(PawL10n.tr("动画速度", "Speed"))
                NeuSegmentedPicker(items: PawStickerScene.Tempo.allCases, selection: $scene.tempo,
                                   title: { PawStickerScene.label($0.rawValue) }, compact: true)
                PawTool(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                        label: PawL10n.tr("左右翻转", "Flip horizontally"), size: 32, selected: scene.left) {
                    scene.left.toggle()
                }
            }
        }
        .foregroundStyle(PawTheme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func option<Value: RawRepresentable & Hashable & CaseIterable>(
        _ title: String, icon: String, selection: Binding<Value>
    ) -> some View where Value.RawValue == String {
        Menu {
            Picker(title, selection: selection) {
                ForEach(Array(Value.allCases), id: \.self) { choice in
                    Text(PawStickerScene.label(choice.rawValue)).tag(choice)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).foregroundStyle(PawTheme.muted).frame(width: 16)
                Text(selection.wrappedValue.rawValue == "无" ? PawL10n.tr("无\(title)", "No \(title.lowercased())") : PawStickerScene.label(selection.wrappedValue.rawValue))
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 2)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(PawTheme.muted)
            }
            .foregroundStyle(PawTheme.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 30 + (spacing - 8) * 0.7)
            .background(NeuInsetSurface(radius: 24, depth: 1.6))
        }
        .menuStyle(.button).buttonStyle(PawToolStyle()).menuIndicator(.hidden)
        .pawHint("\(title) · \(PawStickerScene.label(selection.wrappedValue.rawValue))")
    }

    private var palette: some View {
        HStack(spacing: 3) {
            Image(systemName: "paintpalette").foregroundStyle(PawTheme.muted)
                .frame(width: 22).pawHint(PawL10n.tr("背景色", "Background"))
            ForEach(PawStickerScene.Palette.allCases, id: \.self) { shade in
                let (top, bottom, _) = shade.inks
                let current = scene.palette == shade
                Button {
                    scene.palette = shade
                } label: {
                    Circle()
                        .fill(LinearGradient(
                            colors: [Color(cgColor: PawSticker.color(top)), Color(cgColor: PawSticker.color(bottom))],
                            startPoint: .top, endPoint: .bottom))
                        .overlay(Circle().strokeBorder(current ? PawTheme.ink : PawTheme.border, lineWidth: current ? 1.8 : 0.7))
                        .overlay {
                            if current {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(shade == .night || shade == .dark ? Color.white : Color.black)
                            }
                        }
                        .frame(width: 25, height: 25)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(PawToolStyle())
                .accessibilityAddTraits(current ? .isSelected : [])
                .pawHint(PawL10n.tr("\(shade.rawValue)背景", "\(PawStickerScene.label(shade.rawValue)) background"))
            }
        }
    }

    // A closing picker can ask for one last value after its step is removed.
    private func binding<T>(_ i: Int, _ field: WritableKeyPath<PawStickerScene.Beat, T>) -> Binding<T> {
        Binding(
            get: { scene.beats[min(i, scene.beats.count - 1)][keyPath: field] },
            set: { value in
                if scene.beats.indices.contains(i) { scene.beats[i][keyPath: field] = value }
            })
    }
}
