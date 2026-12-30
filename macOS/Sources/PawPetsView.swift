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
                    Text(PawL10n.tr("我的毛孩子", "My pets"))
                        .font(.system(size: 19 + 2 * layout.scale, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if state.desktopHidden {
                        Button(PawL10n.tr("显示桌宠", "Show desktop pets")) { state.onToggleHidden?() }
                            .buttonStyle(PawSoftButtonStyle(compact: true))
                    }
                    if mine.isEmpty {
                        Menu {
                            Picker(PawL10n.tr("语言", "Language"), selection: Binding(get: { state.language }, set: state.setLanguage)) {
                                ForEach(PawLanguage.allCases) { option in Text(option.title).tag(option) }
                            }.pickerStyle(.inline)
                        } label: {
                            Label("中文 / English", systemImage: "globe")
                        }
                        .menuStyle(.borderlessButton).fixedSize().accessibilityIdentifier("pets.language")
                    }
                }
                .foregroundStyle(PawTheme.ink)

                personalGrid(mine, layout: layout)
                HStack {
                    Text(PawL10n.tr("内置伙伴", "Meet the residents"))
                        .font(.system(size: 17 + 2 * layout.scale, weight: .bold))
                        .foregroundStyle(PawTheme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if mine.isEmpty {
                        Spacer()
                        Button(PawL10n.tr("先去草地玩", "Play in the meadow")) { state.selectTab(.home) }
                            .buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                            .accessibilityIdentifier("maker.playFirst")
                    }
                }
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
        let name = record?.name ?? member.builtinPet?.name ?? PawL10n.tr("伙伴", "Pet")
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
            .pawHint(PawL10n.tr("打开\(name)的档案 · \(subtitle)", "Open \(name)’s profile · \(subtitle)"))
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
                PawTool(icon: "waveform", label: PawL10n.tr("查看\(name)的专属叫声", "Listen to \(name)’s voice"), size: 30,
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
            PawTool(icon: "eye.slash", label: PawL10n.tr("显示\(name)", "Show \(name)"), size: 36) { state.onToggleHidden?() }
        } else if joined && !state.hasSquad {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(PawTheme.mint)
                .frame(width: 34, height: 34)
                .accessibilityAddTraits(.isSelected)
                .pawHint(PawL10n.tr("\(name)正在单独出场", "\(name) is on the desktop"))
        } else {
            PawTool(icon: joined ? "person.badge.minus" : "person.badge.plus",
                    label: joined ? PawL10n.tr("将\(name)移出小队", "Remove \(name) from the squad") : PawL10n.tr("将\(name)加入小队", "Add \(name) to the squad"),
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
                        label: state.desktopHidden ? PawL10n.tr("显示\(name)", "Show \(name)") : PawL10n.tr("在草坪和\(name)玩", "Play with \(name) in the meadow"), size: size,
                        selected: !state.desktopHidden, tint: PawTheme.mint) {
                    if state.desktopHidden { state.onToggleHidden?() }
                    else { state.selectTab(.home) }
                }
            } else {
                PawTool(icon: "desktopcomputer", label: PawL10n.tr("只让\(name)出场", "Show only \(name)"), size: size) {
                    state.shiftTo(member)
                }
            }
            PawTool(icon: dressed ? "tshirt.fill" : "tshirt",
                    label: dressed ? PawL10n.tr("给\(name)换装 · 已换装", "Change \(name)’s outfit") : PawL10n.tr("给\(name)换装", "Dress up \(name)"), size: size,
                    selected: dressed) { state.openWardrobe(for: member) }
            PawTool(icon: "face.smiling", label: PawL10n.tr("用\(name)做表情包", "Make stickers with \(name)"), size: size) { state.openStickers(for: member) }
            if personal {
                NeuGrooveDivider(vertical: true).frame(height: 17).padding(.horizontal, 3)
                PawTool(icon: "waveform", label: PawL10n.tr("查看\(name)的叫声", "Listen to \(name)"), size: size,
                        selected: state.voices?.recording(state.voicePet(for: member)) != nil,
                        tint: PawTheme.mint) { inspect(member, tab: .voice) }
                PawTool(icon: "square.grid.3x3", label: PawL10n.tr("查看\(name)的 48 帧图鉴", "See all 48 frames of \(name)"), size: size) {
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
                        CreatePetTile(state: state, maker: state.maker, wide: start == end,
                                      height: start == end ? 94 : layout.personalHeight)
                    }
                }
            }
        }
    }

    private func personalCard(_ record: PetRecord, layout: CompanionLayout) -> some View {
        let member = RosterMember.custom(id: record.id)
        let size = max(0, min(layout.personalHeight - 22, layout.personalWidth - 5 * layout.toolSize - 78))
        let subtitle = state.loadingIDs.contains(record.id) ? PawL10n.tr("正在载入动作…", "Loading…")
            : record.speciesTitle
        return HStack(spacing: 12 + 12 * layout.scale) {
            Button { inspect(member) } label: {
                PetPortraitImage(member: member, record: record)
                    .frame(width: size, height: size)
                    .shadow(color: PawTheme.glassShade, radius: 6, y: 3)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityHidden(true)
            .help(PawL10n.tr("打开\(record.name)的档案", "Open \(record.name)’s profile"))
            .contextMenu { detailMenu(member) }
            VStack(spacing: 12 + 8 * layout.scale) {
                Button { inspect(member) } label: {
                    profileTitle(record.name, subtitle: subtitle, size: 18 + layout.scale * 4)
                        .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .pawHint(PawL10n.tr("打开\(record.name)的档案 · \(subtitle)", "Open \(record.name)’s profile · \(subtitle)"))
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

}

private struct CreatePetTile: View {
    @ObservedObject var state: AppState
    @ObservedObject var maker: PetMakerModel
    let wide: Bool
    let height: CGFloat
    @PawViewState private var isDropping = false
    @PawViewState private var receivingPhotos = false
    @PawViewState private var dropFailed = false
    @PawViewState private var busy = false

    private var title: String {
        if let job = maker.job {
            return maker.installed ? PawL10n.tr("\(job.record.name)准备好啦", "\(job.record.name) is ready")
                : PawL10n.tr("\(job.record.name) · 已完成 \(maker.frames.count) / 4 组", "\(job.record.name) · \(maker.frames.count) of 4 groups ready")
        }
        return PawL10n.tr("用自家宠物的照片制作桌宠", "Create a desktop pet from photos")
    }

    private var detail: String {
        if maker.installed { return PawL10n.tr("预览动作，接回桌面", "Preview the poses and bring your pet home") }
        if maker.job != nil {
            if maker.running { return PawL10n.tr("制作中，点此查看进度", "In progress. Click to see the latest poses.") }
            return PawL10n.tr("查看预览，继续或取消制作", "Review, resume or cancel the project")
        }
        return PawL10n.tr("选择或拖入同一只猫狗的 1–\(PhotoSource.photoCount.upperBound) 张照片。",
                          "Choose or drop 1–\(PhotoSource.photoCount.upperBound) photos of the same cat or dog. ") + PawPhotoDrop.requirement
    }

    var body: some View {
        return Button { state.chooseCreatorPhotos() } label: {
            HStack(spacing: 16) {
                Image(systemName: maker.job == nil ? "photo.badge.plus" : maker.installed ? "checkmark.circle" : "clock.arrow.circlepath")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(PawTheme.accent)
                    .frame(width: 52, height: 52)
                    .pawGlass(in: Circle(), interactive: true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(receivingPhotos ? PawL10n.tr("正在读取…", "Reading photos…") : title)
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(PawTheme.ink)
                        .lineLimit(2)
                    Text(detail).font(.system(size: 12.5)).foregroundStyle(PawTheme.muted).lineLimit(3)
                }
                Spacer(minLength: 0)
                if wide {
                    Text(maker.job == nil ? PawL10n.tr("选择照片…", "Choose photos…") : PawL10n.tr("查看进度", "View project"))
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(PawTheme.onAccent)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(PawTheme.accent, in: Capsule()).fixedSize()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(PawTheme.muted)
                }
            }
            .padding(.horizontal, wide ? 24 : 16).frame(maxWidth: .infinity).frame(height: height)
            .background(LiquidGlassSurface(radius: 24, tint: isDropping ? PawTheme.accentSoft : nil))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(PawTheme.accent.opacity(isDropping ? 0.9 : 0.36),
                              style: StrokeStyle(lineWidth: isDropping ? 2 : 1, dash: [6, 5])))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pets.create")
        .disabled(receivingPhotos)
        .alert(PawL10n.tr("照片读取失败", "Could not read the photos"), isPresented: $dropFailed) {
            Button(PawL10n.tr("选择照片…", "Choose photos…")) { state.chooseCreatorPhotos() }
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
        } message: { Text(PhotoSource.selectionHint) }
        .alert(PawL10n.tr("已有创作任务", "A project is already open"), isPresented: $busy) {
            Button(PawL10n.tr("查看进度", "View project")) { state.chooseCreatorPhotos() }
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(PawL10n.tr("完成或取消当前任务后，再添加新的照片。", "Finish or cancel the current project before adding photos."))
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropping, perform: handleDroppedProviders)
    }

    private func handleDroppedProviders(_ providers: [NSItemProvider]) -> Bool {
        guard !receivingPhotos else { return false }
        guard maker.job == nil else { busy = true; return false }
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
        case .showcase: return PawL10n.tr("动作", "Actions")
        case .voice: return PawL10n.tr("叫声", "Voice")
        case .frames: return PawL10n.tr("图鉴", "Frames")
        case .portable: return PawL10n.tr("嵌入", "Embed")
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
    @PawViewState private var editingArtwork: PawActionArtwork?
    @PawViewState private var customActions: [PawCustomAction] = []
    @PawViewState private var customPreview: PawCustomAction?
    @PawViewState private var previewNonce = 0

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
        return PawL10n.tr("伙伴", "Pet")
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
        guard let record else { return member.builtinPet?.breed ?? "" }
        return record.speciesTitle + PawL10n.tr(" · 48 帧动作", " · 48 poses")
    }
    private var frameGroups: [FrameGroupItem] {
        PetMakerJob.titles.enumerated().map { FrameGroupItem(id: $0.offset, title: $0.element) }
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
            PawActionEditor(member: member, artwork: art, actions: $customActions, petName: displayName)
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
                    .lineLimit(2).minimumScaleFactor(0.83).truncationMode(.middle).help(displayName)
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
            .frame(width: CGFloat(visibleTabs.count) * (PawL10n.isEnglish ? 94 : 76))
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
                Label(PawL10n.tr("AI 画动作", "Draw with AI"), systemImage: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 36)
                    .pawGlass(in: Capsule(), interactive: true, scenic: true)
            }.buttonStyle(.plain).accessibilityIdentifier("motion.draw")
            Button(action: editActions) {
                Label(PawL10n.tr("自定义动作", "Edit actions"), systemImage: "film.stack")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14).frame(height: 36)
                    .pawGlass(in: Capsule(), interactive: true, scenic: true)
            }.buttonStyle(.plain)
            if !customActions.isEmpty {
                Menu {
                    Section(PawL10n.tr("在档案里试播", "Preview here")) {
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
                        Section(PawL10n.tr("在桌面上播放", "Play on desktop")) {
                            ForEach(customActions) { action in
                                Button(action.name) {
                                    if state.onPlayCustomAction?(member, action.name) != true {
                                        state.showToast(PawL10n.tr("伙伴正忙或动作暂不可用", "Your pet is busy or this action is unavailable."), error: true)
                                    }
                                }.disabled(!action.isPlayable(owner: member.id, expanded: !member.isCustom || previewPhotoPet?.hasInbetweens == true))
                            }
                        }
                    }
                } label: {
                    Label(PawL10n.tr("播放 · \(customActions.count)", "Play · \(customActions.count)"), systemImage: "play.fill")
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
                        Text(PawL10n.tr("正在载入动作…", "Loading…"))
                    } else {
                        Text(PawL10n.tr("动作读取失败", "Could not load poses"))
                        Button(PawL10n.tr("重试", "Retry"), action: loadGalleryFrames)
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
            PawTool(icon: "square.on.circle", label: state.outlined ? PawL10n.tr("关闭贴纸白边", "Hide white outline") : PawL10n.tr("开启贴纸白边", "Show white outline"),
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
                        label: autoplay ? PawL10n.tr("停止连播", "Stop playback") : PawL10n.tr("动作连播", "Play all"),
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
                            Text(voiceTakes.isEmpty ? PawL10n.tr("\(displayName)的叫声", "\(displayName)’s voice") : PawL10n.tr("试听片段", "Preview clips"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(PawTheme.ink)
                                .lineLimit(1).truncationMode(.middle)
                            Text(voiceTakes.isEmpty ? PawL10n.tr("可从 2 分钟内的录音中提取清晰叫声", "Extract a clear clip from a recording up to two minutes long.") : PawL10n.tr("选择片段试听，保存后用作专属叫声", "Preview a clip and save it as your pet’s voice."))
                                .font(.system(size: 12))
                                .foregroundStyle(PawTheme.muted)
                        }
                        Spacer()
                        PawBadge(
                            text: !voiceTakes.isEmpty ? PawL10n.tr("待保存", "Unsaved") : voiceIsCustom ? PawL10n.tr("自定义", "Custom") : PawL10n.tr("默认", "Default"),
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
                        .pawHint(isPlayingVoice ? PawL10n.tr("停止播放", "Stop") : PawL10n.tr("试听叫声", "Play voice"))

                        HStack(spacing: 12) {
                            if voiceBusy {
                                ProgressView().controlSize(.small)
                                Text(PawL10n.tr("正在自动提取清晰叫声片段…", "Finding clear clips…"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(PawTheme.muted)
                                Spacer()
                            } else if voiceData == nil {
                                Text(PawL10n.tr("暂无可试听的叫声，可从本机导入录音。", "Import a recording from this Mac to preview a clip."))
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

                                Text(String(format: PawL10n.tr("%.2f 秒", "%.2f sec"), voiceSeconds))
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
                                    Label(String(format: PawL10n.tr("片段 %d · %.1f 秒处", "Clip %d · %.1f sec"), i + 1, voiceTakes[i].start),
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
                            Label(PawL10n.tr("导入录音…", "Import audio…"), systemImage: "waveform.badge.plus")
                        }
                        .buttonStyle(PawSoftButtonStyle())
                        .disabled(voiceBusy)
                        .help(PawL10n.tr("选择 WAV、MP3 或 M4A 录音", "Choose a WAV, MP3 or M4A recording"))

                        if !voiceTakes.isEmpty && !voiceBusy {
                            Button(voiceIsCustom ? PawL10n.tr("替换专属叫声", "Replace voice") : PawL10n.tr("保存此片段", "Save clip")) { saveSelectedTake() }
                                .buttonStyle(PawPrimaryButtonStyle())
                        }

                        Spacer()

                        if !voiceTakes.isEmpty && !voiceBusy {
                            Button(PawL10n.tr("取消导入", "Cancel import")) {
                                stopVoicePlayback()
                                loadCurrentVoice()
                                voiceNotice = nil
                            }
                            .buttonStyle(PawSoftButtonStyle(compact: true))
                        } else if voiceIsCustom {
                            Button(PawL10n.tr("恢复默认…", "Reset…")) { confirmVoiceReset = true }
                                .buttonStyle(PawSoftButtonStyle(tint: PawTheme.danger, softFill: PawTheme.dangerSoft, compact: true))
                                .disabled(voiceBusy)
                                .alert(PawL10n.tr("恢复「\(displayName)」的默认叫声？", "Reset \(displayName)’s voice?"), isPresented: $confirmVoiceReset) {
                                    Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
                                    Button(PawL10n.tr("删除专属叫声", "Remove voice"), role: .destructive) { restoreDefaultVoice() }
                                } message: {
                                    Text(PawL10n.tr("会删除这台 Mac 上为它保存的专属片段。原始录音会保留。", "This deletes the saved clip on your Mac. The original recording is kept."))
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
        PawL10n.tr("这台 Mac 会自动降噪、统一音量，录音保存在本机。", "Noise reduction, volume adjustment and storage all happen on your Mac.")
    }

    // MARK: - Frame gallery
    private var framesTab: some View {
        let groups = frameGroups
        let names = PawCustomAction.poses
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
                ProgressView(PawL10n.tr("正在读取 48 帧动作图…", "Loading 48 frames…"))
                    .frame(maxWidth: .infinity, minHeight: 260)
            } else if loadedFrames.count < start + 12 {
                VStack(spacing: 12) {
                    Text(PawL10n.tr("图鉴读取失败", "Could not load frames")).foregroundStyle(PawTheme.muted)
                    Button(PawL10n.tr("重新载入", "Reload"), action: loadGalleryFrames)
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
                            .help(names[index])
                            .accessibilityLabel(PawL10n.tr("动作图鉴，第 \(index + 1) 帧，\(names[index])", "Frame \(index + 1), \(names[index])"))
                    }
                }
            }
        }
    }

    // MARK: - Footer
    private var sheetFooter: some View {
        HStack(spacing: 10) {
            if let record {
                PetProfileMenu(state: state, record: record) { dismiss() }
                    .disabled(voiceBusy || state.loadingIDs.contains(record.id))
            }
            Spacer()

            HStack(spacing: 2) {
                if state.roster.members != [member] {
                    PawTool(icon: "desktopcomputer", label: PawL10n.tr("只让\(displayName)出场", "Show only \(displayName)"), size: 32) {
                        state.shiftTo(member)
                    }
                }
                PawTool(icon: "tshirt", label: PawL10n.tr("给\(displayName)换装", "Dress up \(displayName)"), size: 32) {
                    dismiss()
                    state.openWardrobe(for: member)
                }
                PawTool(icon: "face.smiling", label: PawL10n.tr("用\(displayName)做表情包", "Make stickers with \(displayName)"), size: 32) {
                    dismiss()
                    state.openStickers(for: member)
                }
            }
            .padding(3)
            .pawGlass(in: Capsule())

            PawSquadButton(state: state, member: member, name: displayName)

            Button(PawL10n.tr("完成", "Done")) { dismiss() }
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
        panel.prompt = PawL10n.tr("导入叫声", "Import voice")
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
            voiceNotice = PawL10n.tr("已保存为「\(displayName)」的专属叫声！", "Saved as \(displayName)’s voice.")
            state.showToast(PawL10n.tr("已保存「\(displayName)」的专属叫声", "Saved \(displayName)’s voice"))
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
            voiceNotice = PawL10n.tr("已恢复为默认叫声。", "Default voice restored.")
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

private struct PetProfileMenu: View {
    @ObservedObject var state: AppState
    let record: PetRecord
    let removed: () -> Void
    @PawViewState private var renaming = false
    @PawViewState private var removing = false
    @PawViewState private var name = ""
    @PawViewState private var problem: String?

    var body: some View {
        Menu {
            Button(PawL10n.tr("改名…", "Rename…")) { name = record.name; renaming = true }
            Button(PawL10n.tr("在访达中显示档案", "Show profile in Finder")) {
                NSWorkspace.shared.activateFileViewerSelecting([record.folder])
            }
            Divider()
            Button(PawL10n.tr("将档案移到废纸篓…", "Move profile to Trash…"), role: .destructive) { removing = true }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 18))
        }
        .menuStyle(.borderlessButton).fixedSize()
        .pawHint(PawL10n.tr("管理档案", "Manage profile"))
        .accessibilityIdentifier("pet.manage")
        .alert(PawL10n.tr("给它改名", "Rename your pet"), isPresented: $renaming) {
            TextField(PawL10n.tr("名字", "Name"), text: $name)
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(PawL10n.tr("保存", "Save")) {
                do {
                    let updated = try record.renamed(name)
                    state.profileChanged(updated.id)
                } catch { problem = error.localizedDescription }
            }.disabled(!PetRecord.validName(name.trimmingCharacters(in: .whitespacesAndNewlines)))
        } message: {
            Text(PawL10n.tr("名字可以有 1–16 个字。", "Enter a name with 1–16 characters."))
        }
        .alert(PawL10n.tr("将「\(record.name)」的档案移到废纸篓？", "Move \(record.name)’s profile to Trash?"), isPresented: $removing) {
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(PawL10n.tr("移到废纸篓", "Move to Trash"), role: .destructive) {
                do {
                    try FileManager.default.trashItem(at: record.checkedFolder(), resultingItemURL: nil)
                    state.profileChanged(record.id)
                    removed()
                } catch { problem = error.localizedDescription }
            }
        } message: {
            Text(PawL10n.tr("档案和宠物图会一起移走。照片原件、录音、自定义动作和创作工作区会保留。",
                            "This moves the profile and pet artwork to Trash. Original photos, recordings, custom actions and project folders are kept."))
            if state.petLinks.records.contains(where: { $0.memberID == RosterMember.custom(id: record.id).id }) {
                Text(PawL10n.tr("已有连接会暂停，网站上的宠物会保留。可在任意宠物的「嵌入」页断开连接。",
                                "Sync pauses and existing sites keep showing the pet. Disconnect under Embed in any profile."))
            }
        }
        .alert(PawL10n.tr("档案更新失败", "Could not update the profile"),
               isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button(PawL10n.tr("好", "OK")) { problem = nil }
        } message: { Text(problem ?? "") }
    }
}

// Keep the last companion visible while allowing the squad to grow.
struct PawSquadButton: View {
    @ObservedObject var state: AppState
    let member: RosterMember
    let name: String
    var joinTitle = PawL10n.tr("加入小队", "Add to squad")
    var removeTitle = PawL10n.tr("移出小队", "Remove")

    var body: some View {
        let joined = state.isInRoster(member)
        if joined && !state.hasSquad && state.desktopHidden {
            Button(PawL10n.tr("显示桌宠", "Show pets")) { state.onToggleHidden?() }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                .accessibilityLabel(PawL10n.tr("在桌面显示\(name)", "Show \(name) on the desktop"))
        } else if joined && !state.hasSquad {
            Label(PawL10n.tr("出场中", "On desktop"), systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(PawTheme.mint)
                .lineLimit(1)
                .fixedSize()
                .help(PawL10n.tr("小队保留一只伙伴，可添加其他伙伴", "Keep at least one pet in the squad."))
        } else {
            Button(joined ? removeTitle : joinTitle) {
                PawHaptics.press()
                state.toggleSquadMember(member)
            }
            .buttonStyle(PawSoftButtonStyle(active: joined, tint: PawTheme.mint,
                                            softFill: PawTheme.mintSoft, compact: true))
            .accessibilityLabel(joined ? PawL10n.tr("将\(name)移出小队", "Remove \(name) from the squad") : PawL10n.tr("将\(name)加入小队", "Add \(name) to the squad"))
        }
    }
}
