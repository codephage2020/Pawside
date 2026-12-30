import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Scale the portraits with the window, keeping room for the same controls at 840 pt.
private struct CompanionLayout {
    let width: CGFloat
    let gap: CGFloat
    let scale: CGFloat
    let residentColumns: Int
    let personalColumns: Int

    init(size: CGSize, residents: Int, personal: Int) {
        width = max(352, size.width - 44)
        gap = min(18, max(10, (size.width - 840) / 75 + 10))
        residentColumns = max(1, min(residents, Int((width + gap) / (144 + gap))))
        // The photo drop target shares the last row with personal companions.
        personalColumns = max(1, min(personal + 1, Int((width + gap) / (352 + gap))))
        let extraRows = max(0, personal - 1) / personalColumns
        let separateTile = personal > 0 && personal.isMultiple(of: personalColumns)
        let reserved = CGFloat(extraRows) * (146 + gap) + (separateTile ? 94 + gap : 0)
        scale = min(1, max(0, (size.height - 550 - reserved) / (400 + 108 * CGFloat(extraRows))))
    }

    var spacing: CGFloat { 12 + scale * 14 }
    var cellWidth: CGFloat { (width + gap) / CGFloat(residentColumns) - gap }
    var personalWidth: CGFloat { (width + gap) / CGFloat(personalColumns) - gap }
    var personalHeight: CGFloat { 146 + scale * 108 }
    var toolSize: CGFloat { 32 + scale * 7 }
}

/// Personal companions and bundled characters share the same roster controls.
struct PawPetsView: View {
    @ObservedObject var state: AppState
    @PawViewState private var isDropping = false
    @PawViewState private var receivingPhotos = false
    @PawViewState private var dropFailed = false
    @PawViewState private var detailTab: PetDetailTab = .showcase

    var body: some View {
        let requestedTab = detailTab
        GeometryReader { bounds in
            petList(size: bounds.size)
                .sheet(item: $state.inspectedMember, onDismiss: { detailTab = .showcase }) { member in
                    PetDetailSheet(state: state, member: member, initialTab: requestedTab,
                                   sheetHeight: min(610, max(500, bounds.size.height - 32)))
                }
        }
    }

