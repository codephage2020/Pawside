import AppKit
import SwiftUI
import UniformTypeIdentifiers

private struct OptionChoice: Identifiable, Hashable {
    let id: Int
    let title: String
}

private extension SettingsTab {
    var shortTitle: String {
        switch self {
        case .desktop: return PawL10n.tr("桌面", "Desktop")
        case .ai, .plugins, .maker: return title
        }
    }

    var icon: String {
        switch self {
        case .desktop: return "macwindow"
        case .ai: return "sparkles"
        case .plugins: return "puzzlepiece.extension"
        case .maker: return "photo.badge.plus"
        }
    }
}

struct PawSettingsView: View {
    @ObservedObject var state: AppState

    private var sizeOptions: [OptionChoice] {
        [
            OptionChoice(id: 1, title: PawL10n.tr("迷你", "Mini")),
            OptionChoice(id: 0, title: PawL10n.tr("适中", "Medium")),
            OptionChoice(id: 2, title: PawL10n.tr("放大", "Large"))
        ]
    }
    private var tempoOptions: [OptionChoice] {
        PhotoTempo.allCases.sorted { $0.factor > $1.factor }
            .map { OptionChoice(id: $0.rawValue, title: $0.title) }
    }
    private var shiftAutoOptions: [OptionChoice] {
        [
            OptionChoice(id: 0, title: PawL10n.tr("关闭", "Off")),
            OptionChoice(id: 15, title: PawL10n.tr("15分钟", "15m")),
            OptionChoice(id: 30, title: PawL10n.tr("30分钟", "30m")),
            OptionChoice(id: 60, title: PawL10n.tr("1小时", "1h")),
            OptionChoice(id: 120, title: PawL10n.tr("2小时", "2h"))
        ]
    }

    var body: some View {
        ScrollViewReader { reader in
            content
                .onChange(of: state.settingsTab) { _, _ in reader.scrollTo("settings-top", anchor: .top) }
                .onChange(of: state.inboxVisit) { _, _ in reader.scrollTo("settings-top", anchor: .top) }
        }
    }

    private var content: some View {
        GeometryReader { proxy in
            settings(height: proxy.size.height)
        }
    }

    private func settings(height: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                settingsHeader
                switch state.settingsTab {
                case .desktop: desktopPreferences(height: height)
                case .ai:
                    if let hub = state.bridgeHub {
                        PawAIHubView(state: state, hub: hub)
                    } else {
                        PawCard(padding: 20, radius: 22, inset: true) {
                            Text(PawL10n.tr("AI 互联服务正在初始化…", "Starting AI Hub…"))
                                .font(.system(size: 13))
                                .foregroundStyle(PawTheme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                case .maker: PawMakerSettings(state: state, maker: state.maker)
                case .plugins:
                    if let hub = state.bridgeHub {
                        PawPluginsView(state: state, hub: hub, plugins: hub.plugins)
                    } else {
                        ProgressView(PawL10n.tr("正在载入插件…", "Loading plugins…"))
                    }
                }
            }
            .frame(maxWidth: state.settingsTab == .desktop ? 1080 : .infinity)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 26)
            .padding(.top, 78)
            .padding(.bottom, state.settingsTab == .desktop ? 20 : 28)
            .id("settings-top")
        }
        .background(Color.clear)
    }

    private var settingsHeader: some View {
        HStack(spacing: 12) {
            NeuSegmentedPicker(
                items: SettingsTab.allCases, selection: $state.settingsTab,
                title: { $0.shortTitle }, icon: { $0.icon },
                floatingGlass: true, labels: .selected, hint: { $0.title }
            )
            .frame(width: 396)
            Spacer(minLength: 0)
            if state.settingsTab == .desktop {
                Label(settingsHint, systemImage: "keyboard")
            } else {
                Text(settingsHint)
            }
        }
        .frame(height: 42)
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(PawTheme.muted)
    }

    private var settingsHint: String {
        switch state.settingsTab {
        case .desktop: return PawL10n.tr("⌥P 玩耍  ·  Esc 收起玩具", "⌥P Play  ·  Esc Put away")
        case .ai: return PawL10n.tr("让毛孩子捎来进度、提问和输入提示", "Let your pet relay AI progress, questions and hints")
        case .plugins: return PawL10n.tr("选择应用，安排毛孩子的小动作", "Pick apps and assign companion actions")
        case .maker: return PawL10n.tr("用照片制作 48 帧桌宠", "Turn pet photos into a 48-frame desktop companion")
        }
    }

    // MARK: - Desktop

    private var typingSubtitle: String {
        if let plugins = state.bridgeHub?.plugins, plugins.linkedTypingOnly {
            return plugins.hasTypingBindings
                ? PawL10n.tr("仅响应「插件」中设了打字动作的应用", "Only in apps with typing actions")
                : PawL10n.tr("在「插件」中选择应用并设置打字动作", "Set typing actions in Plugins")
        }
        return PawL10n.tr("按键计数与定位仅在本机，输入留在原应用", "Key counts and positions stay on this Mac")
    }

