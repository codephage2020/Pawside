import AppKit
import SwiftUI

struct PawHouseRootView: View {
    @ObservedObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var selection

    var body: some View {
        ZStack(alignment: .top) {
            if state.selectedTab != .home { PawAtmosphericCanvas() }
            activeFace
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(state.selectedTab)
                .transition(.opacity)

            // Equal side regions keep the navigation centred as badges appear.
            PawGlassGroup {
                HStack(spacing: 12) {
                    teamSelector.frame(maxWidth: .infinity, alignment: .leading)
                    navigation
                    windowTools.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)

            if let toast = state.toastText {
                VStack {
                    Spacer()
                    toastBanner(toast)
                        .frame(maxWidth: 580)
                        .padding(.bottom, state.selectedTab == .home ? 90 : 76)
                }
                .transition(reduced ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduced ? nil : .easeOut(duration: 0.18), value: state.toastText)
        .onChange(of: state.selectedTab) { _, page in
            if ![.pets, .wardrobe, .stickers].contains(page) { PetAvatarCache.shared.clearPreview() }
        }
        .onDisappear { PetAvatarCache.shared.clearPreview() }
        .sheet(isPresented: $state.showMaker) {
            PawMakerView(state: state, maker: state.maker)
                .interactiveDismissDisabled()
        }
    }

    private var navigation: some View {
        HStack(spacing: 2) {
            ForEach(Array(PawTab.allCases.enumerated()), id: \.element) { index, tab in
                let selected = state.selectedTab == tab
                let timing = tab == .focus && !selected && state.activeFocus != nil
                Button {
                    guard !selected else { return }
                    PawHaptics.tick()
                    state.selectTab(tab)
                } label: {
                    VStack(spacing: 1) {
                        Image(systemName: timing && !state.isFocusing ? "pause.circle" : tab.icon)
                            .symbolVariant(selected ? .fill : .none)
                            .font(.system(size: timing ? 13 : 18, weight: selected ? .semibold : .medium))
                        if timing {
                            Text(state.focusClockText)
                                .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.85)
                        }
                    }
                    .foregroundStyle(selected ? PawTheme.accent : timing ? PawTheme.mint : PawTheme.ink)
                    .frame(width: 56, height: 36)
                    .background {
                        if selected {
                            Capsule().fill(PawTheme.glassSelection)
                                .overlay(Capsule().strokeBorder(PawTheme.glassEdge, lineWidth: 0.8))
                                .shadow(color: PawTheme.glassShade, radius: 3, y: 1.5)
                                .matchedGeometryEffect(id: "tab", in: selection)
                        }
                    }
                }
                .buttonStyle(PawToolStyle())
                .pawHint(tab.title, shortcut: "⌘\(index + 1)", style: .floating)
                .accessibilityIdentifier("house.tab.\(tab.rawValue)")
                .accessibilityValue(timing ? (state.isFocusing ? PawL10n.tr("剩余 ", "Remaining ") : PawL10n.tr("已暂停，剩余 ", "Paused, remaining ")) + state.focusClockText : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(5)
        .pawGlass(in: Capsule(), scenic: state.selectedTab == .home)
        .animation(reduced ? nil : .easeOut(duration: 0.19), value: state.selectedTab)
    }

    private var teamSelector: some View {
        Button {
            PawHaptics.tick()
            state.showSquadPopover.toggle()
        } label: {
            HStack(spacing: 7) {
                HStack(spacing: -10) {
                    ForEach(Array(state.assignedSlots.prefix(3)), id: \.member) { slot in
                        PetAvatarView(member: slot.member, record: slot.record, size: 32)
                            .background(PawTheme.solid, in: Circle())
                    }
                }
                Text(state.hasSquad ? PawL10n.tr("\(state.roster.members.count) 只", "\(state.roster.members.count) pets") : state.rosterTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10.5, weight: .bold))
            }
            .foregroundStyle(PawTheme.ink)
            .padding(.leading, 6).padding(.trailing, 14)
            .frame(height: 44)
        }
        .buttonStyle(PawToolStyle())
        .pawGlass(in: Capsule(), interactive: true, scenic: state.selectedTab == .home)
        .pawHint(PawL10n.tr("编辑桌面小队 · \(state.rosterTitle)", "Edit Squad · \(state.rosterTitle)"))
        .accessibilityIdentifier("house.team")
        .popover(isPresented: $state.showSquadPopover, arrowEdge: .bottom) {
            SquadPickerPopoverView(state: state) { state.showSquadPopover = false }
        }
    }

    private var windowTools: some View {
        HStack(spacing: 2) {
            PawMakerButton(state: state, maker: state.maker)
            Button { state.openAIHub() } label: {
                Image(systemName: state.pendingAskCount > 0 ? "questionmark.bubble.fill" :
                        (state.receivers.isEmpty ? "sparkles" : "paperplane.fill"))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(state.pendingAskCount > 0 ? PawTheme.accent : PawTheme.mint)
                    .frame(width: 36, height: 36)
                    .overlay(alignment: .topTrailing) {
                        if state.pendingAskCount > 0 {
                            Text(state.pendingAskCount > 9 ? "9+" : "\(state.pendingAskCount)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(PawTheme.onAccent)
                                .padding(.horizontal, 3).frame(minWidth: 15, minHeight: 15)
                                .background(PawTheme.accent, in: Capsule())
                                .offset(x: 2, y: -1)
                        } else if state.activeAgentCount > 0 {
                            Circle().fill(PawTheme.mint)
                                .overlay(Circle().strokeBorder(PawTheme.solid, lineWidth: 1))
                                .frame(width: 9, height: 9).padding(2)
                        }
                    }
            }
            .buttonStyle(PawToolStyle())
            .pawHint(PawL10n.tr("AI 互联 · \(state.bridgeNotice)", "AI Hub · \(state.bridgeNotice)"), shortcut: "⇧⌘A")
            .accessibilityIdentifier("house.inbox")
            PawTool(icon: state.desktopHidden ? "eye.slash" : "eye",
                    label: state.desktopHidden ? PawL10n.tr("显示桌宠", "Show Pets") : PawL10n.tr("隐藏桌宠", "Hide Pets"),
                    selected: state.desktopHidden) {
                PawHaptics.tick()
                state.onToggleHidden?()
            }
        }
        .fixedSize()
        .padding(.horizontal, 5)
        .frame(height: 44)
        .pawGlass(in: Capsule(), scenic: state.selectedTab == .home)
    }

    @ViewBuilder
    private var activeFace: some View {
        switch state.selectedTab {
        case .home:
            PawHomeView(state: state)
        case .pets:
            PawPetsView(state: state)
        case .wardrobe:
            PawWardrobeView(state: state)
        case .stickers:
            PawStickerView(state: state)
        case .focus:
            PawFocusView(state: state)
        case .settings:
            PawSettingsView(state: state)
        }
    }

    private func toastBanner(_ text: String) -> some View {
        HStack(spacing: 10) {
            NeuLED(active: true, color: state.toastError ? PawTheme.danger : PawTheme.mint, size: 8)
            Text(text)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(PawTheme.ink)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .pawGlass(in: Capsule())
    }
}

// MARK: - Team picker
struct SquadPickerPopoverView: View {
    @ObservedObject var state: AppState
    var dismiss: () -> Void

    var body: some View {
        ZStack {
            PawAtmosphericCanvas()
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(PawL10n.tr("桌面小队 · \(state.roster.members.count)", "Desktop Squad · \(state.roster.members.count)"))
                        .font(.system(size: 15, weight: .bold)).foregroundStyle(PawTheme.ink)
                    Spacer()
                    Button(PawL10n.tr("内置三只", "Built-in Trio")) {
                        if state.desktopHidden { state.onToggleHidden?() }
                        state.selectTrio()
                    }
                    .buttonStyle(PawSoftButtonStyle(active: state.roster.isBuiltInTrio, compact: true))
                }

                ScrollView {
                    VStack(spacing: 8) {

                        if !state.customRecords.isEmpty {
                            sectionTag(PawL10n.tr("我的毛孩子", "My Pets"))
                            ForEach(state.customRecords, id: \.id) { record in
                                squadRow(member: .custom(id: record.id), record: record, title: record.name, subtitle: record.speciesTitle)
                            }
                        }
                        sectionTag(PawL10n.tr("内置示例", "Built-in"))
                        ForEach(Pet.allCases, id: \.rawValue) { pet in
                            let member = RosterMember.builtin(pet)
                            squadRow(member: member, record: nil, title: pet.name, subtitle: pet.breed)
                        }
                    }
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                }
                .frame(height: min(382, CGFloat(state.companionMembers.count) * 56 + 48))
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(16)
        }
        .frame(width: 336)
    }

    private func sectionTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(PawTheme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
    }

    private func squadRow(member: RosterMember, record: PetRecord?, title: String, subtitle: String) -> some View {
        let joined = state.isInRoster(member)
        let only = joined && !state.hasSquad
        let label = only ? (state.desktopHidden ? PawL10n.tr("显示\(title)", "Show \(title)") : PawL10n.tr("\(title)正在出场", "\(title) is on the desktop")) :
            (joined ? PawL10n.tr("将\(title)移出小队", "Remove \(title) from the squad") : PawL10n.tr("将\(title)加入小队", "Add \(title) to the squad"))
        let row = HStack(spacing: 10) {
            PetAvatarView(member: member, record: record, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    .foregroundStyle(PawTheme.ink)
                Text(subtitle).font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
            }
            Spacer(minLength: 0)
            Image(systemName: only ? (state.desktopHidden ? "eye.slash" : "checkmark.circle.fill") :
                    joined ? "person.badge.minus" : "person.badge.plus")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(joined ? PawTheme.mint : PawTheme.muted)
        }
        .padding(.leading, 6).padding(.trailing, 10)
        .frame(height: 48).contentShape(Capsule())

        return HStack(spacing: 6) {
            if only && !state.desktopHidden {
                row.accessibilityElement(children: .ignore).pawHint(label).accessibilityAddTraits(.isSelected)
            } else {
                Button {
                    if only { state.onToggleHidden?() } else { state.toggleSquadMember(member) }
                } label: { row }
                .buttonStyle(PawToolStyle())
                .accessibilityAddTraits(joined ? .isSelected : [])
                .pawHint(label)
            }
            NeuGrooveDivider(vertical: true).frame(height: 22)
            PawTool(icon: "desktopcomputer", label: PawL10n.tr("只让\(title)出场", "Show only \(title)"), size: 34, selected: only) {
                if !only || state.desktopHidden { state.shiftTo(member) }
                dismiss()
            }
        }
        .padding(.trailing, 6)
        .background(Capsule().fill(joined ? PawTheme.mintSoft : PawTheme.card))
    }
}

@MainActor
final class PawHouseWindowController: NSObject, NSWindowDelegate {
    let window: StudioWindow
    private let state: AppState

    init(state: AppState) {
        self.state = state
        let screenSize = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1280, height: 800)
        let rect = NSRect(x: 0, y: 0, width: min(1000, screenSize.width - 40), height: min(688, screenSize.height - 40))
        window = StudioWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        super.init()
        state.houseWindow = window
        window.title = PawL10n.tr("爪爪", "Pawside")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 840, height: 580)
        window.maxSize = NSSize(width: 1440, height: 980)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.delegate = self
        window.center()
        let hosting = NSHostingController(rootView: PawHouseRootView(state: state))
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(rect.size)
        window.center()
        if !PetRecord.testing {
            _ = window.setFrameAutosaveName("PawHouseWindowV4GlassNeu")
        }
        window.escape = { [weak self] in self?.handleEscape() ?? false }
        window.shortcut = { [weak self] event in
            self?.handleShortcut(event) ?? false
        }
    }

    func show(tab: PawTab? = nil) {
        if let tab { state.selectTab(tab) }
        state.refreshRecords()
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        if #available(macOS 14.0, *) { NSApp.activate() }
        else { NSApp.activate(ignoringOtherApps: false) }
    }

    // Dismiss one interaction at a time. Command-W still closes the window directly.
    private func handleEscape() -> Bool {
        if state.showSquadPopover {
            state.showSquadPopover = false
            return true
        }
        if state.cancelStickerEditing() { return true }
        if window.firstResponder is NSTextView {
            window.makeFirstResponder(nil)
            return true
        }
        if state.activeToy != .none {
            state.toggleToy(.none)
            return true
        }
        return false
    }

    private func handleShortcut(_ event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if mods == .command {
            switch key {
            case "1", "2", "3", "4", "5", "6":
                guard let key, let number = Int(key), PawTab.allCases.indices.contains(number - 1) else { return false }
                state.selectTab(PawTab.allCases[number - 1])
                return true
            case ",":
                state.settingsTab = .desktop
                state.selectTab(.settings)
                return true
            case "n":
                guard window.attachedSheet == nil else { return false }
                state.chooseCreatorPhotos()
                return true
            case "m": window.performMiniaturize(nil); return true
            default: break
            }
        }
        if mods == [.command, .shift] {
            if key == "s" { state.selectTab(.stickers); return true }
            if key == "a" { state.openAIHub(); return true }
        }
        return false
    }
}