    private func petList(size: CGSize) -> some View {
        let mine = state.customRecords
        let residents = Pet.allCases.map { RosterMember.builtin($0) }
        let layout = CompanionLayout(size: size, residents: residents.count, personal: mine.count)
        let columns = Array(repeating: GridItem(.flexible(), spacing: layout.gap), count: layout.residentColumns)
        return ScrollView {
            VStack(alignment: .leading, spacing: layout.spacing) {
                HStack(spacing: 8) {
                    Text("我的毛孩子")
                        .font(.system(size: 19 + 2 * layout.scale, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if state.desktopHidden {
                        Button("显示桌宠") { state.onToggleHidden?() }
                            .buttonStyle(PawSoftButtonStyle(compact: true))
                    }
                }
                .foregroundStyle(PawTheme.ink)

                personalGrid(mine, layout: layout)
                Text("内置示例")
                    .font(.system(size: 17 + 2 * layout.scale, weight: .bold))
                    .foregroundStyle(PawTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: columns, spacing: layout.gap) {
                    ForEach(residents) { member in
                        residentCard(member, layout: layout)
                    }
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 70)
            .padding(.bottom, 18)
        }
    }

    private func inspect(_ member: RosterMember, tab: PetDetailTab = .showcase) {
        detailTab = tab
        state.inspectedMember = member
    }

    @ViewBuilder private func detailMenu(_ member: RosterMember) -> some View {
        ForEach(PetDetailTab.available(for: member)) { tab in
            Button { inspect(member, tab: tab) } label: {
                Label(tab.title, systemImage: tab.icon)
            }
        }
    }

    private func profileTitle(_ name: String, subtitle: String, size: CGFloat) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Text(name).font(.system(size: size, weight: .bold))
                    .foregroundStyle(PawTheme.ink).truncationMode(.middle)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PawTheme.muted)
            }
            Text(subtitle).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
        }
        .lineLimit(1)
    }

    private func residentCard(_ member: RosterMember, layout: CompanionLayout) -> some View {
        let record = member.customID.flatMap { state.record(for: $0) }
        let name = record?.name ?? member.builtinPet?.name ?? "伙伴"
        let subtitle = record?.speciesTitle ?? member.builtinPet?.breed ?? ""
        let scale = layout.scale
        let size = min(layout.cellWidth - 24, 174 + scale * 155)
        let active = state.isInRoster(member)
        return VStack(spacing: 10 + 9 * scale) {
            Button { inspect(member) } label: {
                VStack(spacing: 6 + 6 * scale) {
                    PetPortraitImage(member: member, record: record)
                        .frame(width: size, height: size)
                        .shadow(color: PawTheme.glassShade, radius: 7, y: 5)
                    profileTitle(name, subtitle: subtitle, size: 16 + scale * 3)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pawHint("打开\(name)的档案 · \(subtitle)")
            .contextMenu { detailMenu(member) }
            quickActions(member, name: name, layout: layout, personal: false)
        }
        .padding(.horizontal, 6)
        .padding(.top, 15 + 20 * scale)
        .padding(.bottom, 14 + 14 * scale)
        .background(portraitSurface(active: active))
        .overlay(alignment: .topTrailing) {
            teamButton(member, name: name).padding(7)
        }
        .overlay(alignment: .topLeading) {
            if state.voices?.recording(state.voicePet(for: member)) != nil {
                PawTool(icon: "waveform", label: "查看\(name)的专属叫声", size: 30,
                        selected: true, tint: PawTheme.mint) { inspect(member, tab: .voice) }
                    .padding(8)
            }
        }
    }

    private func portraitSurface(active: Bool) -> some View {
        LiquidGlassSurface(radius: 24, tint: active ? PawTheme.mintSoft.opacity(0.4) : nil, elevation: 8)
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(active ? PawTheme.mint.opacity(0.54) : Color.clear, lineWidth: 1.25))
            .allowsHitTesting(false)
    }

    @ViewBuilder private func teamButton(_ member: RosterMember, name: String) -> some View {
        let joined = state.isInRoster(member)
        if joined && !state.hasSquad && state.desktopHidden {
            PawTool(icon: "eye.slash", label: "显示\(name)", size: 36) { state.onToggleHidden?() }
        } else if joined && !state.hasSquad {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(PawTheme.mint)
                .frame(width: 34, height: 34)
                .accessibilityAddTraits(.isSelected)
                .pawHint("\(name)正在单独出场")
        } else {
            PawTool(icon: joined ? "person.badge.minus" : "person.badge.plus",
                    label: joined ? "将\(name)移出小队" : "将\(name)加入小队",
                    size: 36, selected: joined, tint: PawTheme.mint) {
                PawHaptics.tick()
                state.toggleSquadMember(member)
            }
        }
    }

    private func quickActions(_ member: RosterMember, name: String, layout: CompanionLayout, personal: Bool) -> some View {
        let solo = state.roster.members == [member]
        let size = layout.toolSize
        let dressed = !state.wardrobe(for: member).isEmpty
        return HStack(spacing: 2) {
            if solo {
                PawTool(icon: state.desktopHidden ? "eye" : "house.fill",
                        label: state.desktopHidden ? "显示\(name)" : "在草坪和\(name)玩", size: size,
                        selected: !state.desktopHidden, tint: PawTheme.mint) {
                    if state.desktopHidden { state.onToggleHidden?() }
                    else { state.selectTab(.home) }
                }
            } else {
                PawTool(icon: "desktopcomputer", label: "只让\(name)出场", size: size) {
                    state.shiftTo(member)
                }
            }
            PawTool(icon: dressed ? "tshirt.fill" : "tshirt",
                    label: dressed ? "给\(name)换装 · 已换装" : "给\(name)换装", size: size,
                    selected: dressed) { state.openWardrobe(for: member) }
            PawTool(icon: "face.smiling", label: "用\(name)做表情包", size: size) { state.openStickers(for: member) }
            if personal {
                NeuGrooveDivider(vertical: true).frame(height: 17).padding(.horizontal, 3)
                PawTool(icon: "waveform", label: "查看\(name)的叫声", size: size,
                        selected: state.voices?.recording(state.voicePet(for: member)) != nil,
                        tint: PawTheme.mint) { inspect(member, tab: .voice) }
                PawTool(icon: "square.grid.3x3", label: "查看\(name)的 48 帧图鉴", size: size) {
                    inspect(member, tab: .frames)
                }
            }
        }
        .padding(3)
        .pawGlass(in: Capsule())
    }

    private func personalGrid(_ records: [PetRecord], layout: CompanionLayout) -> some View {
        let columns = layout.personalColumns
        return LazyVStack(spacing: layout.gap) {
            ForEach(0...records.count / columns, id: \.self) { row in
                let start = row * columns
                let end = min(start + columns, records.count)
                HStack(spacing: layout.gap) {
                    ForEach(records[start..<end], id: \.id) { record in
                        personalCard(record, layout: layout)
                            .frame(width: layout.personalWidth)
                    }
                    if end - start < columns {
                        createPetTile(height: start == end ? 94 : layout.personalHeight)
                    }
                }
            }
        }
    }

    private func personalCard(_ record: PetRecord, layout: CompanionLayout) -> some View {
        let member = RosterMember.custom(id: record.id)
        let size = max(0, min(layout.personalHeight - 22, layout.personalWidth - 5 * layout.toolSize - 78))
        let subtitle = state.loadingIDs.contains(record.id) ? "正在载入动作…" : record.speciesTitle
        return HStack(spacing: 12 + 12 * layout.scale) {
            Button { inspect(member) } label: {
                PetPortraitImage(member: member, record: record)
                    .frame(width: size, height: size)
                    .shadow(color: PawTheme.glassShade, radius: 6, y: 3)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityHidden(true)
            .help("打开\(record.name)的档案")
            .contextMenu { detailMenu(member) }
            VStack(spacing: 12 + 8 * layout.scale) {
                Button { inspect(member) } label: {
                    profileTitle(record.name, subtitle: subtitle, size: 18 + layout.scale * 4)
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pawHint("打开\(record.name)的档案 · \(subtitle)")
                .contextMenu { detailMenu(member) }
                quickActions(member, name: record.name, layout: layout, personal: true)
            }
            .frame(width: 5 * layout.toolSize + 24)
        }
        .frame(maxWidth: .infinity)
        .frame(height: layout.personalHeight)
        .background(portraitSurface(active: state.isInRoster(member)))
        .overlay(alignment: .topTrailing) { teamButton(member, name: record.name).padding(7) }
    }

    private func createPetTile(height: CGFloat) -> some View {
        let title = state.maker.job == nil ? "用自家宠物的照片制作桌宠" : "查看制作进度"
        return Button { state.chooseCreatorPhotos() } label: {
            HStack(spacing: 16) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(PawTheme.accent)
                    .frame(width: 52, height: 52)
                    .pawGlass(in: Circle(), interactive: true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(receivingPhotos ? "正在读取…" : title)
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(PawTheme.ink)
                    Text(state.maker.job == nil ? "选择或拖入同一只猫狗的 1–\(PhotoSource.photoCount.upperBound) 张照片" : "继续当前任务或取消制作")
                        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(PawTheme.muted)
            }
            .padding(.horizontal, 24).frame(maxWidth: .infinity).frame(height: height)
            .background(LiquidGlassSurface(radius: 24, tint: isDropping ? PawTheme.accentSoft : nil))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(PawTheme.accent.opacity(isDropping ? 0.9 : 0.36),
                              style: StrokeStyle(lineWidth: isDropping ? 2 : 1, dash: [6, 5])))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(receivingPhotos)
        .alert("照片读取失败", isPresented: $dropFailed) {
            Button("选择照片…") { state.chooseCreatorPhotos() }
            Button("取消", role: .cancel) {}
        } message: { Text(PhotoSource.selectionHint) }
        .onDrop(of: [.fileURL], isTargeted: $isDropping, perform: handleDroppedProviders)
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !receivingPhotos else { return false }
        let accepted = PawPhotoDrop.read(providers) { urls in
            receivingPhotos = false
            guard !state.showMaker else { return }
            if urls.isEmpty { dropFailed = true }
            else { state.openCreator(urls: urls) }
        }
        receivingPhotos = accepted
        return accepted
    }
}

// MARK: - Pet details
enum PetDetailTab: Int, CaseIterable, Identifiable {
    case showcase, voice, frames, portable
    var id: Int { rawValue }
    static func available(for member: RosterMember) -> [Self] {
        member.isCustom ? allCases : [.showcase, .voice, .portable]
    }
    var icon: String {
        switch self {
        case .showcase: return "figure.walk"
        case .voice: return "waveform"
        case .frames: return "square.grid.3x3"
        case .portable: return "globe"
        }
    }
    var title: String {
        switch self {
        case .showcase: return "动作"
        case .voice: return "叫声"
        case .frames: return "图鉴"
        case .portable: return "嵌入"
        }
    }
}

private struct FrameGroupItem: Identifiable, Hashable {
    let id: Int
    let title: String
}

struct PetDetailSheet: View {
    @ObservedObject var state: AppState
    let member: RosterMember
    var initialTab: PetDetailTab = .showcase
    var sheetHeight: CGFloat = 590
    @Environment(\.dismiss) private var dismiss

    @PawViewState private var tab: PetDetailTab = .showcase
    @PawViewState private var confirmVoiceReset = false
    @PawViewState private var baseAction: MeadowBaseAction = .idle
    @PawViewState private var baseNonce: Int = 0
    @PawViewState private var autoplay: Bool = false
    @SwiftUI.State private var editingArtwork: PawActionArtwork?
    @SwiftUI.State private var customActions: [PawCustomAction] = []
    @SwiftUI.State private var customPreview: PawCustomAction?
    @SwiftUI.State private var previewNonce = 0

    // Voice playback and locally extracted clips.
    @PawViewState private var voiceData: Data? = nil
    @PawViewState private var voiceBars: [CGFloat] = []
    @PawViewState private var voiceSeconds: Double = 0
    @PawViewState private var voiceTakes: [VoiceTake] = []
    @PawViewState private var selectedTakeIndex: Int = 0
    @PawViewState private var voiceBusy: Bool = false
    @PawViewState private var voiceNotice: String? = nil
    @PawViewState private var voiceIsCustom: Bool = false
    @PawViewState private var isPlayingVoice: Bool = false
    @PawViewState private var voiceProgress: Double = 0
    @PawViewState private var voiceTimer: Timer? = nil

    // The gallery and stage share the same decoded artwork.
    @PawViewState private var galleryGroup: Int = 0
    @PawViewState private var loadedFrames: [CGImage] = []
    @PawViewState private var loadingFrames: Bool = false
    @PawViewState private var previewPhotoPet: PhotoPet? = nil

    private var record: PetRecord? {
        guard case .custom(let id) = member else { return nil }
        return state.record(for: id)
    }
    private var voicePet: VoicePet { state.voicePet(for: member) }
    private var displayName: String {
        if let record { return record.name }
        if case .builtin(let p) = member { return p.name }
        return "伙伴"
    }
    private var previewSlot: Pet {
        if let record { return record.actor }
        if case .builtin(let p) = member { return p }
        return .bai
    }
    private var visibleTabs: [PetDetailTab] {
        PetDetailTab.available(for: member)
    }
    private var profileSubtitle: String {
        return record.map { $0.speciesTitle + " · 48 帧动作" } ?? (member.builtinPet?.breed ?? "")
    }
    private static let frameGroups = PetMakerJob.titles.enumerated().map {
        FrameGroupItem(id: $0.offset, title: $0.element)
    }

    var body: some View {
        ZStack {
            PawAtmosphericCanvas()

            VStack(spacing: 0) {
                sheetHeader
                NeuGrooveDivider()
                    .padding(.horizontal, 20)

                ScrollView {
                    VStack(spacing: 18) {
                        switch tab {
                        case .showcase: showcaseTab
                        case .voice: voiceTab
                        case .frames: framesTab
                        case .portable:
                            PawPortableView(state: state, member: member, name: displayName,
                                            photo: previewPhotoPet, loading: loadingFrames, retry: loadGalleryFrames,
                                            actions: customActions, editActions: editActions)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }

                NeuGrooveDivider()
                    .padding(.horizontal, 20)
                sheetFooter
            }
        }
        .frame(width: 668, height: sheetHeight)
        .onAppear {
            tab = initialTab
            customActions = PawCustomAction.load(member.id, from: prefs)
            loadCurrentVoice()
            if tab != .voice { loadGalleryFrames() }
        }
        .onChange(of: tab) { _, next in
            if isPlayingVoice { stopVoicePlayback() }
            customPreview = nil
            if next != .voice, previewPhotoPet == nil, !loadingFrames { loadGalleryFrames() }
        }
        .onExitCommand {
            dismiss()
        }
        .onChange(of: customActions) { _, _ in customPreview = nil }
        .onReceive(NotificationCenter.default.publisher(for: PawActionFrames.changed)) { note in
            if note.object as? String == member.id { customActions = PawCustomAction.load(member.id, from: prefs) }
        }
        .sheet(item: $editingArtwork) { art in
            PawActionEditor(member: member, frames: art.frames, actions: $customActions,
                            petName: displayName, beginDrawing: art.beginDrawing)
        }
        .onDisappear { stopVoicePlayback() }
    }

    private var sheetHeader: some View {
        HStack(spacing: 14) {
            PetAvatarView(member: member, record: record, size: 50)
            VStack(alignment: .leading, spacing: 3) {
                Text(displayName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(PawTheme.ink)
                Text(profileSubtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(PawTheme.muted)
            }

            Spacer()

            NeuSegmentedPicker(
                items: visibleTabs,
                selection: $tab,
                title: { $0.title },
                icon: { $0.icon },
                compact: true,
                floatingGlass: true
            )
            .frame(width: member.isCustom ? 296 : 230)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    // MARK: - Motion preview
    private func editActions() {
        autoplay = false
        editingArtwork = PawActionArtwork(member: member, photo: previewPhotoPet)
        if editingArtwork == nil { loadGalleryFrames() }
    }

    private var actionTools: some View {
        HStack(spacing: 12) {
            Button {
                autoplay = false
                editingArtwork = PawActionArtwork(member: member, photo: previewPhotoPet, beginDrawing: true)
            } label: {
                Label("AI 画动作", systemImage: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 36)
                    .pawGlass(in: Capsule(), interactive: true, scenic: true)
            }.buttonStyle(.plain).accessibilityIdentifier("motion.draw")
            Button(action: editActions) {
                Label("自定义动作", systemImage: "film.stack")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 36)
                    .pawGlass(in: Capsule(), interactive: true, scenic: true)
            }.buttonStyle(.plain)
            if !customActions.isEmpty {
                Menu {
                    Section("在档案里试播") {
                        ForEach(customActions) { action in
                            Button(action.name) {
                                autoplay = false
                                baseAction = .idle
                                baseNonce &+= 1
                                customPreview = action
                                previewNonce &+= 1
                            }.disabled(!action.isPlayable(owner: member.id, expanded: !member.isCustom || previewPhotoPet?.hasInbetweens == true))
                        }
                    }
                    if state.isInRoster(member) && !state.desktopHidden {
                        Section("在桌面上播放") {
                            ForEach(customActions) { action in
                                Button(action.name) {
                                    if state.onPlayCustomAction?(member, action.name) != true {
                                        state.showToast("伙伴正忙或动作暂不可用", error: true)
                                    }
                                }.disabled(!action.isPlayable(owner: member.id, expanded: !member.isCustom || previewPhotoPet?.hasInbetweens == true))
                            }
                        }
                    }
                } label: {
                    Label("播放 · \(customActions.count)", systemImage: "play.fill")
                }
                .menuStyle(.borderlessButton).fixedSize()
                .padding(.horizontal, 14).frame(height: 36)
                .pawGlass(in: Capsule(), interactive: true, scenic: true)
            }
        }.padding(14)
    }

    private var showcaseTab: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return ZStack {
            if record != nil && previewPhotoPet == nil {
                PawTheme.well.overlay {
                    if let sky = NSImage(named: state.stageSky == .night ? "Night" : "Day") {
                        Image(nsImage: sky).resizable().scaledToFill()
                    }
                }
                HStack(spacing: 9) {
                    if loadingFrames {
                        ProgressView().controlSize(.small)
                        Text("正在载入动作…")
                    } else {
                        Text("动作读取失败")
                        Button("重试", action: loadGalleryFrames)
                    }
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(PawTheme.ink)
                .padding(.horizontal, 16).frame(height: 40)
                .pawGlass(in: Capsule(), scenic: true)
            } else {
                MeadowStageView(
                    pets: [previewSlot],
                    skyMode: state.stageSky,
                    focusCalm: false,
                    revision: state.stageRevision + (previewPhotoPet == nil ? 0 : 1000),
                    activity: nil,
                    activityNonce: 0,
                    baseAction: baseAction,
                    baseActionNonce: baseNonce,
                    autoplay: autoplay,
                    forceBuiltin: record == nil,
                    overrideCustomPet: previewPhotoPet,
                    topSafeInset: 36,
                    bottomSafeInset: 70,
                    clipRadius: 24
                )
                .customPreview(customPreview, nonce: previewNonce)
            }
        }
        .frame(height: sheetHeight - 178)
        .clipShape(shape)
        .overlay(shape.strokeBorder(PawTheme.glassEdge, lineWidth: 1).allowsHitTesting(false))
        .overlay(alignment: .topLeading) {
            if member.isCustom ? previewPhotoPet != nil : Portraits.available { actionTools }
        }
        .overlay(alignment: .topTrailing) {
            PawTool(icon: "square.on.circle", label: state.outlined ? "关闭贴纸白边" : "开启贴纸白边",
                    size: 36, selected: state.outlined) {
                state.onToggleOutline?()
            }
            .padding(3).pawGlass(in: Circle(), interactive: true, scenic: true)
            .padding(12)
        }
        .overlay(alignment: .bottom) {
            HStack(spacing: 3) {
                ForEach(MeadowBaseAction.allCases) { action in
                    PawTool(icon: action.icon, label: action.title, size: 38,
                            selected: !autoplay && baseAction == action) {
                        autoplay = false
                        baseAction = action
                        baseNonce &+= 1
                        if action == .voice { playCurrentVoice() }
                    }
                }
                NeuGrooveDivider(vertical: true).frame(height: 20).padding(.horizontal, 6)
                PawTool(icon: autoplay ? "pause.fill" : "play.fill",
                        label: autoplay ? "停止连播" : "动作连播",
                        size: 38, selected: autoplay, tint: PawTheme.mint) {
                    autoplay.toggle()
                }
            }
            .padding(5).pawGlass(in: Capsule(), scenic: true)
            .padding(.bottom, 14)
        }
    }

    // MARK: - Voice
    private var voiceTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            PawCard(padding: 18, radius: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(voiceTakes.isEmpty ? "\(displayName)的叫声" : "试听片段")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(PawTheme.ink)
                                .lineLimit(1).truncationMode(.middle)
                            Text(voiceTakes.isEmpty ? "可从 2 分钟内的录音中提取清晰叫声" : "选择片段试听，保存后用作专属叫声")
                                .font(.system(size: 12))
                                .foregroundStyle(PawTheme.muted)
                        }
                        Spacer()
                        PawBadge(
                            text: !voiceTakes.isEmpty ? "待保存" : voiceIsCustom ? "自定义" : "默认",
                            icon: "waveform",
                            tint: voiceIsCustom ? PawTheme.mint : PawTheme.muted
                        )
                    }

                    HStack(spacing: 14) {
                        Button {
                            if isPlayingVoice { stopVoicePlayback() } else { playCurrentVoice() }
                        } label: {
                            ZStack {
                                if isPlayingVoice {
                                    NeuCircleInset(depth: 3.5, fill: PawTheme.accentSoft)
                                } else {
                                    NeuCircleRaised(depth: 4.0, tint: PawTheme.accent)
                                }
                                Image(systemName: isPlayingVoice ? "stop.fill" : "play.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(isPlayingVoice ? PawTheme.accent : PawTheme.onAccent)
                            }
                            .frame(width: 48, height: 48)
                        }
                        .buttonStyle(.plain)
                        .disabled(voiceBusy || voiceData == nil)
                        .pawHint(isPlayingVoice ? "停止播放" : "试听叫声")

                        HStack(spacing: 12) {
                            if voiceBusy {
                                ProgressView().controlSize(.small)
                                Text("正在自动提取清晰叫声片段…")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(PawTheme.muted)
                                Spacer()
                            } else if voiceData == nil {
                                Text("暂无可试听的叫声，可从本机导入录音。")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(PawTheme.muted)
                                    .frame(maxWidth: .infinity, minHeight: 46)
                            } else {
                                GeometryReader { _ in
                                    HStack(alignment: .center, spacing: 2.5) {
                                        let count = max(1, voiceBars.count)
                                        ForEach(0..<count, id: \.self) { i in
                                            let frac = Double(i) / Double(count)
                                            let active = !isPlayingVoice || frac <= voiceProgress
                                            RoundedRectangle(cornerRadius: 1.5)
                                                .fill(active ? PawTheme.accent : PawTheme.neuDark.opacity(0.42))
                                                .frame(height: voiceBars.indices.contains(i) ? voiceBars[i] : 6)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                }
                                .frame(height: 46)
                                .accessibilityHidden(true)

                                Text(String(format: "%.2f 秒", voiceSeconds))
                                    .font(.system(size: 12.5, weight: .bold).monospacedDigit())
                                    .foregroundStyle(PawTheme.ink)
                                    .frame(width: 54, alignment: .trailing)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(NeuInsetSurface(radius: 14, depth: 3.4))
                    }

                    if voiceTakes.count > 1 && !voiceBusy {
                        HStack(spacing: 8) {
                            ForEach(voiceTakes.indices, id: \.self) { i in
                                Button {
                                    selectedTakeIndex = i
                                    loadWaveform(voiceTakes[i].data)
                                    playCurrentVoice()
                                } label: {
                                    Label(String(format: "片段 %d · %.1f 秒处", i + 1, voiceTakes[i].start),
                                          systemImage: selectedTakeIndex == i ? "checkmark" : "play.fill")
                                }
                                .buttonStyle(PawSoftButtonStyle(active: selectedTakeIndex == i, compact: true))
                                .accessibilityAddTraits(selectedTakeIndex == i ? .isSelected : [])
                            }
                        }
                    }

                    if let voiceNotice {
                        Text(voiceNotice)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PawTheme.accent)
                    }

                    HStack(spacing: 10) {
                        Button {
                            chooseAudioFile()
                        } label: {
                            Label("导入录音…", systemImage: "waveform.badge.plus")
                        }
                        .buttonStyle(PawSoftButtonStyle())
                        .disabled(voiceBusy)
                        .help("选择 WAV、MP3 或 M4A 录音")

                        if !voiceTakes.isEmpty && !voiceBusy {
                            Button(voiceIsCustom ? "替换专属叫声" : "保存此片段") { saveSelectedTake() }
                                .buttonStyle(PawPrimaryButtonStyle())
                        }

                        Spacer()

                        if !voiceTakes.isEmpty && !voiceBusy {
                            Button("取消导入") {
                                stopVoicePlayback()
                                loadCurrentVoice()
                                voiceNotice = nil
                            }
                            .buttonStyle(PawSoftButtonStyle(compact: true))
                        } else if voiceIsCustom {
                            Button("恢复默认…") { confirmVoiceReset = true }
                                .buttonStyle(PawSoftButtonStyle(tint: PawTheme.danger, softFill: PawTheme.dangerSoft, compact: true))
                                .disabled(voiceBusy)
                                .alert("恢复「\(displayName)」的默认叫声？", isPresented: $confirmVoiceReset) {
                                    Button("取消", role: .cancel) {}
                                    Button("删除专属叫声", role: .destructive) { restoreDefaultVoice() }
                                } message: {
                                    Text("会删除这台 Mac 上为它保存的专属片段。原始录音会保留。")
                                }
                        }
                    }
                }
            }

            Text(voiceNoteHint)
                .font(.system(size: 11.5))
                .foregroundStyle(PawTheme.muted)
                .padding(.horizontal, 4)
        }
    }

    private var voiceNoteHint: String {
        "这台 Mac 会自动降噪、统一音量，录音保存在本机。"
    }

    // MARK: - Frame gallery
    private var framesTab: some View {
        let groups = Self.frameGroups
        let start = galleryGroup * 12
        let cellHeight = floor((sheetHeight - 254) / 3)
        return VStack(alignment: .leading, spacing: 12) {
            if groups.indices.contains(galleryGroup) {
                NeuSegmentedPicker(
                    items: groups,
                    selection: Binding(
                        get: { groups[galleryGroup] },
                        set: { galleryGroup = $0.id }
                    ),
                    title: { $0.title },
                    compact: true,
                    floatingGlass: true
                )
            }
            if loadingFrames {
                ProgressView("正在读取 48 帧动作图…")
                    .frame(maxWidth: .infinity, minHeight: 260)
            } else if loadedFrames.count < start + 12 {
                VStack(spacing: 12) {
                    Text("图鉴读取失败").foregroundStyle(PawTheme.muted)
                    Button("重新载入", action: loadGalleryFrames)
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                }
                .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(start..<(start + 12), id: \.self) { index in
                        Image(decorative: loadedFrames[index], scale: 2)
                            .resizable().interpolation(.high).scaledToFit()
                            .padding(5)
                            .frame(maxWidth: .infinity)
                            .frame(height: cellHeight)
                            .background(NeuInsetSurface(radius: 16, depth: 2.8))
                            .overlay(alignment: .topLeading) {
                                Text("\(index + 1)")
                                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(PawTheme.muted)
                                    .padding(9)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("动作图鉴，第 \(index + 1) 帧")
                    }
                }
            }
        }
    }

    // MARK: - Footer
    private var sheetFooter: some View {
        HStack(spacing: 10) {

            Spacer()

            HStack(spacing: 2) {
                if state.roster.members != [member] {
                    PawTool(icon: "desktopcomputer", label: "只让\(displayName)出场", size: 32) {
                        state.shiftTo(member)
                    }
                }
                PawTool(icon: "tshirt", label: "给\(displayName)换装", size: 32) {
                    dismiss()
                    state.openWardrobe(for: member)
                }
                PawTool(icon: "face.smiling", label: "用\(displayName)做表情包", size: 32) {
                    dismiss()
                    state.openStickers(for: member)
                }
            }
            .padding(3)
            .pawGlass(in: Capsule())

            PawSquadButton(state: state, member: member, name: displayName)

            Button("完成") { dismiss() }
                .buttonStyle(PawPrimaryButtonStyle())
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    // MARK: - Voice & Archive Helpers
    private func loadCurrentVoice() {
        voiceTakes = []
        voiceData = nil
        guard let library = state.voices else { return }
        voiceIsCustom = library.recording(voicePet) != nil
        if let data = library.sound(voicePet) { loadWaveform(data) }
    }

    private func loadWaveform(_ data: Data) {
        voiceData = data
        voiceSeconds = VoiceTake.duration(of: data)
        var bars = [CGFloat]()
        let samples = max(0, (data.count - 44) / 2)
        let count = 56
        if samples > 0 {
            data.withUnsafeBytes { bytes in
                for i in 0..<count {
                    var peak = 0
                    let lo = i * samples / count
                    let hi = max(lo + 1, (i + 1) * samples / count)
                    for j in lo..<min(samples, hi) {
                        let x = bytes.loadUnaligned(fromByteOffset: 44 + 2 * j, as: Int16.self)
                        peak = max(peak, abs(Int(Int16(littleEndian: x))))
                    }
                    bars.append(CGFloat(peak))
                }
            }
        }
        let maxPeak = max(1, bars.max() ?? 1)
        voiceBars = bars.map { max(4, 42 * sqrt($0 / maxPeak)) }
    }

    private func playCurrentVoice() {
        guard let data = voiceData, let library = state.voices else { return }
        stopVoicePlayback()
        if library.play(data) {
            isPlayingVoice = true
            voiceProgress = 0
            let t = Timer(timeInterval: 0.03, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let p = library.player, p.isPlaying else {
                        stopVoicePlayback()
                        return
                    }
                    voiceProgress = min(1, max(0, p.progress))
                }
            }
            RunLoop.main.add(t, forMode: .common)
            voiceTimer = t
        }
    }

    private func stopVoicePlayback() {
        voiceTimer?.invalidate()
        voiceTimer = nil
        state.voices?.stop()
        isPlayingVoice = false
        voiceProgress = 0
    }

    private func chooseAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        panel.allowsMultipleSelection = false
        panel.prompt = "导入叫声"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        stopVoicePlayback()
        voiceBusy = true
        voiceNotice = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try VoiceImport.read(url) }
            DispatchQueue.main.async {
                voiceBusy = false
                switch result {
                case .success(let takes):
                    voiceTakes = takes
                    selectedTakeIndex = 0
                    if let first = takes.first {
                        loadWaveform(first.data)
                    }
                case .failure(let error):
                    voiceNotice = error.localizedDescription
                }
            }
        }
    }

    private func saveSelectedTake() {
        guard voiceTakes.indices.contains(selectedTakeIndex), let library = state.voices else { return }
        do {
            try library.save(voiceTakes[selectedTakeIndex].data, for: voicePet)
            voiceTakes = []
            voiceIsCustom = true
            voiceNotice = "已保存为「\(displayName)」的专属叫声！"
            state.showToast("已保存「\(displayName)」的专属叫声")
        } catch {
            voiceNotice = error.localizedDescription
        }
    }

    private func restoreDefaultVoice() {
        guard let library = state.voices else { return }
        stopVoicePlayback()
        do {
            try library.restore(voicePet)
            loadCurrentVoice()
            voiceNotice = "已恢复为默认叫声。"
        } catch {
            voiceNotice = error.localizedDescription
        }
    }

    private func loadGalleryFrames() {
        guard let record, !loadingFrames else { return }
        loadingFrames = true
        Task {
            let loaded = await PetAvatarCache.shared.previewPet(record)
            previewPhotoPet = loaded
            loadedFrames = loaded?.frames ?? []
            loadingFrames = false
        }
    }

}

// Keep the last companion visible while allowing the squad to grow.
struct PawSquadButton: View {
    @ObservedObject var state: AppState
    let member: RosterMember
    let name: String
    var joinTitle = "加入小队"
    var removeTitle = "移出小队"

    var body: some View {
        let joined = state.isInRoster(member)
        if joined && !state.hasSquad && state.desktopHidden {
            Button("显示桌宠") { state.onToggleHidden?() }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                .accessibilityLabel("在桌面显示\(name)")
        } else if joined && !state.hasSquad {
            Label("出场中", systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PawTheme.mint)
                .lineLimit(1)
                .fixedSize()
                .help("小队保留一只伙伴，可添加其他伙伴")
        } else {
            Button(joined ? removeTitle : joinTitle) {
                PawHaptics.press()
                state.toggleSquadMember(member)
            }
            .buttonStyle(PawSoftButtonStyle(active: joined, tint: PawTheme.mint,
                                            softFill: PawTheme.mintSoft, compact: true))
            .accessibilityLabel(joined ? "将\(name)移出小队" : "将\(name)加入小队")
        }
    }
}
