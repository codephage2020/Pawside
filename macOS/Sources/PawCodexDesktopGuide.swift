import SwiftUI

private extension PawCodexSetup.Hook {
    var title: String {
        switch self {
        case .start: return "会话开始"
        case .prompt: return "收到任务"
        case .beforeTool: return "调用工具前"
        case .afterTool: return "调用工具后"
        case .beforeModel: return "请求模型前"
        case .afterModel: return "请求模型后"
        case .beforeCompact: return "压缩上下文前"
        case .afterCompact: return "压缩上下文后"
        case .subagentStart: return "子任务开始"
        case .subagentStop: return "子任务结束"
        case .permission: return "请求权限"
        case .stop: return "本轮收尾"
        case .interrupt: return "中断任务"
        case .end: return "会话结束"
        }
    }
}

extension PawCodexSetup.Result {
    // The personal guide uses the local CLI directly. Only the event-based
    // integration depends on the MCP registration checked by the user.
    func registrationIssue(_ registration: PawAgentSetup.Result?) -> String? {
        guard isInstalled, let registration else { return nil }
        switch registration {
        case .added, .alreadyAdded: return nil
        case .unregistered: return "本机事件需要 MCP。请在「\(PawPlugin.codexName)」插件中登记。"
        case .conflict: return "本机事件的 MCP 配置与当前爪爪不符。请在 Codex 核对爪爪的工具路径和启用状态。"
        case .missing: return "缺少 Codex 命令行工具。可在「工具路径与手动配置」中选择。"
        case .timedOut: return "本机事件的 MCP 登记检查超时，请稍后再试。"
        case .failed: return "无法确认本机事件的 MCP 登记。请检查 Codex 的安装位置和配置。"
        }
    }

    func guideAction(for guide: PawCodexSetup.Guidance) -> String? {
        if guide.canUpgrade { return "升级会话指引" }
        guard guide.status == .absent else { return nil }
        return "添加会话指引"
    }

    func checkFeedback(guide: PawCodexSetup.Guidance, registration: PawAgentSetup.Result,
                       settings: PawBridgeSettings) -> (message: String, error: Bool) {
        if let issue = registrationIssue(registration) { return (issue, true) }
        guard guide.succeeded else { return (guide.message, true) }
        guard succeeded else { return (message, true) }
        guard settings.allowInteractiveAsk else {
            return ("请在「互动与隐私」打开「提问和传话」。", false)
        }
        guard isInstalled || guide.isInstalled else {
            return ("本机连接正常。在「\(PawPlugin.codexName)」插件里添加会话指引，再新开会话。", false)
        }
        guard settings.allowCodexTasks else {
            return ("已暂停跟随。请在「已安装」中开启「\(PawPlugin.codexName)」插件。", false)
        }
        if guide.status == .legacy { return (guide.message, false) }
        guard isInstalled else { return (guide.message, false) }
        return ((guide.isInstalled ? "已添加会话指引。" : "") + message, status == .unknown)
    }
}

