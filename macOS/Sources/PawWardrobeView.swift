import AppKit
import SwiftUI

private enum WardrobeCategory: Int, CaseIterable, Identifiable {
    case presets, squad, outfits, hats, eyewear, neck, favorites
    var id: Int { rawValue }
    var icon: String { ["square.grid.2x2", "person.2", "tshirt", "crown", "eyeglasses", "medal", "heart"][rawValue] }
    var title: String {
        switch self {
        case .presets: return "套装"
        case .squad: return "全队"
        case .outfits: return "衣服"
        case .hats: return "头饰"
        case .eyewear: return "眼镜"
        case .neck: return "颈饰"
        case .favorites: return "收藏"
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
        let current = selection.customID.flatMap { state.record(for: $0) }?.name ?? selection.builtinPet?.name ?? "伙伴"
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
        let name = record?.name ?? member.builtinPet?.name ?? "伙伴"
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
        .pawHint("\(name) · \(look.summary)" + (pending ? " · 表情待编辑" : ""))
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

    // Interactive Gameplay States
    @PawViewState private var themeOffset: Int = 0
    @PawViewState private var reactionBubble: String? = nil
    @PawViewState private var reactionTask: Task<Void, Never>? = nil
    @PawViewState private var runwayRunning: Bool = false
    @PawViewState private var runwayResult: RunwayResult? = nil
    @PawViewState private var runwayTask: Task<Void, Never>? = nil
    @PawViewState private var shutterFlash: Bool = false
    @PawViewState private var showFineFit = false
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

    private var activeTheme: OOTDTheme {
        OOTDTheme.forToday(offset: themeOffset)
    }

    private let poseChecks: [(MeadowBaseAction, String, String)] = [
        (.idle, "待机", "pawprint.fill"),
        (.walk, "奔跑", "wind"),
        (.tap, "拍爪", "hand.tap.fill"),
        (.typing, "打字", "keyboard.fill"),
        (.nap, "睡觉", "moon.zzz.fill")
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
            runwayTask?.cancel()
        }
        .onChange(of: favorites.isEmpty) { _, empty in
            if empty && category == .favorites { category = .presets }
        }
        .onChange(of: selectedMember) { _, _ in
            stopRunway()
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
            HStack(spacing: 6) {
                Image(systemName: "star.fill").foregroundStyle(PawTheme.gold)
                Text("\(state.stylePoints)").monospacedDigit().foregroundStyle(PawTheme.ink)
            }
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 12).frame(height: 36)
            .pawGlass(in: Capsule())
            .pawHint("时尚值 \(state.stylePoints) · 通过走秀积累")
            let editing = state.hasStickerEdit(for: selectedMember)
            PawTool(icon: "face.smiling", label: editing ? "继续编辑\(selectedName)的表情包" : "用\(selectedName)的穿搭做表情包",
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
                                Text("正在准备试衣镜…")
                            } else {
                                Text("动作图读取失败")
                                Button("重新载入") { previewRetry &+= 1 }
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
                            PawTool(icon: "camera", label: "拍定妆照，保存到桌面与剪贴板", size: 34) {
                                snapStudioPortrait()
                            }.disabled(source == nil)
                            PawTool(icon: mirrorSky == .day ? "sun.max" : "moon.stars",
                                    label: mirrorSky == .day ? "切换到星夜" : "切换到阳光", size: 34) {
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

                    // Live Runway Challenge Result Banner (when catwalk finishes!)
                    if let result = runwayResult {
                        HStack(spacing: 12) {
                            ZStack {
                                NeuCircleRaised(depth: 3.0, tint: result.grade.hasPrefix("S") ? PawTheme.accent : PawTheme.mint)
                                Text(result.grade)
                                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                                    .foregroundStyle(PawTheme.onAccent)
                            }
                            .frame(width: 40, height: 40)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("走秀得分 \(result.score) 分")
                                        .font(.system(size: 13, weight: .bold).monospacedDigit())
                                        .foregroundStyle(PawTheme.ink)
                                    Text("+\(result.pointsEarned) 时尚值")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(PawTheme.mint)
                                }
                                Text(result.comment)
                                    .font(.system(size: 11))
                                    .foregroundStyle(PawTheme.muted)
                                    .lineLimit(2)
                            }

                            Spacer(minLength: 4)

                            PawTool(icon: "xmark", label: "关闭走秀评分", size: 28) {
                                withAnimation(reduced ? nil : .easeOut(duration: 0.2)) { runwayResult = nil }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(LiquidGlassSurface(radius: 18, elevation: 12, dense: false))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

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
                        label: isFavorite ? "取消收藏" : "收藏穿搭", selected: isFavorite) {
                    PawHaptics.tick()
                    toggleFavorite()
                }
                .disabled(currentWardrobe.isEmpty)
                PawTool(icon: "arrow.uturn.backward", label: "撤销换装") {
                    stopRunway()
                    state.undoLook(for: selectedMember)
                    reactionBubble = nil
                    mirrorAction = .idle
                    mirrorActionNonce &+= 1
                }
                .disabled(!state.canUndoLook(for: selectedMember))
                PawTool(icon: "dice", label: "随机换装") { randomizeLook() }
                PawTool(icon: "ruler", label: "微调穿搭", selected: showFineFit) {
                    PawHaptics.tick()
                    showFineFit.toggle()
                }
                .disabled(currentWardrobe.isEmpty)
                .popover(isPresented: $showFineFit, arrowEdge: .top) { fineFitPanel }
                PawTool(icon: "hanger", label: "脱下全部穿搭") {
                    PawHaptics.press()
                    applyLook(currentWardrobe.wearing(.empty))
                }
                .disabled(currentWardrobe.isEmpty)
            }
            .padding(4).pawGlass(in: Capsule())
            Spacer(minLength: 0)
            if state.isInRoster(selectedMember) {
                Label("已同步", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PawTheme.mint)
                    .padding(.horizontal, 8)
            } else {
                PawSquadButton(state: state, member: selectedMember, name: selectedName, joinTitle: "上桌面")
            }
        }
    }

    private var fineFitPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("微调穿搭").font(.headline)
                Spacer()
                Button("重置") {
                    state.updateWardrobe(currentWardrobe.defaultFit, for: selectedMember)
                }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                .disabled(currentWardrobe == currentWardrobe.defaultFit)
            }
            fitRow("头饰高度", \.hatOffsetY, -18...18, enabled: currentWardrobe.hat != .none)
            fitRow("眼镜高度", \.glassesOffsetY, -16...16, enabled: currentWardrobe.eyewear != .none)
            fitRow("眼镜大小", \.glassesScale, 0.7...1.3, enabled: currentWardrobe.eyewear != .none, scale: true)
            fitRow("颈饰高度", \.neckOffsetY, -14...14, enabled: currentWardrobe.neck != .none)
            fitRow("衣服长度", \.outfitLength, -12...14, enabled: currentWardrobe.outfit != .none)
            Text("微调会跟随这只伙伴，换套装后保留。")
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
            stopRunway()
            state.updateWardrobe(next, for: selectedMember)
        }
        return HStack(spacing: 9) {
            Text(title)
            Spacer()
            PawTool(icon: "minus", label: "减小" + title, size: 28) { adjust(-1) }
                .disabled(value <= range.lowerBound)
            Text(scale ? String(format: "%.0f%%", value*100) : String(format: "%+.0f", value))
                .monospacedDigit().frame(width: 47)
            PawTool(icon: "plus", label: "增大" + title, size: 28) { adjust(1) }
                .disabled(value >= range.upperBound)
        }
        .font(.system(size: 12, weight: .medium))
        .disabled(!enabled).opacity(enabled ? 1 : 0.48)
    }

    // MARK: - Catalog
    private var atelierCatalogColumn: some View {
        VStack(spacing: 12) {
            // Keep the short hover labels between the theme and its category bar.
            ootdChallengeBanner.padding(.bottom, 8)

            NeuSegmentedPicker(
                items: WardrobeCategory.allCases, selection: $category,
                title: { $0.title }, icon: { $0.icon },
                compact: true, floatingGlass: true, labels: .iconsOnly,
                hint: { $0 == .favorites && favorites.isEmpty ? "点试衣镜下方的爱心收藏穿搭" : $0.title },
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
                Label("专注时自动戴眼镜", systemImage: "eyeglasses")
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

    private var ootdChallengeBanner: some View {
        let theme = activeTheme
        return HStack(spacing: 8) {
            Image(systemName: theme.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(PawTheme.mint)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(theme.title).font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PawTheme.ink)
                Text("\(theme.primaryTag.title) · \(theme.secondaryTag.title)")
                    .font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.9)
            .accessibilityElement(children: .combine)
            .accessibilityHint(theme.brief)
            .help(theme.brief)
            Spacer(minLength: 0)
            PawTool(icon: "arrow.triangle.2.circlepath", label: "换个走秀主题", size: 32) {
                stopRunway()
                themeOffset += 1
            }
            Button { startRunwayShow() } label: {
                Label(runwayRunning ? "走秀中" : "走秀", systemImage: "figure.walk")
                    .fixedSize()
            }
            .buttonStyle(PawPrimaryButtonStyle(tint: PawTheme.mint))
            .disabled(runwayRunning)
            .help("按「\(theme.title)」走秀并评分")
        }
        .padding(.vertical, 2)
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
                Text("桌面上有 \(state.assignedSlots.count) 只伙伴，选一套主题让大家一起换装。")
                    .font(.system(size: 11))
                    .foregroundStyle(PawTheme.muted)
                Spacer()
            }
            .padding(.horizontal, 4)

            ForEach(SquadWardrobeTheme.all) { theme in
                Button {
                    PawHaptics.press()
                    stopRunway()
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
                        Text("全队换装")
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
        .pawHint(active && removable ? "\(description) · 再点一次脱下" : description)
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

    // MARK: - Interactive Gameplay Actions
    private func stopRunway() {
        runwayTask?.cancel()
        runwayRunning = false
        runwayResult = nil
        reactionBubble = nil
    }

    private func applyLook(_ look: PetWardrobe) {
        stopRunway()
        state.updateWardrobe(look, for: selectedMember)
        let reactPose: MeadowBaseAction = look.isEmpty ? .idle : (mirrorAction == .nap ? .idle : .tap)
        triggerReaction(for: look, action: reactPose)
    }

    private func triggerReaction(for look: PetWardrobe, action: MeadowBaseAction) {
        mirrorAction = action
        mirrorActionNonce &+= 1
        reactionTask?.cancel()
        withAnimation(reduced ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
            if selectedRecord?.isGecko == true {
                reactionBubble = look.isEmpty ? "芒果伸了个懒腰，晒晒小斑点。" : "芒果眨了眨眼，摆好了拍照姿势。"
            } else {
                reactionBubble = look.reactionLine(petName: selectedName, isDog: selectedIsDog)
            }
        }
        reactionTask = Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.25)) { reactionBubble = nil }
        }
    }

    private func startRunwayShow() {
        guard !runwayRunning else { return }
        PawHaptics.press()
        reactionTask?.cancel()
        runwayRunning = true
        runwayResult = nil
        mirrorAction = .walk
        mirrorActionNonce &+= 1
        withAnimation(reduced ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
            reactionBubble = "\(selectedName)正在草坪 T 台自信走秀…"
        }
        let currentLook = currentWardrobe
        let theme = activeTheme
        let petName = selectedName

        runwayTask?.cancel()
        runwayTask = Task {
            try? await Task.sleep(nanoseconds: 1_550_000_000)
            guard !Task.isCancelled else { return }
            mirrorAction = .tap
            mirrorActionNonce &+= 1
            if !state.quiet {
                _ = state.onVoiceAudition?(state.voicePet(for: selectedMember))
            }
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard !Task.isCancelled else { return }
            let evaluated = RunwayResult.evaluate(wardrobe: currentLook, theme: theme, petName: petName)
            state.earnStylePoints(evaluated.pointsEarned)
            PawHaptics.press()
            withAnimation(reduced ? nil : .spring(response: 0.34, dampingFraction: 0.76)) {
                runwayRunning = false
                reactionBubble = nil
                runwayResult = evaluated
            }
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
            ("\(selectedName) · 爪爪定妆照" as NSString).draw(at: NSPoint(x: 56, y: H - 90), withAttributes: titleAttr)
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
            state.showToast("定妆照生成失败，请重试。")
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
                    let status = copied ? "已复制并保存到桌面" : "已保存到桌面"
                    state.showToast("\(status)「\(file.lastPathComponent)」")
                    return
                } catch CocoaError.fileWriteFileExists { number += 1 }
            }
        } catch {
            state.showToast((copied ? "定妆照已复制，保存失败" : "定妆照保存失败") + " · " + error.localizedDescription)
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

private struct WardrobeThumbnail: View {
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
