import AppKit
import SwiftUI

private enum WardrobeCategory: Int, CaseIterable, Identifiable {
    case presets, squad, outfits, hats, eyewear, neck, favorites
    var id: Int { rawValue }
    var icon: String { ["square.grid.2x2", "person.2", "tshirt", "crown", "eyeglasses", "medal", "heart"][rawValue] }
    var title: String {
        switch self {
        case .presets: return PawL10n.tr("套装", "Outfits")
        case .squad: return PawL10n.tr("全队", "Squad")
        case .outfits: return PawL10n.tr("衣服", "Clothes")
        case .hats: return PawL10n.tr("头饰", "Hats")
        case .eyewear: return PawL10n.tr("眼镜", "Glasses")
        case .neck: return PawL10n.tr("颈饰", "Neckwear")
        case .favorites: return PawL10n.tr("收藏", "Favorites")
        }
    }
}

struct PawLookPicker: View {
    @ObservedObject var state: AppState
    @Binding var selection: RosterMember
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var highlight

    var body: some View {
        let members = state.companionMembers
        let current = selection.customID.flatMap { state.record(for: $0) }?.name ?? selection.builtinPet?.name ?? PawL10n.tr("伙伴", "Pet")
        // Keep the avatars anchored, even when a long pet name is selected.
        HStack(spacing: 9) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(members) { member in
                            avatar(member)
                        }
                    }
                    .animation(reduced ? nil : .easeOut(duration: 0.16), value: selection)
                }
                .frame(maxWidth: max(36, CGFloat(members.count) * 40 - 4))
                .scrollBounceBehavior(.basedOnSize)
                .onAppear { proxy.scrollTo(selection) }
                .onChange(of: selection) { _, member in proxy.scrollTo(member) }
            }
            NeuGrooveDivider(vertical: true).frame(height: 18)
            Text(current).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PawTheme.ink).lineLimit(1).truncationMode(.middle)
                .frame(maxWidth: 112, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.trailing, 10)
                .help(current).accessibilityHidden(true)
        }
        .frame(height: 36)
        .padding(4)
        .pawGlass(in: Capsule())
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
    }

    private func avatar(_ member: RosterMember) -> some View {
        let selected = member == selection
        let record = member.customID.flatMap { state.record(for: $0) }
        let name = record?.name ?? member.builtinPet?.name ?? PawL10n.tr("伙伴", "Pet")
        let look = state.wardrobe(for: member)
        let pending = !selected && state.hasStickerEdit(for: member)
        return Button {
            guard !selected else { return }
            PawHaptics.tick()
            selection = member
        } label: {
            PetAvatarView(member: member, record: record, size: 30)
                .overlay(alignment: .bottomTrailing) {
                    if pending || !look.isEmpty {
                        Image(systemName: pending ? "pencil" : "tshirt.fill")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(pending ? PawTheme.accent : PawTheme.mint)
                            .padding(2).background(PawTheme.solid, in: Circle())
                    }
                }
                .frame(width: 36, height: 36)
                .background {
                    if selected {
                        Circle().fill(PawTheme.glassSelection)
                            .overlay(Circle().strokeBorder(PawTheme.accent, lineWidth: 1.6))
                            .matchedGeometryEffect(id: "look", in: highlight)
                    }
                }
        }
        .buttonStyle(PawToolStyle())
        .id(member)
        .pawHint("\(name) · \(look.summary)" + (pending ? PawL10n.tr(" · 表情待编辑", " · Unfinished sticker") : ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PawWardrobeView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.colorScheme) private var scheme
    @PawViewState private var category: WardrobeCategory = .presets
    @PawViewState private var mirrorAction: MeadowBaseAction = .idle
    @PawViewState private var mirrorActionNonce: Int = 0
    @PawViewState private var mirrorSky: StageSkyMode = .day
    @PawViewState private var customPreviewPet: PhotoPet? = nil
    @PawViewState private var loadingCustom: Bool = false
    @PawViewState private var previewRetry = 0
    private struct PreviewRequest: Equatable {
        let record: PetRecord?
        let retry: Int
    }

    // Interactive Styling States
    @PawViewState private var reactionBubble: String? = nil
    @PawViewState private var reactionTask: Task<Void, Never>? = nil
    @PawViewState private var shutterFlash: Bool = false
    @PawViewState private var showFineFit = false
    @PawViewState private var agentPet: RosterMember?
    @PawViewState private var favorites: [PetWardrobe] = []

    private var source: PawPortraitSource? {
        PawPortraitSource(member: selectedMember, custom: customPreviewPet)
    }

    private var favoriteKey: String { "PawFavoriteLooksV1." + selectedMember.id }

    private var isFavorite: Bool { favorites.contains(currentWardrobe) }

    private func loadFavorites() {
        favorites = prefs.data(forKey: favoriteKey).flatMap { try? JSONDecoder().decode([PetWardrobe].self, from: $0) } ?? []
    }

    private func toggleFavorite() {
        let look = currentWardrobe
        if isFavorite {
            favorites.removeAll { $0 == look }
        } else {
            favorites.insert(look, at: 0)
        }
        if let data = try? JSONEncoder().encode(favorites) { prefs.set(data, forKey: favoriteKey) }
    }

    private var selectedMember: RosterMember {
        if state.companionMembers.contains(state.wardrobeMember) { return state.wardrobeMember }
        return .builtin(.bai)
    }

    private var selectedRecord: PetRecord? {
        guard case .custom(let id) = selectedMember else { return nil }
        return state.record(for: id)
    }

    private var selectedName: String {
        if let rec = selectedRecord { return rec.name }
        if case .builtin(let p) = selectedMember { return p.name }
        return "小白"
    }

    private var selectedIsDog: Bool {
        selectedRecord?.dog ?? (selectedMember.builtinPet?.dog ?? false)
    }

    private var previewSlot: Pet {
        if let rec = selectedRecord { return rec.actor }
        if case .builtin(let p) = selectedMember { return p }
        return .bai
    }

    private var currentWardrobe: PetWardrobe {
        state.wardrobe(for: selectedMember)
    }

    private let poseChecks: [(MeadowBaseAction, String, String)] = [
        (.idle, PawL10n.tr("待机", "Rest"), "pawprint.fill"),
        (.walk, PawL10n.tr("奔跑", "Run"), "wind"),
        (.tap, PawL10n.tr("拍爪", "Paw tap"), "hand.tap.fill"),
        (.typing, PawL10n.tr("打字", "Type"), "keyboard.fill"),
        (.nap, PawL10n.tr("睡觉", "Sleep"), "moon.zzz.fill")
    ]

    var body: some View {
        VStack(spacing: 12) {
            petSelectorStrip

            GeometryReader { proxy in
                HStack(alignment: .top, spacing: 16) {
                    fittingMirrorColumn
                        .frame(maxWidth: .infinity)
                    atelierCatalogColumn
                        .frame(width: min(540, max(382, proxy.size.width * 0.47)))
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 70)
        .padding(.bottom, 16)
        .background(Color.clear)
        .onAppear {
            mirrorSky = state.stageSky == .auto ? (scheme == .dark ? .night : .day) : state.stageSky
            loadFavorites()
        }
        .task(id: PreviewRequest(record: selectedRecord, retry: previewRetry)) {
            customPreviewPet = nil
            loadingCustom = selectedRecord != nil
            guard let record = selectedRecord else { return }
            let loaded = await PetAvatarCache.shared.previewPet(record)
            guard !Task.isCancelled, selectedRecord == record else { return }
            customPreviewPet = loaded
            loadingCustom = false
        }
        .onDisappear {
            reactionTask?.cancel()
        }
        .onChange(of: favorites.isEmpty) { _, empty in
            if empty && category == .favorites { category = .presets }
        }
        .onChange(of: selectedMember) { _, _ in
            reactionTask?.cancel()
            reactionBubble = nil
            mirrorAction = .idle
            mirrorActionNonce &+= 1
            loadFavorites()
        }
    }

    private var petSelectorStrip: some View {
        HStack(spacing: 12) {
            PawLookPicker(state: state, selection: $state.wardrobeMember)
#if !PAW_LITE
            Button { agentPet = selectedMember } label: {
                Label(PawL10n.tr("Agent 穿搭", "Agent Outfits"), systemImage: "person.2").font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 13).frame(height: 36)
                    .pawGlass(in: Capsule(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("wardrobe.agent.looks")
            .sheet(item: $agentPet) { member in PawAgentLooksView(member: member, state: state) }
#endif
            let editing = state.hasStickerEdit(for: selectedMember)
            PawTool(icon: "face.smiling", label: editing ? PawL10n.tr("继续编辑\(selectedName)的表情包", "Keep editing \(selectedName)’s sticker") : PawL10n.tr("用\(selectedName)的穿搭做表情包", "Make a sticker of \(selectedName) in this outfit"),
                    size: 38, selected: editing) {
                state.openStickers(for: selectedMember)
            }
            .pawGlass(in: Circle(), interactive: true)
        }
    }

    private var fittingMirrorColumn: some View {
        VStack(spacing: 10) {
            ZStack {
                if selectedRecord != nil && source == nil {
                    ZStack {
                        PawTheme.well.overlay {
                            if let sky = NSImage(named: mirrorSky == .night ? "Night" : "Day") {
                                Image(nsImage: sky).resizable().scaledToFill()
                            }
                        }.clipped()
                        HStack(spacing: 8) {
                            if loadingCustom {
                                ProgressView().controlSize(.small)
                                Text(PawL10n.tr("正在准备试衣镜…", "Getting the mirror ready…"))
                            } else {
                                Text(PawL10n.tr("动作图读取失败", "Could not load the poses"))
                                Button(PawL10n.tr("重新载入", "Reload")) { previewRetry &+= 1 }
                            }
                        }
                        .font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .environment(\.colorScheme, .dark)
                    }
                } else {
                    MeadowStageView(
                        pets: [previewSlot],
                        skyMode: mirrorSky,
                        focusCalm: false,
                        revision: state.stageRevision + state.wardrobeRevision * 17 + (customPreviewPet == nil ? 0 : 2000),
                        activity: nil,
                        activityNonce: 0,
                        baseAction: mirrorAction,
                        baseActionNonce: mirrorActionNonce,
                        autoplay: false,
                        forceBuiltin: selectedRecord == nil,
                        previewWardrobe: currentWardrobe,
                        overrideCustomPet: customPreviewPet,
                        topSafeInset: 58,
                        bottomSafeInset: 70,
                        clipRadius: 24
                    )
                }

                // Camera shutter flash effect when snapping a studio portrait
                if shutterFlash && !reduced {
                    Color.white.opacity(0.85)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }

                // Floating Liquid Glass Overlays inside Fitting Mirror
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        if !currentWardrobe.isEmpty {
                            Text(currentWardrobe.summary)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PawTheme.ink).lineLimit(1)
                                .padding(.horizontal, 13).frame(height: 36)
                                .pawGlass(in: Capsule(), scenic: true)
                                .help(currentWardrobe.summary)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 2) {
                            PawTool(icon: "camera", label: PawL10n.tr("拍定妆照，保存到桌面与剪贴板", "Save this look to the desktop and clipboard"), size: 34) {
                                snapStudioPortrait()
                            }.disabled(source == nil)
                            PawTool(icon: mirrorSky == .day ? "sun.max" : "moon.stars",
                                    label: mirrorSky == .day ? PawL10n.tr("切换到星夜", "Switch to night") : PawL10n.tr("切换到阳光", "Switch to day"), size: 34) {
                                PawHaptics.tick()
                                mirrorSky = mirrorSky == .day ? .night : .day
                            }
                        }
                        .fixedSize().padding(3).pawGlass(in: Capsule(), scenic: true)
                    }

                    // Playful Pet Try-On Reaction Bubble
                    if let bubble = reactionBubble {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(PawTheme.accent)
                            Text(bubble)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(PawTheme.ink)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(LiquidGlassCapsule(tint: PawTheme.glassFillStrong, elevation: 8))
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }

                    Spacer()

                    HStack(spacing: 4) {
                        ForEach(poseChecks, id: \.0.rawValue) { act, label, icon in
                            PawTool(icon: icon, label: label, size: 36, selected: mirrorAction == act) {
                                PawHaptics.tick()
                                mirrorAction = act
                                mirrorActionNonce &+= 1
                            }
                        }
                    }
                    .padding(4)
                    .pawGlass(in: Capsule(), scenic: true)
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(PawTheme.glassEdge, lineWidth: 1).allowsHitTesting(false))
            .shadow(color: PawTheme.glassShade.opacity(0.55), radius: 10, y: 4)
            mirrorTools
        }
    }

    private var mirrorTools: some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) {
                PawTool(icon: isFavorite ? "heart.fill" : "heart",
                        label: isFavorite ? PawL10n.tr("取消收藏", "Remove from favorites") : PawL10n.tr("收藏穿搭", "Save to favorites"), selected: isFavorite) {
                    PawHaptics.tick()
                    toggleFavorite()
                }
                .disabled(currentWardrobe.isEmpty)
                PawTool(icon: "arrow.uturn.backward", label: PawL10n.tr("撤销换装", "Undo change")) {
                    reactionTask?.cancel()
                    state.undoLook(for: selectedMember)
                    reactionBubble = nil
                    mirrorAction = .idle
                    mirrorActionNonce &+= 1
                }
                .disabled(!state.canUndoLook(for: selectedMember))
                PawTool(icon: "dice", label: PawL10n.tr("随机换装", "Random outfit")) { randomizeLook() }
                PawTool(icon: "ruler", label: PawL10n.tr("微调穿搭", "Adjust the fit"), selected: showFineFit) {
                    PawHaptics.tick()
                    showFineFit.toggle()
                }
                .disabled(currentWardrobe.isEmpty)
                .popover(isPresented: $showFineFit, arrowEdge: .top) { fineFitPanel }
                PawTool(icon: "hanger", label: PawL10n.tr("脱下全部穿搭", "Remove all clothing")) {
                    PawHaptics.press()
                    applyLook(currentWardrobe.wearing(.empty))
                }
                .disabled(currentWardrobe.isEmpty)
            }
            .padding(4).pawGlass(in: Capsule())
            Spacer(minLength: 0)
            if state.isInRoster(selectedMember) {
                Label(PawL10n.tr("已同步", "Synced"), systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PawTheme.mint)
                    .padding(.horizontal, 8)
            } else {
                PawSquadButton(state: state, member: selectedMember, name: selectedName, joinTitle: PawL10n.tr("上桌面", "Show pet"))
            }
        }
    }

    private var fineFitPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(PawL10n.tr("微调穿搭", "Adjust the fit")).font(.headline)
                Spacer()
                Button(PawL10n.tr("重置", "Reset")) {
                    state.updateWardrobe(currentWardrobe.defaultFit, for: selectedMember)
                }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                .disabled(currentWardrobe == currentWardrobe.defaultFit)
            }
            fitRow(PawL10n.tr("头饰高度", "Hat height"), \.hatOffsetY, -18...18, enabled: currentWardrobe.hat != .none)
            fitRow(PawL10n.tr("眼镜高度", "Glasses height"), \.glassesOffsetY, -16...16, enabled: currentWardrobe.eyewear != .none)
            fitRow(PawL10n.tr("眼镜大小", "Glasses size"), \.glassesScale, 0.7...1.3, enabled: currentWardrobe.eyewear != .none, scale: true)
            fitRow(PawL10n.tr("颈饰高度", "Neckwear height"), \.neckOffsetY, -14...14, enabled: currentWardrobe.neck != .none)
            fitRow(PawL10n.tr("衣服长度", "Outfit length"), \.outfitLength, -12...14, enabled: currentWardrobe.outfit != .none)
            Text(PawL10n.tr("微调会跟随这只伙伴，换套装后保留。", "These adjustments stay with this pet when you change outfits."))
                .font(.caption).foregroundStyle(PawTheme.muted)
        }
        .padding(16).frame(width: 258)
        .foregroundStyle(PawTheme.ink)
        .background(PawAtmosphericCanvas())
    }

    private func fitRow(_ title: String, _ key: WritableKeyPath<PetWardrobe, Double>,
                        _ range: ClosedRange<Double>, enabled: Bool, scale: Bool = false) -> some View {
        let value = currentWardrobe[keyPath: key]
        func adjust(_ sign: Double) {
            var next = currentWardrobe
            let stepped = value + sign * (scale ? 0.05 : 2)
            next[keyPath: key] = min(range.upperBound, max(range.lowerBound, (stepped * 100).rounded()/100))
            reactionTask?.cancel()
            reactionBubble = nil
            state.updateWardrobe(next, for: selectedMember)
        }
        return HStack(spacing: 9) {
            Text(title)
            Spacer()
            PawTool(icon: "minus", label: PawL10n.tr("减小", "Decrease ") + title, size: 28) { adjust(-1) }
                .disabled(value <= range.lowerBound)
            Text(scale ? String(format: "%.0f%%", value*100) : String(format: "%+.0f", value))
                .monospacedDigit().frame(width: 47)
            PawTool(icon: "plus", label: PawL10n.tr("增大", "Increase ") + title, size: 28) { adjust(1) }
                .disabled(value >= range.upperBound)
        }
        .font(.system(size: 12, weight: .medium))
        .disabled(!enabled).opacity(enabled ? 1 : 0.48)
    }

    // MARK: - Catalog
    private var atelierCatalogColumn: some View {
        VStack(spacing: 12) {
            NeuSegmentedPicker(
                items: WardrobeCategory.allCases, selection: $category,
                title: { $0.title }, icon: { $0.icon },
                compact: true, floatingGlass: true, labels: .iconsOnly,
                hint: { $0 == .favorites && favorites.isEmpty ? PawL10n.tr("点试衣镜下方的爱心收藏穿搭", "Select the heart below the mirror to save this outfit") : $0.title },
                enabled: { $0 != .favorites || !favorites.isEmpty }
            )

            GeometryReader { proxy in
                let grid = CatalogGrid(size: proxy.size)
                ScrollView {
                    VStack(spacing: 10) {
                        switch category {
                        case .presets: presetsGrid(grid)
                        case .favorites: favoritesGrid(grid)
                        case .squad: squadThemesList
                        case .outfits: items(PawOutfit.allCases, grid: grid, key: \.outfit, empty: .none)
                        case .hats: items(PawHat.allCases, grid: grid, key: \.hat, empty: .none)
                        case .eyewear: items(PawEyewear.allCases, grid: grid, key: \.eyewear, empty: .none)
                        case .neck: items(PawNeckwear.allCases, grid: grid, key: \.neck, empty: .none)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(category)
                .id(selectedMember)
            }

            NeuGrooveDivider()

            Toggle(isOn: Binding(get: { state.autoFocusGlasses },
                                 set: { state.setAutoFocusGlasses($0) })) {
                Label(PawL10n.tr("专注时自动戴眼镜", "Auto-wear glasses during Focus"), systemImage: "eyeglasses")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(state.autoFocusGlasses ? PawTheme.mint : PawTheme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(PawSwitchStyle(showsLabel: true))
            .padding(.horizontal, 4)
        }
        .padding(14)
        .frame(maxHeight: .infinity)
        .background(LiquidGlassSurface(radius: 25, elevation: 12, dense: false))
    }

    // MARK: - Grids & Lists
    private struct CatalogGrid {
        let columns: [GridItem]
        let imageHeight: CGFloat

        init(size: CGSize) {
            // At minimum size four captions still have 81 pt each. Only turn
            // the grid portrait when all four rows can keep a 70 pt photo.
            let tall = size.height > size.width * 1.1 && size.height >= 4 * (70 + 34) + 3 * 10 + 8
            let rows: CGFloat = tall ? 4 : 2
            columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: tall ? 2 : 4)
            let rowHeight = floor((size.height - 8 - (rows - 1) * 10) / rows)
            imageHeight = min(150, max(54, rowHeight - 34))
        }
    }

    private func favoritesGrid(_ grid: CatalogGrid) -> some View {
        LazyVGrid(columns: grid.columns, spacing: 10) {
            ForEach(Array(favorites.enumerated()), id: \.offset) { _, saved in
                let preset = WardrobePreset.all.first { $0.wardrobe == saved.defaultFit }
                let title = preset?.title ?? (saved.equippedCount == 1 ? saved.summary : nil)
                lookTile(title, height: grid.imageHeight,
                         detail: saved.summary, look: saved, active: saved == currentWardrobe) {
                    applyLook(saved)
                }
            }
        }
    }

    private func presetsGrid(_ grid: CatalogGrid) -> some View {
        LazyVGrid(columns: grid.columns, spacing: 10) {
            ForEach(WardrobePreset.all) { preset in
                let next = currentWardrobe.wearing(preset.wardrobe)
                lookTile(preset.title, height: grid.imageHeight, detail: preset.subtitle, look: next, active: next == currentWardrobe) {
                    applyLook(next)
                }
            }
        }
    }

    private var squadThemesList: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "person.3.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PawTheme.mint)
                Text(PawL10n.tr("桌面上有 \(state.assignedSlots.count) 只伙伴，选一套主题让大家一起换装。", "Choose a theme for the whole squad (\(state.assignedSlots.count))."))
                    .font(.system(size: 11))
                    .foregroundStyle(PawTheme.muted)
                Spacer()
            }
            .padding(.horizontal, 4)

            ForEach(SquadWardrobeTheme.all) { theme in
                Button {
                    PawHaptics.press()
                    reactionTask?.cancel()
                    reactionBubble = nil
                    state.applySquadTheme(theme)
                    if state.isInRoster(selectedMember) {
                        triggerReaction(for: state.wardrobe(for: selectedMember), action: .tap)
                    }
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            NeuCircleInset(depth: 2.5, fill: theme.tint.opacity(0.18))
                            Image(systemName: theme.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(theme.tint)
                        }
                        .frame(width: 40, height: 40)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(theme.title)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(PawTheme.ink)
                            Text(theme.subtitle)
                                .font(.system(size: 11))
                                .foregroundStyle(PawTheme.muted)
                        }
                        Spacer()
                        Text(PawL10n.tr("全队换装", "Dress squad"))
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(theme.tint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(LiquidGlassCapsule(tint: theme.tint.opacity(0.16), elevation: 2))
                    }
                    .padding(11)
                    .background(NeuRaisedSurface(radius: 16, depth: 2.8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func items<Item: WardrobePiece>(_ pieces: [Item], grid: CatalogGrid, key: WritableKeyPath<PetWardrobe, Item>, empty: Item) -> some View {
        LazyVGrid(columns: grid.columns, spacing: 10) {
            ForEach(pieces.filter { $0 != empty }) { piece in
                let active = currentWardrobe[keyPath: key] == piece
                let next = replacing(key, with: piece)
                let styles = piece.tags.map(\.title).joined(separator: " · ")
                lookTile(piece.title, height: grid.imageHeight, detail: styles, look: next,
                         active: active, removable: true) {
                    applyLook(active ? replacing(key, with: empty) : next)
                }
            }
        }
    }

    private func replacing<Item>(_ key: WritableKeyPath<PetWardrobe, Item>, with value: Item) -> PetWardrobe {
        var result = currentWardrobe
        result[keyPath: key] = value
        return result
    }

    private func lookTile(_ title: String?, height: CGFloat, detail: String, look: PetWardrobe,
                          active: Bool, removable: Bool = false, action: @escaping () -> Void) -> some View {
        let description = title.map { $0 == detail ? detail : "\($0) · \(detail)" } ?? detail
        return Button {
            PawHaptics.tick()
            action()
        } label: {
            VStack(spacing: 3) {
                WardrobeThumbnail(source: source, look: look)
                    .padding(.horizontal, 4)
                    .frame(height: height)
                Group {
                    if let title {
                        Text(title).lineLimit(1).minimumScaleFactor(0.88)
                    } else {
                        HStack(spacing: 4) {
                            if look.outfit != .none { Image(systemName: WardrobeCategory.outfits.icon) }
                            if look.hat != .none { Image(systemName: WardrobeCategory.hats.icon) }
                            if look.eyewear != .none { Image(systemName: WardrobeCategory.eyewear.icon) }
                            if look.neck != .none { Image(systemName: WardrobeCategory.neck.icon) }
                        }
                        .imageScale(.small)
                    }
                }
                .font(.system(size: 12, weight: active ? .bold : .medium))
                .foregroundStyle(active ? PawTheme.accent : PawTheme.ink)
                .frame(height: 16)
            }
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(LookTileStyle(active: active, removable: removable))
        .accessibilityAddTraits(active ? .isSelected : [])
        .pawHint(active && removable ? PawL10n.tr("\(description) · 再点一次脱下", "\(description) · Select again to remove") : description)
    }

    private struct LookTileStyle: ButtonStyle {
        let active: Bool
        let removable: Bool
        @Environment(\.accessibilityReduceMotion) private var reduced
        @PawViewState private var hovering = false

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .background {
                    if active || configuration.isPressed {
                        NeuInsetSurface(radius: 16, depth: 2.8, fill: PawTheme.accentSoft)
                    } else {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(hovering ? PawTheme.glassSelection : PawTheme.card.opacity(0.63))
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if active {
                        Image(systemName: removable && hovering ? "xmark.circle.fill" : "checkmark.circle.fill")
                            .font(.system(size: 14)).foregroundStyle(PawTheme.accent)
                            .padding(6).accessibilityHidden(true)
                    }
                }
                .onHover { hovering = $0 }
                .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
                .animation(reduced ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
        }
    }

    // MARK: - Styling Actions
    private func applyLook(_ look: PetWardrobe) {
        reactionTask?.cancel()
        reactionBubble = nil
        state.updateWardrobe(look, for: selectedMember)
        let reactPose: MeadowBaseAction = look.isEmpty ? .idle : (mirrorAction == .nap ? .idle : .tap)
        triggerReaction(for: look, action: reactPose)
    }

    private func triggerReaction(for look: PetWardrobe, action: MeadowBaseAction) {
        mirrorAction = action
        mirrorActionNonce &+= 1
        reactionTask?.cancel()
        withAnimation(reduced ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
            reactionBubble = look.reactionLine(petName: selectedName, isDog: selectedIsDog)
        }
        reactionTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.25)) { reactionBubble = nil }
        }
    }

    private func randomizeLook() {
        PawHaptics.press()
        let hats = PawHat.allCases.filter { $0 != .none }
        let eyes = PawEyewear.allCases
        let necks = PawNeckwear.allCases.filter { $0 != .none }
        let outfits = PawOutfit.allCases.filter { $0 != .none }
        let look = PetWardrobe(
            hat: Bool.random() ? (hats.randomElement() ?? .beret) : .none,
            eyewear: Bool.random() ? (eyes.randomElement() ?? .none) : .none,
            neck: necks.randomElement() ?? .bellCollar,
            outfit: outfits.randomElement() ?? .sherpa
        )
        applyLook(currentWardrobe.wearing(look))
    }

    /// Captures a studio-grade 900x720 portrait card of the dressed pet and saves to Desktop + Clipboard!
    private func snapStudioPortrait() {
        PawHaptics.press()
        withAnimation(.easeIn(duration: 0.08)) { shutterFlash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.easeOut(duration: 0.24)) { shutterFlash = false }
        }

        let previewSlot = previewSlot, customPreviewPet = customPreviewPet, mirrorSky = mirrorSky
        let isBuiltin = selectedRecord == nil, selectedName = selectedName, currentWardrobe = currentWardrobe
        let W: CGFloat = 900, H: CGFloat = 720
        let img = NSImage(size: NSSize(width: W, height: H), flipped: true) { rect in
            // 1. Meadow backdrop
            let bgName = mirrorSky == .night ? "Night" : "Day"
            if let bg = NSImage(named: bgName) {
                let f = max(W / bg.size.width, H / bg.size.height)
                let bw = bg.size.width * f, bh = bg.size.height * f
                bg.draw(in: NSRect(x: (W - bw) / 2, y: (H - bh) / 2, width: bw, height: bh), from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
            } else {
                rgb(0xf4ead8).setFill()
                rect.fill()
            }

            // 2. Render dressed pet large and proud in the center clearing!
            saved {
                translate(Double(W * 0.50), Double(H * 0.62))
                scale(3.15, 3.15)
                var pose = Pose(t: 1.25, heading: 0.15)
                pose.tap = 0.0
                drawPet(previewSlot, pose, transition: nil, clock: 0, builtin: isBuiltin, night: mirrorSky == .night, overrideCustom: customPreviewPet, previewWardrobe: currentWardrobe)
            }

            // 3. Translucent Liquid Glass Studio Caption Plaque at bottom
            let cardRect = NSRect(x: 34, y: H - 102, width: W - 68, height: 68)
            let path = NSBezierPath(roundedRect: cardRect, xRadius: 20, yRadius: 20)
            NSColor.white.withAlphaComponent(0.76).setFill()
            path.fill()
            NSColor.white.withAlphaComponent(0.92).setStroke()
            path.lineWidth = 1.5
            path.stroke()

            let titleAttr: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: rgb(0x281910)
            ]
            let subAttr: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: rgb(0x5E4738)
            ]
            (PawL10n.tr("\(selectedName) · 爪爪定妆照", "\(selectedName) · Pawside portrait") as NSString).draw(at: NSPoint(x: 56, y: H - 90), withAttributes: titleAttr)
            (currentWardrobe.summary as NSString).draw(at: NSPoint(x: 56, y: H - 60), withAttributes: subAttr)

            let df = DateFormatter()
            df.dateFormat = "yyyy.MM.dd"
            let dateStr = df.string(from: Date()) as NSString
            let ds = dateStr.size(withAttributes: subAttr)
            dateStr.draw(at: NSPoint(x: W - 56 - ds.width, y: H - 76), withAttributes: subAttr)
            return true
        }

        guard let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            state.showToast(PawL10n.tr("定妆照生成失败，请重试。", "Could not create the portrait. Try again."))
            return
        }
        let board = NSPasteboard.general
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setData(tiff, forType: .tiff)
        board.clearContents()
        let copied = board.writeObjects([item])
        do {
            let desktop = try FileManager.default.url(for: .desktopDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            let safeName = selectedName.replacingOccurrences(of: "/", with: "-")
            var number = 1
            while true {
                let suffix = number == 1 ? "" : " \(number)"
                let file = desktop.appendingPathComponent("爪爪定妆照-\(safeName)\(suffix).png")
                do {
                    try png.write(to: file, options: .withoutOverwriting)
                    let status = copied ? PawL10n.tr("已复制并保存到桌面", "Copied and saved to the desktop") : PawL10n.tr("已保存到桌面", "Saved to the desktop")
                    state.showToast("\(status)「\(file.lastPathComponent)」")
                    return
                } catch CocoaError.fileWriteFileExists { number += 1 }
            }
        } catch {
            state.showToast((copied ? PawL10n.tr("定妆照已复制，保存失败", "Portrait copied. Could not save the file.") : PawL10n.tr("定妆照保存失败", "Could not save the portrait")) + " · " + error.localizedDescription)
        }
    }

}

private protocol WardrobePiece: Identifiable, Equatable {
    var title: String { get }
    var tags: [WardrobeStyleTag] { get }
}
extension PawHat: WardrobePiece {}
extension PawNeckwear: WardrobePiece {}
extension PawEyewear: WardrobePiece {}
extension PawOutfit: WardrobePiece {}

struct WardrobeThumbnail: View {
    let source: PawPortraitSource?
    let look: PetWardrobe
    @PawViewState private var image: CGImage?
    private struct Request: Equatable {
        let member: RosterMember?
        let look: PetWardrobe
    }

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: "tshirt").foregroundStyle(PawTheme.muted)
            }
        }
        .task(id: Request(member: source?.member, look: look)) {
            guard let source else { image = nil; return }
            let result = await Self.thumbnail(source, look)
            if !Task.isCancelled { image = result }
        }
    }

    private nonisolated static func thumbnail(_ source: PawPortraitSource, _ look: PetWardrobe) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return try? source.portrait(cell: 0, look: look, outline: false)
    }
}