// The AI inbox links here without a plugin. Only the installed plugin can
// request new integrations. Cleanup remains available after uninstalling it.
struct PawCodexDesktopGuide: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    @ObservedObject private var plugins: PawPlugins
    let setup: PawAgentSetup
    let activity: String?
    let plugin: PawPlugin?
    @Binding private var muted: Set<String>
    @Binding private var pointer: PawCodexPointerStyle?
    private enum Section { case connection, events, pointer }
    @PawViewState private var pending: Change?
    @PawViewState private var busy = false
    @PawViewState private var cleanup = false
    @PawViewState private var section = Section.connection
    @PawViewState private var feedback: String?
    @PawViewState private var failed = false
    @PawViewState private var checkedAt: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(state: AppState, hub: PawBridgeHub, setup: PawAgentSetup, activity: String?,
         plugin: PawPlugin? = nil, muted: Binding<Set<String>> = .constant([]),
         pointer: Binding<PawCodexPointerStyle?> = .constant(nil)) {
        self.state = state
        self.hub = hub
        self.plugins = hub.plugins
        self.setup = setup
        self.activity = activity
        self.plugin = plugin
        _muted = muted
        _pointer = pointer
    }

    private enum Change: String, Identifiable, Sendable {
        case bridge = "开启本机连接", replies = "允许提问和传话"
        case addMCP = "登记 MCP"
        case addGuide = "添加会话指引", upgradeGuide = "升级会话指引", removeGuide = "移除会话指引"
        case addHooks = "添加本机事件", removeHooks = "移除本机事件"
        var id: Self { self }
        var destructive: Bool { self == .removeGuide || self == .removeHooks }
    }

    private var entry: PawPlugins.Entry? { plugins.entry(PawPlugin.codexID) }
    private var hooks: PawCodexSetup.Result? { state.codexDesktop }
    private var guide: PawCodexSetup.Guidance? { state.codexGuidance }
    private var registration: PawAgentSetup.Result? { state.setupResults[.codex] }
    private var worker: PawCodexSetup { PawCodexSetup(cliPath: setup.cliPath) }
    private var tool: URL? { registration?.registeredTool ?? setup.desktopCodex ?? setup.executableURL(.codex) }
    private var canConnect: Bool {
        entry?.enabled == true && hub.isRunning && hub.settings.allowInteractiveAsk
    }

    static func status(state: AppState, hub: PawBridgeHub, entry: PawPlugins.Entry) -> String {
        if !entry.enabled { return PawL10n.tr("已停用，设置保留在本机。", "Disabled. Your settings stay on this Mac.") }
        if let style = hub.plugins.codexPointer, !hub.isRunning || !hub.settings.allowInteractiveAsk {
            return style == .pet ? PawL10n.tr("宠物鼠标已开启。宠物会跟随 Codex 的电脑操作。", "Your pet follows the Codex pointer during computer use.") : PawL10n.tr("爪爪指针已开启。电脑操作时，小爪子会跟随 Codex。", "The paw cursor follows Codex during computer use.")
        }
        if !hub.isRunning { return PawL10n.tr("已启用，等待开启本机连接。", "Plugin ready. Turn on the local connection.") }
        if !hub.settings.allowInteractiveAsk { return PawL10n.tr("已启用，等待允许提问和传话。", "Plugin ready. Allow questions and messages.") }
        if hub.receivers.contains(where: \.isDesktopTask) { return PawL10n.tr("正在跟随桌面任务。可点宠物旁的云朵查看详情。", "Following a desktop task. Click the cloud beside your pet for details.") }
        let guided = state.codexGuidance?.isInstalled == true
        if let hooks = state.codexDesktop, hooks.isInstalled {
            return (guided ? "会话指引已添加" : "本机事件") + "  ·  " + hooks.summary
        }
        return guided ? PawL10n.tr("会话指引已添加。请在 Codex 新开会话使用。", "Guide installed. Start a new Codex conversation.") : PawL10n.tr("已启用。可设置宠物鼠标、会话指引和本机事件。", "Set up the pet cursor, conversation guide and local events.")
    }

    private func title(for change: Change) -> String {
        change == .addHooks && hooks?.status == .partial ? "补齐本机事件" : change.rawValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let plugin { management(plugin) }
            else { launcher }
        }
        .task(id: cleanup) {
            // A fresh inbox can link to the market without opening Codex files.
            guard plugin != nil || entry != nil || cleanup else { return }
            guard state.codexDesktop == nil || state.codexGuidance == nil else { return }
            let config = worker
            let pair = await Task.detached(priority: .utility) {
                (config.inspect(), config.inspectGuidance())
            }.value
            guard !Task.isCancelled else { return }
            if state.codexDesktop == nil { state.codexDesktop = pair.0 }
            if state.codexGuidance == nil { state.codexGuidance = pair.1 }
        }
        .alert(item: $pending) { change in
            let title = title(for: change)
            let yes: Alert.Button = change.destructive
                ? .destructive(Text(title)) { apply(change) }
                : .default(Text(title)) { apply(change) }
            return Alert(title: Text(title + "？"), message: Text(explanation(change)),
                         primaryButton: yes, secondaryButton: .cancel(Text("取消")))
        }
    }

    @ViewBuilder private var launcher: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Label { Text(PawPlugin.codexName) } icon: { PawCodexMark().frame(width: 21, height: 21) }
                    .font(.system(size: 14, weight: .semibold))
                if let entry {
                    note(Self.status(state: state, hub: hub, entry: entry))
                } else {
                    note(PawL10n.tr("安装插件后，可让宠物跟随 Codex 指针、传递提问和补充要求。", "Install the plugin to follow the Codex pointer, answer questions and send instructions."))
                }
            }
            Spacer(minLength: 0)
            Button {
                if entry == nil { state.pluginMarketID = PawPlugin.codexID }
                else { state.pluginSettingsID = PawPlugin.codexID }
                state.openPlugins()
            } label: {
                Label(entry == nil ? PawL10n.tr("查看插件", "View plugin") : PawL10n.tr("插件设置", "Plugin settings"),
                      systemImage: entry == nil ? "shippingbox" : "slider.horizontal.3")
            }
            .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
            .disabled(state.registrationPending)
            .accessibilityIdentifier("codex.openPlugin")
        }
        if let issue = hub.codexMigrationIssue { note(issue, issue: true) }
        if let activity, entry?.enabled == true { note(activity) }
        if entry == nil {
            DisclosureGroup(PawL10n.tr("管理外部配置", "Manage external settings"), isExpanded: $cleanup) {
                VStack(alignment: .leading, spacing: 10) {
                    note(PawL10n.tr("卸载插件会保留 Codex 的设置。这里可以单独移除由爪爪添加的项目。", "Codex settings remain after uninstalling the plugin. Remove items added by Pawside here."))
                    PawFlowLayout(spacing: 9, lineSpacing: 8) {
                        refreshButton
                        if guide?.canRemove == true { action(.removeGuide) }
                        if hooks?.canRemove == true { action(.removeHooks) }
                        if let guide, guide.status != .absent { reveal(PawL10n.tr("查看指引", "View guide"), worker.guidanceURL) }
                        if let hooks, hooks.status != .absent { reveal(PawL10n.tr("查看事件配置", "View event settings"), worker.hooksURL) }
                        codexSettingsButton
                    }
                    note(PawL10n.tr("如需移除 MCP，请在 Codex 设置中核对并删除爪爪的配置。其他手动配置由你管理。", "To remove MCP, review and delete the Pawside entry in Codex settings. Manage other manual entries separately."))
                    if let feedback { note(feedback, issue: failed) }
                }.padding(.top, 8).disabled(state.registrationPending || busy)
            }
            .font(.system(size: 12.5, weight: .medium))
        }
    }

    private func management(_ plugin: PawPlugin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Picker(PawL10n.tr("插件设置", "Plugin settings"), selection: $section) {
                    Text("连接设置").tag(Section.connection)
                    Text("本机事件 · \(PawCodexSetup.Hook.allCases.count)").tag(Section.events)
                    Text("宠物鼠标").tag(Section.pointer)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 337)
                .accessibilityIdentifier("codex.tabs")
                Spacer()
                Label(entry?.enabled == true ? "插件已启用" : "插件已停用",
                      systemImage: entry?.enabled == true ? "checkmark.circle.fill" : "pause.circle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(entry?.enabled == true ? PawTheme.mint : PawTheme.muted)
                refreshButton
            }
            if section == .events { eventDetails(plugin) }
            else if section == .pointer {
                PawCodexPointerSettings(state: state, style: $pointer)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let issue = hub.codexMigrationIssue { note(issue, issue: true) }
                        connection
                        settings
                    }
                    .padding(.horizontal, 13).padding(.vertical, 12)
                }
                .scrollIndicatorsFlash(onAppear: !reduceMotion)
                .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 14))
            }
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small) }
                if let feedback { note(feedback, issue: failed) }
                else if section == .pointer {
                    note(entry?.enabled == true ? "宠物覆盖 Codex 箭头。精确动作只在本机处理 Codex 的鼠标事件，你的鼠标保持原样。" :
                         "当前只预览效果。启用「\(PawPlugin.codexName)」插件后可跟随电脑操作。")
                } else if section == .events {
                    note("也可在 Codex CLI 输入 /hooks 核对信任。最近触发仅统计本次启动以来收到的事件。")
                } else {
                    note("支持实时连接的会话能立即收到补充，其他会话在执行步骤之间接收。")
                }
            }
            .lineLimit(2).frame(height: 34, alignment: .topLeading)
        }
        .frame(height: 360)
        .onChange(of: section) { _, _ in if !busy { feedback = nil } }
        .disabled(state.registrationPending || busy)
    }

    @ViewBuilder private var connection: some View {
        if entry?.enabled == false {
            row("插件已停用", icon: "pause.circle", detail: "重新启用后，新的桌面会话可以继续联动。") {
                Button("启用插件") {
                    do { try plugins.setEnabled(true, id: PawPlugin.codexID) }
                    catch { report(error.localizedDescription, issue: true) }
                }.buttonStyle(PawSoftButtonStyle(compact: true))
            }
            Divider()
        } else if !hub.isRunning {
            row("本机连接", icon: "link", detail: "在这台 Mac 上接收任务进度、提问和回复。") {
                if hub.settings.enabled {
                    Button("重试连接") { hub.retryConnection() }.buttonStyle(PawSoftButtonStyle(compact: true))
                } else { action(.bridge) }
            }
            Divider()
        } else if !hub.settings.allowInteractiveAsk {
            row("提问和传话", icon: "message", detail: "允许已连接的应用通过桌宠提问并接收回复。") { action(.replies) }
            Divider()
        }
    }

    private var mcpNote: String {
        guard let registration else { return "待检查。登记后，Codex 可调用桌宠工具。" }
        if registration.succeeded { return "已核对 Pawside 的工具路径，可在新会话中使用。" }
        if registration == .unregistered { return "尚未登记。通过本机事件跟随任务时需要 MCP。" }
        return registration.message
    }

    @ViewBuilder private var settings: some View {
        row("会话指引", icon: "text.bubble", detail: guideMessage, issue: guide?.succeeded == false) {
            if let guide, hooks?.guideAction(for: guide) != nil {
                action(guide.canUpgrade ? .upgradeGuide : .addGuide)
            }
            if let guide, guide.status != .absent {
                reveal(PawL10n.tr("查看指引", "View guide"), worker.guidanceURL)
                if guide.canRemove { action(.removeGuide) }
            }
        }
        Divider()
        row("MCP 工具", icon: "puzzlepiece.extension", detail: mcpNote,
            issue: registration != nil && registration?.succeeded == false && registration != .unregistered) {
            if registration?.succeeded != true { action(.addMCP) }
            else { codexSettingsButton }
        }
        Divider()
        row("本机事件", icon: "bolt", detail: hooks?.summary ?? "正在检查本机配置…", issue: hooks?.succeeded == false) {
            if hooks?.status == .absent || hooks?.status == .partial {
                action(.addHooks)
            }
            if let hooks, hooks.status != .absent {
                reveal("查看配置", worker.hooksURL)
                if hooks.canRemove { action(.removeHooks) }
            }
        }
        if let hooks {
            note(eventAdvice(hooks))
        }
    }

    private var guideMessage: String {
        guard let guide else { return "正在检查会话指引…" }
        if guide.status == .absent { return "适合桌面端和云端编排的会话。新开会话后自动跟随任务。" }
        return guide.message
    }

    private func row<Actions: View>(_ title: String, icon: String, detail: String, issue: Bool = false,
                                    @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16, weight: .medium)).foregroundStyle(PawTheme.mint)
                .frame(width: 30, height: 30).background(PawTheme.mintSoft, in: RoundedRectangle(cornerRadius: 9))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 13.5, weight: .semibold))
                note(detail, issue: issue)
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8, content: actions).fixedSize()
        }
    }

    private func eventDetails(_ plugin: PawPlugin) -> some View {
        let events = PawCodexSetup.Hook.allCases
        let trusted = hooks?.events.values.filter { $0 == .trusted }.count ?? 0
        let unchecked = hooks?.events.values.allSatisfy { $0 == .unchecked || $0 == .unknown } ?? true
        let triggered = events.filter { hub.codexHookActivity[$0.rawValue] != nil }.count
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(hooks?.status == .absent ? "尚未添加本机事件" :
                        unchecked ? "信任状态待检查" : "\(trusted)/\(events.count) 项已信任并启用")
                Text("收到 \(triggered) 种事件").foregroundStyle(PawTheme.muted)
                Spacer()
                codexSettingsButton
            }
            .font(.system(size: 12.5, weight: .medium))
            HStack(spacing: 8) {
                Text("事件").frame(maxWidth: .infinity, alignment: .leading)
                Text("Codex 状态").frame(width: 94, alignment: .leading)
                Text("最近触发").frame(width: 130, alignment: .leading)
                Text("进度气泡").frame(width: 62)
            }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(PawTheme.muted)
                .padding(.horizontal, 14)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(events, id: \.self) { event in
                        if event != events.first { Divider() }
                        eventRow(event, rule: plugin.rules.first { $0.event == event.eventName })
                    }
                }.padding(.horizontal, 14)
            }
            .scrollIndicatorsFlash(onAppear: !reduceMotion)
            .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func eventRow(_ event: PawCodexSetup.Hook, rule: PawPlugin.Rule?) -> some View {
        let trust = hooks?.events[event] ?? (hooks?.status == .absent ? .missing : .unchecked)
        let time = hub.codexHookActivity[event.rawValue]
        return HStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(event.title).fontWeight(.medium)
                Text(event.rawValue).foregroundStyle(PawTheme.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Text(trust.rawValue).foregroundStyle(trust == .trusted ? PawTheme.mint : PawTheme.muted)
                .frame(width: 94, alignment: .leading)
            Text(time?.formatted(date: .omitted, time: .standard) ?? "—")
                .monospacedDigit().frame(width: 130, alignment: .leading)
                .help(time?.formatted(date: .numeric, time: .standard) ?? "本次启动期间未收到")
            Group {
                if let rule, rule.canMuteCodexProgress {
                    Toggle(event.title + "的进度气泡", isOn: Binding(get: { !muted.contains(rule.event) }, set: { on in
                        if on { muted.remove(rule.event) } else { muted.insert(rule.event) }
                    }))
                    .toggleStyle(PawSwitchStyle()).controlSize(.small)
                    .accessibilityIdentifier("codex.bubble." + rule.event)
                } else {
                    Image(systemName: "lock").foregroundStyle(PawTheme.muted)
                        .help("任务跟随需要保留此事件").accessibilityLabel("固定事件")
                }
            }.frame(width: 62)
        }
        .font(.system(size: 12)).frame(minHeight: 36)
    }

    private func eventAdvice(_ hooks: PawCodexSetup.Result) -> String {
        if let issue = hooks.registrationIssue(registration) { return issue }
        if hooks.status == .absent {
            return registration?.succeeded == true ?
                "本机执行的会话可添加 14 项 Hooks。添加后请在 Codex 设置中核对并信任，再刷新状态。" :
                "本机事件需要先登记 MCP。已登记的用户可以点「刷新状态」。会话指引可以单独使用。"
        }
        if hooks.isTrusted {
            return registration == nil ? "本机事件已信任。点「刷新状态」核对 MCP 登记。" :
                "本机事件已就绪。新开本机编排的会话后，在「本机事件」查看实际触发时间。"
        }
        if hooks.status == .partial { return "点「补齐本机事件」可保留已有配置并补上缺项。请在 Codex 设置中核对 Hooks。" }
        if hooks.events.values.contains(.unloaded) { return "请在 Codex 设置中检查 Hooks 开关和配置，回来刷新状态。" }
        if hooks.events.values.contains(.disabled) { return "请在 Codex 设置中核对已停用的 Hooks，回来刷新状态。" }
        return "请在 Codex 设置中逐项核对 paw hook codex-desktop 命令，确认信任后刷新状态。"
    }

    private var codexSettingsButton: some View {
        Button {
            guard let url = URL(string: "codex://settings"), NSWorkspace.shared.open(url) else {
                state.showToast("请在 Codex 按 ⌘, 打开设置，再进入 Hooks。", error: true)
                return
            }
        } label: {
            Label("打开 Codex 设置", systemImage: "arrow.up.right")
        }
        .buttonStyle(PawSoftButtonStyle(compact: true))
        .help("在设置中进入 Hooks，核对爪爪的本机事件")
    }

    private var refreshButton: some View {
        Button(action: refresh) {
            Label("刷新状态", systemImage: "arrow.clockwise")
        }
        .buttonStyle(PawSoftButtonStyle(compact: true))
        .accessibilityIdentifier("codex.refresh")
        .help(checkedAt.map { "上次检查 " + $0.formatted(date: .numeric, time: .standard) }
              ?? "只查询 Codex 的 MCP 登记、会话指引和本机事件信任状态")
    }

    private func refresh() {
        guard !busy, !state.registrationPending else { return }
        begin("正在核对会话指引、MCP 和 Hooks…")
        let config = worker, checker = setup, executable = tool
        Task {
            let (result, registration, guidance) = await Task.detached(priority: .utility) {
                (config.inspect(codex: checker.desktopCodex ?? executable),
                 executable.map { checker.checkCodex($0) } ?? .missing, config.inspectGuidance())
            }.value
            state.codexDesktop = result
            state.setupResults[.codex] = registration
            state.codexGuidance = guidance
            checkedAt = Date()
            if let issue = result.registrationIssue(registration) { report(issue, issue: true) }
            else if !guidance.succeeded { report(guidance.message, issue: true) }
            else if !result.succeeded || result.status == .unknown { report(result.message, issue: true) }
            else if !registration.succeeded && registration != .unregistered { report(registration.message, issue: true) }
            else {
                let registered = registration.succeeded ? "MCP 已登记" : "MCP 未登记"
                let guided = guidance.isInstalled ? "已添加指引" : "未添加指引"
                report("已刷新  ·  \(registered)  ·  \(guided)  ·  \(result.summary)")
            }
        }
    }

    private func action(_ change: Change) -> some View {
        let needsConnection = !canConnect && !change.destructive && change != .bridge && change != .replies
        let needsMCP = change == .addHooks && registration?.succeeded != true
        return Button(title(for: change)) { pending = change }
            .buttonStyle(PawSoftButtonStyle(compact: true))
            .opacity(needsConnection || needsMCP ? 0.56 : 1)
            .disabled(needsConnection || needsMCP)
            .help(needsConnection ? "请先启用插件、开启本机连接并允许提问和传话。" :
                    needsMCP ? "请先登记 MCP，已有登记可点「刷新状态」。" : title(for: change))
    }

    private func reveal(_ name: String, _ url: URL) -> some View {
        Button(name) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            .buttonStyle(PawSoftButtonStyle(compact: true))
    }

    private func note(_ text: String, issue: Bool = false) -> some View {
        Text(verbatim: text).font(.system(size: 12.5)).lineSpacing(2)
            .foregroundStyle(issue ? PawTheme.danger : PawTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func begin(_ message: String) {
        busy = true
        state.registrationPending = true
        feedback = message
        failed = false
    }

    private func report(_ message: String, issue: Bool = false) {
        busy = false
        state.registrationPending = false
        feedback = message
        failed = issue
    }

    private func explanation(_ change: Change) -> String {
        switch change {
        case .bridge:
            return "开启后，同一 Mac 账户下的应用可连接爪爪，查看宠物、任务、气泡和输入提示。可在「AI 互联」关闭。"
        case .replies:
            return "所有已连接的本机应用都可发来提问，并接收你主动发出的回复。只向信任的助手回复，可在「AI 互联」关闭。"
        case .addMCP:
            return "将使用 \(tool?.path ?? "Codex 命令行工具") 在当前用户配置中登记 pawside。Codex 可通过它报告进度、提问并接收你的回复。内容可能交给云端模型处理。"
        case .addGuide:
            return "在 \(worker.guidanceURL.path) 末尾追加一段可移除的指引，保留原文。新开的 Codex 桌面主会话可调用 \(setup.cliPath) 发送进度、提问和领取你的补充。另开绘制权限后，还能按你的要求画新动作。内容可能交给云端模型处理。"
        case .upgradeGuide:
            return "只更新 \(worker.guidanceURL.path) 中由爪爪添加的旧版指引，保留其他内容。支持实时连接的任务可随时收到补充。另开绘制权限后，能按你的要求画新动作。内容可能交给云端模型处理，权限在 Codex 中确认。"
        case .removeGuide:
            return "只移除爪爪追加的指引。已打开的会话可能保留旧指引。可在「已安装」中暂停跟随。"
        case .addHooks:
            let missing = hooks?.events.values.filter { $0 == .missing }.count ?? 0
            let scope = missing > 0 ? "补齐缺少的 \(missing) 项事件" : "添加 \(PawCodexSetup.Hook.allCases.count) 项事件"
            return "在 \(worker.hooksURL.path) \(scope)，保留其他设置。爪爪只展示模型名、模式和简短进度。本机事件页会记录本次启动期间的最近触发时间。\n\n请在 Codex 设置的 Hooks 中逐项审查，再新开本机会话。"
        case .removeHooks:
            return "只移除爪爪添加的事件，保留 MCP 登记、会话指引和其他设置。重开会话后生效。"
        }
    }

    private func apply(_ change: Change) {
        guard !busy, !state.registrationPending, change.destructive || entry?.enabled == true else { return }
        if change == .bridge {
            hub.updateSettings { $0.enabled = true }
            report(hub.isRunning ? "本机连接已开启。" : "连接失败。请确认只打开了一份爪爪，再试一次。", issue: !hub.isRunning)
            return
        }
        if change == .replies {
            hub.updateSettings { $0.allowInteractiveAsk = true }
            report("已允许提问和传话。")
            return
        }
        guard change.destructive || canConnect else { return }
        begin("正在更新配置…")
        let config = worker, checker = setup, executable = tool
        Task {
            let (result, guidance, registration) = await Task.detached(priority: .userInitiated) {
                () -> (PawCodexSetup.Result?, PawCodexSetup.Guidance?, PawAgentSetup.Result?) in
                switch change {
                case .addGuide: return (nil, config.installGuidance(), nil)
                case .upgradeGuide: return (nil, config.installGuidance(upgradeOnly: true), nil)
                case .removeGuide: return (nil, config.removeGuidance(), nil)
                case .addMCP:
                    guard let executable else { return (nil, nil, .missing) }
                    return (nil, nil, checker.register(.codex, executable: executable))
                case .addHooks:
                    guard let executable else { return (nil, nil, .missing) }
                    let registration = checker.checkCodex(executable)
                    guard registration.succeeded else { return (nil, nil, registration) }
                    return (config.install(), nil, registration)
                case .removeHooks:
                    let removed = config.remove()
                    return (removed.status == .absent ? config.inspect() : removed, nil, nil)
                case .bridge, .replies: return (nil, nil, nil)
                }
            }.value
            if let registration { state.setupResults[.codex] = registration }
            if let result { state.codexDesktop = result }
            if let guidance {
                if change == .upgradeGuide && !guidance.succeeded {
                    state.codexGuidance = await Task.detached(priority: .utility) { config.inspectGuidance() }.value
                } else { state.codexGuidance = guidance }
            }
            let ok = guidance?.succeeded ?? result?.succeeded ?? registration?.succeeded ?? false
            if change == .removeHooks && result?.status == .absent {
                report("已移除本机事件。MCP 登记保留。")
            } else if change == .removeHooks && result?.status == .partial {
                report("已移除爪爪添加的事件。原有手动事件和 MCP 登记已保留。")
            } else if change == .upgradeGuide && ok {
                report("会话指引已升级。请在 Codex 新开会话使用。")
            } else if change == .addMCP && ok {
                report("MCP 已登记。需要跟随本机执行的任务时，可添加本机事件。")
            } else {
                report(guidance?.message ?? result?.message ?? registration?.message ?? "操作未完成，请刷新状态。", issue: !ok)
            }
        }
    }
}
