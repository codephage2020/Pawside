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
        case .desktop: return "桌面"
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

    private let sizeOptions = [
        OptionChoice(id: 1, title: "迷你"),
        OptionChoice(id: 0, title: "适中"),
        OptionChoice(id: 2, title: "放大")
    ]
    private let tempoOptions = PhotoTempo.allCases.sorted { $0.factor > $1.factor }
        .map { OptionChoice(id: $0.rawValue, title: $0.title) }
    private let shiftAutoOptions = [
        OptionChoice(id: 0, title: "关闭"),
        OptionChoice(id: 15, title: "15分钟"),
        OptionChoice(id: 30, title: "30分钟"),
        OptionChoice(id: 60, title: "1小时"),
        OptionChoice(id: 120, title: "2小时")
    ]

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
                            Text("AI 互联服务正在初始化…")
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
                        ProgressView("正在载入插件…")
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
        case .desktop: return "⌥P 玩耍  ·  Esc 收起玩具"
        case .ai: return "让毛孩子捎来进度、提问和输入提示"
        case .plugins: return "选择应用，安排毛孩子的小动作"
        case .maker: return "用照片制作 48 帧桌宠"
        }
    }

    // MARK: - Desktop

    private var typingSubtitle: String {
        if let plugins = state.bridgeHub?.plugins, plugins.linkedTypingOnly {
            return plugins.hasTypingBindings ? "仅响应「插件」中设了打字动作的应用" : "在「插件」中选择应用并设置打字动作"
        }
        return "按键计数与定位仅在本机，输入留在原应用"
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
                Text("停靠位置")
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
                Text("宠物大小")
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
                Text("动作速度")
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
                    Text("换班动作")
                    Spacer(minLength: 0)
                    PawTool(
                        icon: state.hasSquad ? "person.2" : "arrow.left.arrow.right",
                        label: state.hasSquad ? "编辑小队" : state.isShifting ? "换班中" : "立即换班",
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
                    Text("自动换班")
                    Spacer(minLength: 0)
                    if state.hasSquad {
                        Text("小队同屏时暂停")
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
        }
        .font(.system(size: 13.5, weight: .semibold))
        .foregroundStyle(PawTheme.ink)
    }

    private var interactionSwitches: some View {
        let lead = state.assignedSlots.first
        return VStack(spacing: 0) {
            toggleRow(
                "高帧率跟随", icon: "speedometer",
                subtitle: state.highFrameRate ? "快速跟随最高 120 Hz，静止时自动降帧" : "跟随最高 60 Hz，静止时自动降帧",
                hint: "高刷新率屏幕上快速跟随最高 120 Hz。低电量、设备过热或减少动态效果时最高 60 Hz。宠物绘制最高 60 帧/秒。",
                isOn: Binding(get: { state.highFrameRate }, set: { state.onSetHighFrameRate?($0) })
            )
            toggleRow(
                "动作扩帧", icon: "photo.stack",
                subtitle: state.expandedMotion ? "三只伙伴各 60 张，走跑转身更细腻" : "每只 48 张，开启后增加 12 张原画",
                hint: "小白、66、饭团各增加 4 张走路、4 张跑步和 4 张转身原画。保持原有步频，60 Hz 屏幕也可用。",
                isOn: Binding(get: { state.expandedMotion }, set: { state.onSetExpandedMotion?($0) })
            )
            Divider()
            toggleRow(
                "爪爪指针", icon: "pawprint",
                subtitle: state.pawCursorUnavailable && state.pawCursorEnabled ? "光标主题暂时不可用，请关闭后重试" :
                    state.desktopHidden && state.pawCursorEnabled ? "显示桌宠时恢复整套光标" : "随领队更换箭头、文字、链接、拖放和缩放等光标",
                hint: "实验功能。系统按操作切换爪爪图案。普通箭头用左上尖端点击，文字和十字光标对准中心。关闭、隐藏桌宠或退出时还原。",
                preview: PawCursorStyle(lead).cursor?.image,
                isOn: Binding(get: { state.pawCursorEnabled }, set: { state.onSetPawCursor?($0) })
            )
            toggleRow(
                "白色描边", icon: "square.on.circle",
                isOn: Binding(get: { state.outlined }, set: { _ in state.onToggleOutline?() })
            )
            Divider()
            toggleRow(
                "打字时拍键盘", icon: "keyboard", subtitle: typingSubtitle,
                hint: "按键次数与点击位置只在本机内存中使用。授权辅助功能后，还会读取输入区域和光标位置。输入内容留在原应用。",
                isOn: Binding(get: { state.keyboardEnabled }, set: { _ in state.onToggleKeyboard?() })
            )
            toggleRow(
                "按住 ⌥ 与桌宠互动", icon: "hand.tap",
                subtitle: "左键摸摸头，右键换班或选玩具",
                isOn: Binding(get: { state.optionTouchEnabled }, set: { _ in state.onToggleOptionTouch?() })
            )
            toggleRow(
                "滚动时翻跟头", icon: "arrow.triangle.2.circlepath",
                isOn: Binding(get: { state.allowPhotoSpin }, set: { _ in state.onToggleSpin?() })
            )
            toggleRow(
                "调节音量时叫一声", icon: "speaker.wave.2",
                isOn: Binding(get: { !state.quiet }, set: { _ in state.onToggleQuiet?() })
            )
            Divider()
            toggleRow(
                "切换单只宠物时播放换班动画", icon: "arrow.left.arrow.right",
                isOn: Binding(get: { state.shiftAnimateOnSwitch }, set: { _ in state.onToggleShiftAnimate?() })
            )
            toggleRow(
                "换班时播放叫声", icon: "waveform",
                subtitle: "专注期间自动静音",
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