    private func desktopPreferences(height: CGFloat) -> some View {
        // Reserve the two toolbars, glass margins and bottom inset.
        let columnHeight = max(358, min(480, height - 190))
        return HStack(alignment: .top, spacing: 16) {
            PawCard(padding: 16, radius: 26) {
                desktopChoices
                    .frame(maxWidth: .infinity, minHeight: columnHeight)
            }
            PawCard(padding: 16, radius: 26) {
                interactionSwitches
                    .frame(maxWidth: .infinity, minHeight: columnHeight)
            }
        }
    }

    private var desktopChoices: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(PawL10n.tr("停靠位置", "Placement"))
                NeuSegmentedPicker(
                    items: PawPlacement.allCases,
                    selection: Binding(
                        get: { PawPlacement(rawValue: state.corner) ?? .follow },
                        set: { state.onSetCorner?($0.rawValue) }
                    ),
                    title: { $0.title }, icon: { $0.icon }, compact: true, labels: .selected
                )
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 6) {
                Text(PawL10n.tr("宠物大小", "Pet Size"))
                NeuSegmentedPicker(
                    items: sizeOptions,
                    selection: Binding(
                        get: { sizeOptions.first { $0.id == state.size } ?? sizeOptions[1] },
                        set: { state.onSetSize?($0.id) }
                    ),
                    title: { $0.title }, compact: true
                )
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 6) {
                Text(PawL10n.tr("动作速度", "Motion Tempo"))
                NeuSegmentedPicker(
                    items: tempoOptions,
                    selection: Binding(
                        get: { OptionChoice(id: state.tempo.rawValue, title: state.tempo.title) },
                        set: { if let tempo = PhotoTempo(rawValue: $0.id) { state.onSetTempo?(tempo) } }
                    ),
                    title: { $0.title }, compact: true
                )
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(PawL10n.tr("换班动作", "Shift Style"))
                    Spacer(minLength: 0)
                    PawTool(
                        icon: state.hasSquad ? "person.2" : "arrow.left.arrow.right",
                        label: state.hasSquad ? PawL10n.tr("编辑小队", "Edit Squad") :
                            state.isShifting ? PawL10n.tr("换班中", "Shifting") : PawL10n.tr("立即换班", "Shift Now"),
                        size: 30, selected: state.isShifting
                    ) { state.shiftToNext() }
                    .pawGlass(in: Circle())
                }
                NeuSegmentedPicker(
                    items: ShiftStyle.allCases,
                    selection: Binding(get: { state.shiftStyle }, set: { state.onSetShiftStyle?($0) }),
                    title: { $0.shortTitle }, icon: { $0.icon }, compact: true, labels: .selected
                )
                .help(state.shiftStyle.subtitle)
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(PawL10n.tr("自动换班", "Auto Shift"))
                    Spacer(minLength: 0)
                    if state.hasSquad {
                        Text(PawL10n.tr("小队同屏时暂停", "Paused in squad mode"))
                            .font(.system(size: 12))
                            .foregroundStyle(PawTheme.muted)
                    } else if state.shiftAutoMinutes > 0 && !state.shiftNextText.isEmpty {
                        Label(state.shiftNextText, systemImage: "clock")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PawTheme.mint)
                    }
                }
                NeuSegmentedPicker(
                    items: shiftAutoOptions,
                    selection: Binding(
                        get: { shiftAutoOptions.first { $0.id == state.shiftAutoMinutes } ?? shiftAutoOptions[0] },
                        set: { state.onSetShiftAutoMinutes?($0.id) }
                    ),
                    title: { $0.title }, compact: true
                )
            }
            Spacer(minLength: 8)
            VStack(alignment: .leading, spacing: 6) {
                Text(PawL10n.tr("界面语言 · Language", "Language · 界面语言"))
                NeuSegmentedPicker(
                    items: PawLanguage.allCases,
                    selection: Binding(
                        get: { state.language },
                        set: { state.setLanguage($0) }
                    ),
                    title: { $0.title }, compact: true
                )
            }
        }
        .font(.system(size: 13.5, weight: .semibold))
        .foregroundStyle(PawTheme.ink)
    }

    private var interactionSwitches: some View {
        let lead = state.assignedSlots.first
        return VStack(spacing: 0) {
            toggleRow(
                PawL10n.tr("高帧率跟随", "High-Refresh Follow"), icon: "speedometer",
                subtitle: state.highFrameRate
                    ? PawL10n.tr("快速跟随最高 120 Hz，静止时自动降帧", "Up to 120 Hz, slower when idle")
                    : PawL10n.tr("跟随最高 60 Hz，静止时自动降帧", "Up to 60 Hz, slower when idle"),
                hint: PawL10n.tr("高刷新率屏幕上快速跟随最高 120 Hz。低电量、设备过热或减少动态效果时最高 60 Hz。宠物绘制最高 60 帧/秒。",
                                 "Updates position up to 120 Hz on ProMotion displays, throttles to 60 Hz in Low Power Mode or Reduce Motion."),
                isOn: Binding(get: { state.highFrameRate }, set: { state.onSetHighFrameRate?($0) })
            )
            toggleRow(
                PawL10n.tr("动作扩帧", "60-Frame Artwork"), icon: "photo.stack",
                subtitle: state.expandedMotion
                    ? PawL10n.tr("三只伙伴各 60 张，走跑转身更细腻", "60 frames for smoother movement")
                    : PawL10n.tr("每只 48 张，开启后增加 12 张原画", "Add 12 frames to the original 48"),
                hint: PawL10n.tr("小白、66、饭团各增加 4 张走路、4 张跑步和 4 张转身原画。保持原有步频，60 Hz 屏幕也可用。",
                                 "Adds 4 walk, 4 run, and 4 turn frames for Bai, 66, and Fantuan. Works on 60 Hz displays too."),
                isOn: Binding(get: { state.expandedMotion }, set: { state.onSetExpandedMotion?($0) })
            )
            Divider()
            toggleRow(
                PawL10n.tr("爪爪指针", "Paw Cursor"), icon: "pawprint",
                subtitle: state.pawCursorUnavailable && state.pawCursorEnabled
                    ? PawL10n.tr("光标主题暂时不可用，请关闭后重试", "Turn the cursor theme off and try again")
                    : state.desktopHidden && state.pawCursorEnabled
                        ? PawL10n.tr("显示桌宠时恢复整套光标", "Restores custom cursor when pets are visible")
                        : PawL10n.tr("随领队更换箭头、文字、链接、拖放和缩放等光标", "Replaces system cursors to match the lead pet"),
                hint: PawL10n.tr("实验功能。系统按操作切换爪爪图案。普通箭头用左上尖端点击，文字和十字光标对准中心。关闭、隐藏桌宠或退出时还原。",
                                 "Experimental. Adapts arrow, text, link, drag and resize cursors. Restores system cursor when off or hidden."),
                preview: PawCursorStyle(lead).cursor?.image,
                isOn: Binding(get: { state.pawCursorEnabled }, set: { state.onSetPawCursor?($0) })
            )
            toggleRow(
                PawL10n.tr("白色描边", "White Outline"), icon: "square.on.circle",
                isOn: Binding(get: { state.outlined }, set: { _ in state.onToggleOutline?() })
            )
            Divider()
            toggleRow(
                PawL10n.tr("打字时拍键盘", "Typing Companion"), icon: "keyboard", subtitle: typingSubtitle,
                hint: PawL10n.tr("按键次数与点击位置只在本机内存中使用。授权辅助功能后，还会读取输入区域和光标位置。输入内容留在原应用。",
                                 "Key counts and click positions stay in memory on this Mac. Accessibility access also lets Pawside locate the text field and caret. Your text stays in the app you use."),
                isOn: Binding(get: { state.keyboardEnabled }, set: { _ in state.onToggleKeyboard?() })
            )
            toggleRow(
                PawL10n.tr("按住 ⌥ 与桌宠互动", "Hold ⌥ to Interact"), icon: "hand.tap",
                subtitle: PawL10n.tr("左键摸摸头，右键换班或选玩具", "Left-click to pet, right-click for shift or toys"),
                isOn: Binding(get: { state.optionTouchEnabled }, set: { _ in state.onToggleOptionTouch?() })
            )
            toggleRow(
                PawL10n.tr("滚动时翻跟头", "Tumble on Scroll"), icon: "arrow.triangle.2.circlepath",
                isOn: Binding(get: { state.allowPhotoSpin }, set: { _ in state.onToggleSpin?() })
            )
            toggleRow(
                PawL10n.tr("调节音量时叫一声", "Chirp on Volume Change"), icon: "speaker.wave.2",
                isOn: Binding(get: { !state.quiet }, set: { _ in state.onToggleQuiet?() })
            )
            Divider()
            toggleRow(
                PawL10n.tr("切换单只宠物时播放换班动画", "Animate Single-Pet Shift"), icon: "arrow.left.arrow.right",
                isOn: Binding(get: { state.shiftAnimateOnSwitch }, set: { _ in state.onToggleShiftAnimate?() })
            )
            toggleRow(
                PawL10n.tr("换班时播放叫声", "Play Sound on Shift"), icon: "waveform",
                subtitle: PawL10n.tr("专注期间自动静音", "Automatically muted during Focus"),
                isOn: Binding(get: { state.shiftSoundEnabled }, set: { _ in state.onToggleShiftSound?() })
            )
        }
    }

    private func toggleRow(
        _ title: String, icon: String, subtitle: String? = nil, hint: String? = nil,
        preview: NSImage? = nil, isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 10) {
                Group {
                    if let preview {
                        Image(nsImage: preview).resizable().scaledToFit()
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(isOn.wrappedValue ? PawTheme.mint : PawTheme.muted)
                    }
                }
                .frame(width: 26, height: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(PawTheme.ink)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(PawTheme.muted)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: subtitle == nil ? 30 : 39, maxHeight: .infinity, alignment: .leading)
        }
        .toggleStyle(PawSwitchStyle(showsLabel: true))
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? subtitle ?? "")
        .help(hint ?? subtitle ?? title)
    }

}
