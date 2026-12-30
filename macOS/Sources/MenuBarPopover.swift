import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var state: AppState
    @PawViewState private var hoveredAction: String?

    var body: some View {
        VStack(spacing: 11) {
            header
            companions
            NeuSegmentedPicker(
                items: PawPlacement.allCases,
                selection: Binding(
                    get: { PawPlacement(rawValue: state.corner) ?? .follow },
                    set: { state.onSetCorner?($0.rawValue) }
                ),
                title: { $0.title }, icon: { $0.icon },
                compact: true, floatingGlass: true, labels: .selected
            )
            .accessibilityLabel(PawL10n.tr("桌面位置", "Desktop placement"))
            playBar
            focus
            inboxEntry
            footer
        }
        .foregroundStyle(PawTheme.ink)
        .padding(15)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .background(PawAtmosphericCanvas())
        .onDisappear { hoveredAction = nil }
    }

    private var header: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.compactRosterTitle)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(1).truncationMode(.middle)
                    .help(state.rosterTitle)
                HStack(spacing: 5) {
                    Circle().fill(state.desktopHidden ? PawTheme.muted : PawTheme.mint)
                        .frame(width: 6, height: 6).accessibilityHidden(true)
                    Text(hoveredAction ?? status)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(hoveredAction == nil ? PawTheme.muted : PawTheme.accentPressed)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            .padding(.leading, 4)
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                PawTool(icon: state.hasSquad ? "person.2" : "arrow.left.arrow.right",
                        label: state.hasSquad ? PawL10n.tr("编辑桌面小队", "Edit Desktop Squad") : PawL10n.tr("立即换班", "Shift Now"),
                        selected: state.isShifting) {
                    state.onDismissPopover?()
                    state.shiftToNext()
                }
                PawTool(icon: state.desktopHidden ? "eye.slash" : "eye",
                        label: state.desktopHidden ? PawL10n.tr("显示桌宠", "Show Pets") : PawL10n.tr("隐藏桌宠", "Hide Pets"),
                        selected: state.desktopHidden) {
                    state.onToggleHidden?()
                }
                PawTool(icon: state.quiet ? "speaker.slash" : "speaker.wave.2",
                        label: state.quiet ? PawL10n.tr("开启调音量时的叫声", "Enable Volume Chirp") : PawL10n.tr("关闭调音量时的叫声", "Mute Volume Chirp")) {
                    state.onToggleQuiet?()
                }
            }
            .padding(4)
            .pawGlass(in: Capsule())
        }
    }

    private var status: String {
        if state.desktopHidden { return PawL10n.tr("桌宠已隐藏", "Pets Hidden") }
        if !state.loadingIDs.isEmpty { return PawL10n.tr("正在载入动作…", "Loading poses…") }
        if state.isShifting { return PawL10n.tr("正在换班…", "Shifting…") }
        if state.activeToy != .none { return PawL10n.tr("\(state.activeToy.title) · Esc 收起", "\(state.activeToy.title) · Esc to stop") }
        if state.isFocusing { return PawL10n.tr("专注陪伴中", "Focusing together") }
        if !state.shiftNextText.isEmpty && !state.hasSquad { return state.shiftNextText }
        return PawL10n.tr("⌥P 快捷玩耍", "⌥P Quick Play")
    }

    // Keep the house residents, a personal pet and the trio shortcut on one
    // row. Larger libraries can scroll after the first two rows.
    private var companions: some View {
        let members = state.companionMembers
        let count = members.count + 1
        let columns = count > 7 ? min(6, (count + 1) / 2) : count
        let diameter: CGFloat = columns == 7 ? 38 : 44
        return ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: columns), spacing: 4) {
                ForEach(members) { member in
                    let record = member.customID.flatMap { state.record(for: $0) }
                    let name = record?.name ?? member.builtinPet?.name ?? PawL10n.tr("伙伴", "Pet")
                    let only = state.roster.members == [member]
                    let shown = state.isInRoster(member) && !state.roster.isBuiltInTrio
                    Button {
                        PawHaptics.tick()
                        if state.desktopHidden { state.onToggleHidden?() }
                        guard !only else { return }
                        state.selectSingle(member)
                        if state.shiftAnimateOnSwitch { state.onDismissPopover?() }
                    } label: {
                        PetAvatarView(member: member, record: record, size: diameter - 6)
                            .frame(width: diameter, height: diameter)
                            .overlay {
                                if shown {
                                    Circle().strokeBorder(only ? PawTheme.accent : PawTheme.mint, lineWidth: 2)
                                }
                            }
                    }
                    .buttonStyle(PawToolStyle())
                    .pawHint(only && !state.desktopHidden ? PawL10n.tr("\(name)正在出场", "\(name) is on the desktop") : PawL10n.tr("只让\(name)出场", "Show only \(name)"))
                    .accessibilityAddTraits(shown ? .isSelected : [])
                    .onHover { preview(name, hovering: $0) }
                }
                PawTool(icon: "person.3.fill", label: PawL10n.tr("小白、66、饭团一起出场", "Show Bai, 66 and Fantuan together"),
                        size: diameter, selected: state.roster.isBuiltInTrio) {
                    if state.desktopHidden { state.onToggleHidden?() }
                    if !state.roster.isBuiltInTrio { state.selectTrio() }
                }
                .onHover { preview(PawL10n.tr("内置三只一起出场", "Show all three pets"), hovering: $0) }
            }
            .padding(.vertical, (44 - diameter) / 2)
        }
        .frame(height: count > columns ? 92 : 44)
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityLabel(PawL10n.tr("选择桌面伙伴", "Choose desktop pets"))
    }

    private func preview(_ title: String, hovering: Bool) {
        if hovering { hoveredAction = title }
        else if hoveredAction == title { hoveredAction = nil }
    }

    private var playBar: some View {
        HStack(spacing: 5) {
            PawTool(icon: "hand.wave", label: PawL10n.tr("打招呼", "Greet"), size: 40) {
                PawHaptics.press()
                state.onGreet?()
                state.onDismissPopover?()
            }
            .onHover { preview(PawL10n.tr("打招呼", "Greet"), hovering: $0) }
            ForEach([PhotoActivity.petting, .snack], id: \.rawValue) { activity in
                PawTool(icon: activity.icon, label: activity.title, size: 40) {
                    PawHaptics.press()
                    state.triggerActivity(activity)
                    state.onDismissPopover?()
                }
                .onHover { preview(activity.title, hovering: $0) }
            }
            NeuGrooveDivider(vertical: true).frame(height: 21)
            ForEach(ActiveToy.choices, id: \.self) { toy in
                let active = state.activeToy == toy
                let label = active ? PawL10n.tr("停止\(toy.title)", "Stop \(toy.title)") : toy.title
                PawTool(icon: active ? "stop.fill" : toy.icon, label: label, size: 40,
                        selected: active, tint: PawTheme.mint) {
                    PawHaptics.press()
                    state.playOrStop(toy)
                    state.onDismissPopover?()
                }
                .onHover { preview(label, hovering: $0) }
                .accessibilityIdentifier("menu.toy.\(toy)")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .pawGlass(in: Capsule())
    }

    private var focus: some View {
        VStack(spacing: 5) {
            Button {
                state.onDismissPopover?()
                state.onOpenMainWindow?(.focus)
            } label: {
                HStack(spacing: 6) {
                    Label(PawTab.focus.title, systemImage: PawTab.focus.icon)
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Text(PawL10n.tr("今日 \(state.todayStats.minutes) 分钟 · 互动 \(state.todayStats.playCount) 次",
                                    "Today \(state.todayStats.minutes)m · \(state.todayStats.playCount) plays"))
                        .font(.system(size: 11.5).monospacedDigit())
                        .foregroundStyle(PawTheme.muted)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                }
                .padding(.horizontal, 11).frame(height: 28)
            }
            .buttonStyle(PawToolStyle())
            .help(PawL10n.tr("查看专注计时和本周趋势", "View focus timer and weekly stats"))
            HStack(spacing: 2) {
                if let timer = state.activeFocus {
                    Text(state.focusClockText)
                        .font(.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(timer.paused ? PawTheme.muted : PawTheme.mint)
                        .padding(.leading, 8)
                    Text(timer.paused ? PawL10n.tr("已暂停", "Paused") : PawL10n.tr("专注中", "Focusing"))
                        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                        .padding(.leading, 5)
                    Spacer(minLength: 0)
                    PawTool(icon: timer.paused ? "play.fill" : "pause.fill",
                            label: timer.paused ? PawL10n.tr("继续专注", "Resume Focus") : PawL10n.tr("暂停专注", "Pause Focus"), size: 34) {
                        state.onToggleFocus?()
                    }
                    PawTool(icon: "stop.fill", label: PawL10n.tr("结束本轮专注", "End Focus Session"), size: 34) { state.onEndFocus?() }
                } else {
                    ForEach([15, 25, 45, 60], id: \.self) { minutes in
                        Button {
                            PawHaptics.press()
                            state.onStartFocus?(minutes)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "play.fill").font(.system(size: 9))
                                Text(PawL10n.tr("\(minutes) 分", "\(minutes)m")).font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                            }
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(PawToolStyle())
                        .pawHint(PawL10n.tr("开始 \(minutes) 分钟专注", "Start \(minutes)-minute focus"))
                        .accessibilityIdentifier("menu.focus.\(minutes)")
                    }
                }
            }
            .padding(4)
            .background(NeuInsetSurface(radius: 21, depth: 2.5))
        }
    }

    private var shortBridgeNotice: String {
        if state.pendingAskCount > 0 { return PawL10n.tr("\(state.pendingAskCount) 个待回复", "\(state.pendingAskCount) waiting") }
        if !state.receivers.isEmpty {
            return state.receivers.allSatisfy(\.isDesktopTask)
                ? "Codex · \(state.receivers.count)"
                : PawL10n.tr("\(state.receivers.count) 个助手", "\(state.receivers.count) agents")
        }
        if state.activeAgentCount > 0 { return PawL10n.tr("\(state.activeAgentCount) 个任务", "\(state.activeAgentCount) tasks") }
        if let note = state.meadowNote, !note.isDemo { return PawL10n.tr("有新消息", "New message") }
        return state.bridgeRunning ? PawL10n.tr("已开启本机连接", "Connected") : PawL10n.tr("去连接", "Connect")
    }

    private var inboxEntry: some View {
        HStack(spacing: 4) {
            Button {
                state.onDismissPopover?()
                state.openAIHub()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: state.pendingAskCount > 0 ? "questionmark.bubble.fill" : "sparkles")
                        .foregroundStyle(state.pendingAskCount > 0 ? PawTheme.accent : PawTheme.mint)
                    Text(PawL10n.tr("AI 互联", "AI Hub")).font(.system(size: 12.5, weight: .semibold)).fixedSize()
                    Spacer(minLength: 0)
                    Text(verbatim: shortBridgeNotice)
                        .font(.system(size: 11.5))
                        .foregroundStyle(state.pendingAskCount > 0 ? PawTheme.accent : PawTheme.muted)
                        .lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(PawTheme.muted)
                }
                .padding(.horizontal, 10).frame(height: 34)
            }
            .buttonStyle(PawToolStyle())
            .help(state.bridgeNotice)
            .accessibilityValue(state.bridgeNotice)
            PawTool(icon: "puzzlepiece.extension", label: PawL10n.tr("插件与打字陪伴", "Plugins & Typing"), size: 34) {
                state.onDismissPopover?()
                state.openPlugins()
            }
            if state.receivers.count == 1, let receiver = state.receivers.first, !state.bridgeQuiet {
                PawTool(icon: "pencil", label: receiver.isDesktopTask ?
                        PawL10n.tr("给「\(receiver.displayName)」补充指令", "Send follow-up to \(receiver.displayName)") :
                        PawL10n.tr("让桌宠传话给 \(receiver.displayName)", "Send message to \(receiver.displayName)"),
                        size: 34, selected: true) {
                    state.onDismissPopover?()
                    state.onComposeCommand?(receiver.id)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach([PawTab.home, .pets, .wardrobe, .stickers, .settings]) { tab in
                    PawTool(icon: tab.icon, label: tab == .home ? PawL10n.tr("打开爪爪小屋", "Open Pawside") : tab.title, size: 38) {
                        state.onDismissPopover?()
                        switch tab {
                        case .wardrobe: state.openWardrobe()
                        case .stickers:
                            state.openStickers()
                            state.onOpenMainWindow?(.stickers)
                        case .settings:
                            state.settingsTab = .desktop
                            state.onOpenMainWindow?(.settings)
                        default: state.onOpenMainWindow?(tab)
                        }
                    }
                    .onHover { preview(tab.title, hovering: $0) }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .pawGlass(in: Capsule())
            Spacer(minLength: 0)
            Menu {
                Button(PawL10n.tr("退出爪爪", "Quit Pawside"), role: .destructive) {
                    state.onDismissPopover?()
                    state.onQuit?()
                }
            } label: {
                Image(systemName: "power").font(.system(size: 16, weight: .medium))
                    .frame(width: 38, height: 38)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .pawHint(PawL10n.tr("退出爪爪", "Quit Pawside"))
            .padding(.trailing, 7)
        }
    }
}

@MainActor
final class MenuBarPopoverController: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let state: AppState

    var isShown: Bool { popover.isShown }

    init(state: AppState) {
        self.state = state
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let hosting = NSHostingController(rootView: MenuBarPopoverView(state: state))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting
    }

    func toggle(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func close() {
        if popover.isShown { popover.performClose(nil) }
    }
}
