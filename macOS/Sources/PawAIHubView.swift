import AppKit
import SwiftUI

// A quiet inbox stays available even while the desktop pet is resting.
struct PawAIHubView: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    @PawViewState private var pendingStop: StopAction?
    @PawViewState private var showActivity = false
    @PawViewState private var showPermissions = false
    @PawViewState private var checking = false

    private enum StopAction: Identifiable {
        case connection, replies
        var id: Self { self }
        var title: String {
            self == .connection ? PawL10n.tr("关闭本机连接？", "Turn off the local connection?")
                                : PawL10n.tr("关闭提问和传话？", "Turn off questions and messages?")
        }
    }

    private var setup: PawAgentSetup { PawAgentSetup(cliPath: PawBridgePaths.bundledCLIPath) }
    private var hasConversations: Bool { hub.pendingAsk != nil || !hub.receivers.isEmpty }
    private var hasMessage: Bool { hub.inboxHint != nil || hub.activeBubble != nil || !hub.activeStatuses.isEmpty }
    private var resting: Bool { !hasConversations && !hasMessage }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let question = hub.pendingAsk {
                messageCard(illustrated: true, mood: question.mood, selector: question.pet) {
                    PawInboxQuestion(state: state, hub: hub, question: question)
                        .id(question.createdAt)
                }
            }
            ForEach(hub.receivers) { receiver in
                messageCard(illustrated: hub.pendingAsk == nil && hub.receivers.first == receiver, mood: .curious) {
                    PawInboxMessage(state: state, hub: hub, receiver: receiver)
                }
            }
            PawUnsentReplies(state: state, drafts: state.inboxDrafts)
            if resting && !hub.isRunning {
                PawLocalPreview(state: state)
            }
            if hasMessage { incoming }
            if hub.isRunning {
                PawConnectionGuide(state: state, hub: hub, setup: setup, illustrated: resting)
            }
            connection
            if hub.isRunning {
                permissions
                activity
            } else {
                PawCodexDesktopGuide(state: state, hub: hub, setup: setup, activity: nil)
                    .padding(.horizontal, 12)
                if !hub.settings.enabled {
                    Text(PawL10n.tr("开启本机连接后，可单独接入 Claude Code、输入法或其他 MCP 助手。", "Turn on the local connection to link Claude Code, an input method or another MCP agent."))
                        .font(.system(size: 12))
                        .foregroundStyle(PawTheme.muted)
                        .padding(.horizontal, 12)
                }
            }
        }
        .foregroundStyle(PawTheme.ink)
        .alert(item: $pendingStop) { action in
            Alert(title: Text(action.title),
                  message: Text(PawL10n.tr("会结束当前提问和传话，并清除排队中的补充和本机草稿。请先复制需要保留的文字。", "This ends open questions and messages, and clears queued instructions and local drafts. Copy any text you want to keep first.")),
                  primaryButton: .destructive(Text(PawL10n.tr("确认关闭", "Turn off"))) {
                      hub.updateSettings {
                          if action == .connection { $0.enabled = false } else { $0.allowInteractiveAsk = false }
                      }
                  }, secondaryButton: .cancel(Text(PawL10n.tr("保留", "Keep on"))))
        }
    }

    @ViewBuilder
    private func messageCard<Content: View>(illustrated: Bool, mood: PawMood, selector: String? = nil,
                                            @ViewBuilder content: @escaping () -> Content) -> some View {
        PawCard(padding: 14, radius: 26) {
            HStack(spacing: 22) {
                if illustrated { PawInboxMeadow(state: state, selector: selector, mood: mood) }
                content().frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
            }
        }
    }

    private func toggle(_ key: WritableKeyPath<PawBridgeSettings, Bool>, label: String) -> some View {
        Toggle(label, isOn: Binding(get: { hub.settings[keyPath: key] }, set: { value in
            if !value && (hasConversations || !state.inboxDrafts.unsent.isEmpty) {
                if key == \.enabled { pendingStop = .connection; return }
                if key == \.allowInteractiveAsk { pendingStop = .replies; return }
            }
            hub.updateSettings { $0[keyPath: key] = value }
        }))
        .toggleStyle(PawSwitchStyle())
        .accessibilityLabel(label)
    }

    private var connection: some View {
        PawCard(padding: 19, radius: 23) {
            HStack(spacing: 14) {
                Image(systemName: hub.isRunning ? "link" : "lock.shield")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(hub.isRunning ? PawTheme.mint : PawTheme.muted)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(hub.isRunning ? PawTheme.mintSoft : PawTheme.well))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        Text(PawL10n.tr("本机连接", "Local connection")).font(.system(size: 15, weight: .semibold))
                        if hub.isRunning {
                            Label(hub.quiet ? PawL10n.tr("桌面静默，消息在这里", "Quiet mode · messages here") : PawL10n.tr("已开启", "On"), systemImage: hub.quiet ? "moon.fill" : "checkmark.circle.fill")
                                .font(.system(size: 11.5, weight: .medium)).foregroundStyle(PawTheme.mint)
                        }
                    }
                    if hub.settings.enabled && !hub.isRunning {
                        Text(PawL10n.tr("连接失败。请确认只打开了一份爪爪，再试一次。", "Connection failed. Keep one copy of Pawside open and retry."))
                            .font(.system(size: 12.5)).foregroundStyle(PawTheme.danger)
                    } else {
                        Text(PawL10n.tr("同一 Mac 账户下的应用可查看宠物、任务、气泡和输入提示。助手名称由对方提供，请只向信任的助手回复。", "Apps in this Mac account can see pets, tasks, bubbles and typing hints. Agents supply their own names. Reply only to agents you trust."))
                            .font(.system(size: 12.5)).lineSpacing(2).foregroundStyle(PawTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if hub.isRunning {
                    Button(checking ? PawL10n.tr("检查中…", "Checking…") : (codexTool == nil ? PawL10n.tr("检查连接", "Check connection") : PawL10n.tr("检查 Codex", "Check Codex")), action: checkConnection)
                        .buttonStyle(PawSoftButtonStyle(compact: true)).disabled(checking || state.registrationPending)
                        .fixedSize()
                        .help(codexTool.map { PawL10n.tr("检查本机连接，并用 \($0.path) 查询爪爪的登记路径。仅查看，不添加。", "Check the connection and read the registered Pawside path using \($0.path).") }
                              ?? PawL10n.tr("用内置工具检查本机连接", "Check the connection with Pawside’s built-in tool"))
                } else if hub.settings.enabled {
                    Button(PawL10n.tr("重试", "Retry")) { hub.retryConnection() }.buttonStyle(PawSoftButtonStyle(compact: true))
                }
                toggle(\.enabled, label: PawL10n.tr("允许本机应用连接", "Allow local apps to connect"))
            }
        }
    }

    private var codexTool: URL? {
        guard state.setupHost == .codex else { return nil }
        return state.setupResults[.codex]?.registeredTool ?? setup.executableURL(.codex)
    }

    private func checkConnection() {
        guard !checking, !state.registrationPending else { return }
        checking = true
        let checker = setup
        let codex = codexTool
        if codex != nil { state.registrationPending = true }
        Task {
            let (ok, registration, desktop, guidance) = await Task.detached(priority: .utility) {
                () -> (Bool, PawAgentSetup.Result?, PawCodexSetup.Result?, PawCodexSetup.Guidance?) in
                guard checker.checkConnection() else { return (false, nil, nil, nil) }
                guard let codex else { return (true, nil, nil, nil) }
                let setup = PawCodexSetup(cliPath: checker.cliPath)
                return (true, checker.checkCodex(codex), setup.inspect(codex: checker.desktopCodex ?? codex), setup.inspectGuidance())
            }.value
            checking = false
            if codex != nil { state.registrationPending = false }
            guard hub.isRunning else { return }
            if let registration, let desktop, let guidance {
                state.setupResults[.codex] = registration
                state.codexDesktop = desktop
                state.codexGuidance = guidance
                if hub.plugins.entry(PawPlugin.codexID) == nil {
                    let note = registration.succeeded ? PawL10n.tr("MCP 已登记。可安装「\(PawPlugin.codexName)」插件跟随桌面任务。", "MCP registered. Install the \(PawPlugin.codexName) plugin to follow desktop tasks.") :
                        registration == .unregistered ? PawL10n.tr("本机连接正常。请在「\(PawPlugin.codexName)」插件里选择连接方式。", "Connected. Choose a connection method in the \(PawPlugin.codexName) plugin.") : registration.message
                    state.showToast(note, error: !registration.succeeded && registration != .unregistered)
                    return
                }
                let feedback = desktop.checkFeedback(guide: guidance, registration: registration, settings: hub.settings)
                state.showToast(feedback.message, error: feedback.error)
                return
            }
            state.showToast(ok ? PawL10n.tr("本机工具已成功读取桌宠状态", "The local tool read your pet’s status") : PawL10n.tr("本机工具连接失败，请重新开启连接", "The local tool could not connect. Turn the connection off and on again."), error: !ok)
        }
    }

    @ViewBuilder private var incoming: some View {
        if let hint = hub.inboxHint {
            messageCard(illustrated: !hasConversations, mood: .curious) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label(hint.source, systemImage: "keyboard").font(.system(size: 13, weight: .medium))
                        if let badge = hint.badge { Text(verbatim: badge).foregroundStyle(PawTheme.mint) }
                        Spacer()
                        if hint.copyOnPick && !hint.suggestions.isEmpty { caption(PawL10n.tr("点击建议复制，按 ⌘V 粘贴", "Click a suggestion to copy it. Paste with ⌘V.")) }
                        close(PawL10n.tr("收起输入提示", "Dismiss typing hint")) {
                            if hub.activeIMEHint == hint { hub.dismissIMEHint() }
                        }
                    }
                    if let text = hint.text { Text(verbatim: text).textSelection(.enabled) }
                    if !hint.suggestions.isEmpty {
                        PawFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(hint.suggestions) { choice in
                                Button {
                                    guard hub.activeIMEHint == hint else { return }
                                    _ = hub.pickIMESuggestion(hintId: hint.id, action: choice)
                                } label: { Text(verbatim: choice.label).fixedSize(horizontal: false, vertical: true) }
                                .buttonStyle(PawActionButtonStyle(style: .secondary))
                            }
                        }
                    }
                }
            }
        }
        if let item = hub.activeBubble {
            messageCard(illustrated: !hasConversations && hub.inboxHint == nil, mood: item.mood, selector: item.pet) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(item.source, systemImage: item.mood.symbol).foregroundStyle(PawTheme.accent)
                        if let title = item.title { Text(verbatim: title).fontWeight(.semibold) }
                        Spacer()
                        close(PawL10n.tr("收起消息", "Dismiss message")) { if hub.activeBubble == item { hub.dismissBubble(id: item.id) } }
                    }
                    Text(verbatim: item.text).font(.system(size: 15)).textSelection(.enabled)
                    if let note = item.subtitle { caption(note) }
                    if let progress = item.progress { ProgressView(value: progress).tint(PawTheme.mint) }
                }
            }
        }
        let statuses = hub.displayStatuses.filter { status in
            !hub.receivers.contains { $0.isDesktopTask && $0.source == status.source }
        }
        if let primary = statuses.primaryStatus {
            messageCard(illustrated: !hasConversations && hub.inboxHint == nil && hub.activeBubble == nil,
                        mood: primary.state.mood, selector: primary.pet) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(statuses) { status in
                        HStack(spacing: 12) {
                            Image(systemName: status.state.mood.symbol)
                                .foregroundStyle(status.state == .error ? PawTheme.danger : PawTheme.mint)
                                .font(.system(size: 16))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: hub.codex.localName(for: status.source) + " · " + status.state.mood.label)
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(PawTheme.muted)
                                Text(verbatim: status.label).font(.system(size: 14.5, weight: .semibold))
                                if let detail = status.detail { caption(detail) }
                            }
                            Spacer(minLength: 6)
                            if let value = status.progress {
                                ProgressView(value: value).tint(PawTheme.mint).frame(width: 100)
                                Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                            }
                            close(PawL10n.tr("收起这条进度", "Hide this update")) { hub.clearStatus(id: status.id) }
                        }
                    }
                }
            }
        }
    }

    private func close(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").frame(width: 23, height: 23).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(label).help(label)
    }

    private func caption(_ value: String) -> some View {
        Text(verbatim: value).font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func option(_ key: WritableKeyPath<PawBridgeSettings, Bool>, _ title: String, _ description: String) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title).font(.system(size: 13.5, weight: .medium))
                caption(description)
            }
            Spacer(minLength: 16)
            toggle(key, label: title)
        }
    }

    private var permissions: some View {
        PawCard(padding: 18) {
            DisclosureGroup(isExpanded: $showPermissions) {
                VStack(spacing: 16) {
                    option(\.allowInteractiveAsk, PawL10n.tr("提问和传话", "Questions and messages"), PawL10n.tr("让助手等待你的选项或文字回复。应用名称由对方提供，请核对后再发送。", "Let agents wait for your choice or reply. Apps provide their own names. Check the recipient before sending."))
                    option(\.quietDuringFocus, PawL10n.tr("专注时保持安静", "Quiet during Focus"), PawL10n.tr("专注期间隐藏桌面消息并暂停提示音。点菜单栏图标仍可回复。", "Hide desktop messages and mute alerts during Focus. You can reply from the menu bar."))
                    option(\.showIMESwitchBadge, PawL10n.tr("输入法切换提示", "Input source badge"), PawL10n.tr("显示系统输入源名称和语言标记。只读取输入源信息，输入文字留在原应用。", "Show the input source name and language. Typed text stays in your app."))
                    option(\.enableSoundCues, PawL10n.tr("允许提示音", "Sound alerts"), PawL10n.tr("收到带声音的提问和消息时，让桌宠轻声叫一下。", "Let your pet chirp when a message or question requests a sound."))
                    Divider()
                    option(\.allowShortcuts, PawL10n.tr("快捷指令与系统链接", "Shortcuts and links"), PawL10n.tr("允许来自网址或本机通知的短消息、进度和表情。任何网站都可能请求打开链接。", "Accept short messages, progress and moods from URLs or local notifications. Any site can request to open a link."))
                    option(\.shareFrontmostApp, PawL10n.tr("共享当前应用标识", "Share active app ID"), PawL10n.tr("允许同一账户的连接读取前台应用的标识符。", "Let connections in this Mac account read the frontmost app’s identifier."))
                    option(\.allowControls, PawL10n.tr("允许控制桌宠和专注计时", "Pet and Focus controls"), PawL10n.tr("允许本机连接切换宠物、显示或隐藏桌宠、控制游戏与专注时间。", "Let connected apps change, show and hide pets and control games and the focus timer."))
                    option(\.allowActionCreation, PawL10n.tr("允许助手画新动作", "Let agents draw new actions"),
                           PawL10n.tr("助手可读取出场宠物的四张参考图、添加和试播动作，可能使用云端服务。使用爪爪的生图 API 时，每次都会请你确认。",
                                      "Agents can read four reference poses, use cloud services, and add and play new actions. Using Pawside’s image API requires your approval each time."))
                }
                .padding(.top, 14)
            } label: {
                Label(PawL10n.tr("互动与隐私", "Interaction and privacy"), systemImage: "hand.raised").font(.system(size: 14, weight: .semibold))
            }
        }
    }

    private var activity: some View {
        PawCard(padding: 18) {
            DisclosureGroup(isExpanded: $showActivity) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        caption(PawL10n.tr("最近 60 条动态仅保留在内存中。关闭本机连接会清空记录和回执。", "The last 60 events stay in memory. Turning off the connection clears events and receipts."))
                        Spacer()
                        Button(PawL10n.tr("清空动态", "Clear activity")) { hub.clearActivity() }.buttonStyle(PawSoftButtonStyle(compact: true))
                    }
                    ForEach(hub.recentEvents.suffix(12).reversed()) { event in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(event.timestamp, style: .time).monospacedDigit().foregroundStyle(PawTheme.muted)
                            Text(verbatim: hub.codex.localName(for: event.source)).lineLimit(1).truncationMode(.middle)
                                .frame(width: 124, alignment: .leading).help(hub.codex.localName(for: event.source))
                            Text(verbatim: description(event)).lineLimit(2)
                        }.font(.system(size: 12.5))
                    }
                }.padding(.top, 12)
            } label: {
                Label(PawL10n.tr("最近动态", "Recent activity"), systemImage: "clock.arrow.circlepath").font(.system(size: 14, weight: .semibold))
            }
        }
    }

    private func description(_ event: PawBridgeEvent) -> String {
        switch event.type {
        case "bridge.started": return PawL10n.tr("已开启本机连接", "Local connection enabled")
        case "status.updated": return event.payload["label"] ?? PawL10n.tr("更新了进度", "Progress updated")
        case "status.cleared": return PawL10n.tr("收起了进度", "Progress hidden")
        case "say": return event.payload["text"] ?? PawL10n.tr("收到消息", "Message received")
        case "ask.queued": return PawL10n.tr("提问已排队", "Question queued")
        case "ask.opened": return PawL10n.tr("等待你的回复", "Waiting for your reply")
        case "ask.resolved": return outcome(event)
        case "listen.opened": return PawL10n.tr("正在等你传话", "Waiting for a message")
        case "listen.closed": return outcome(event)
        case "codex.started": return PawL10n.tr("开始跟随这轮任务", "Following this task")
        case "codex.queued": return PawL10n.tr("补充已排队", "Instructions queued")
        case "codex.collected": return PawL10n.tr("Codex 已取走补充", "Codex received your instructions")
        case "codex.closed": return PawL10n.tr("已停止跟随", "Stopped following")
        case "codex.finished": return PawL10n.tr("任务已完成", "Task complete")
        case "ime.hint": return PawL10n.tr("收到输入提示", "Typing hint received")
        case "ime.picked": return PawL10n.tr("已选取输入建议", "Suggestion selected")
        case "ime.changed": return PawL10n.tr("切换了输入法", "Input source changed")
        case "act": return event.payload["ok"] == "true" ? PawL10n.tr("桌宠做了个动作", "Action played") : PawL10n.tr("动作未执行", "Action skipped")
        case "roster.changed": return PawL10n.tr("出场的宠物变了", "Desktop pets changed")
        case "focus.changed": return PawL10n.tr("专注状态已更新", "Focus updated")
        default: return PawL10n.tr("状态已更新", "Status updated")
        }
    }

    private func outcome(_ event: PawBridgeEvent) -> String {
        switch event.payload["status"] {
        case "answered": return PawL10n.tr("已回复", "Replied")
        case "received": return PawL10n.tr("已传话", "Message sent")
        case "timeout": return PawL10n.tr("等待已超时", "Timed out")
        case "dismissed": return PawL10n.tr("已略过", "Skipped")
        default: return PawL10n.tr("等待已结束", "Wait ended")
        }
    }
}

private struct PawInboxMeadow: View {
    @ObservedObject var state: AppState
    let selector: String?
    let mood: PawMood
    var nonce = 0

    private var lead: RosterSlot? {
        let name = selector?.lowercased()
        if let name, let match = state.assignedSlots.first(where: {
            $0.displayName.lowercased() == name || $0.record?.id.lowercased() == name ||
            String(describing: $0.slot).lowercased() == name
        }) { return match }
        return state.assignedSlots.first
    }

    var body: some View {
        MeadowStageView(pets: [lead?.slot ?? .bai], skyMode: state.stageSky,
                        focusCalm: state.isFocusing, revision: state.stageRevision,
                        activity: nil, activityNonce: 0, clipRadius: 16,
                        reaction: mood, reactionNonce: nonce)
            .frame(width: 254, height: 176)
            .overlay(alignment: .topLeading) {
                Text(verbatim: lead?.displayName ?? "爪爪")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .padding(10).allowsHitTesting(false)
            }
            .accessibilityLabel("点击草地，\(lead?.displayName ?? "宠物")会扑过去")
    }
}

private struct PawLocalPreview: View {
    @ObservedObject var state: AppState
    private enum Example: CaseIterable {
        case ask, work, ime
        var title: String {
            switch self {
            case .ask: return PawL10n.tr("帮我选", "Ask")
            case .work: return PawL10n.tr("报进度", "Progress")
            case .ime: return PawL10n.tr("输入建议", "Hints")
            }
        }
    }
    @PawViewState private var example: Example = .ask
    @PawViewState private var selection: String?
    @PawViewState private var run = 0
    @PawViewState private var progress = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var mood: PawMood {
        if selection != nil { return .happy }
        switch example {
        case .ask: return .alert
        case .work: return progress == 100 ? .success : .working
        case .ime: return .curious
        }
    }

    var body: some View {
        PawCard(padding: 14, radius: 26) {
            HStack(spacing: 22) {
                PawInboxMeadow(state: state, selector: nil, mood: mood, nonce: run)
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 10) {
                        Label(PawL10n.tr("本机演示", "Local demo"), systemImage: "play.circle")
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(PawTheme.muted)
                            .fixedSize()
                        if example == .ask && !state.isFocusing {
                            Button { state.startMeadowDemo() } label: {
                                HStack(spacing: 4) {
                                    Text(PawL10n.tr("到草坪体验", "Try in meadow"))
                                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PawTheme.accent)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(PawTheme.accentSoft, in: Capsule())
                            }
                            .buttonStyle(.plain).fixedSize()
                            .help(PawL10n.tr("在草坪上和桌宠选一次周末去处，答案只留在本机", "Choose a weekend trip with your pet. Your answer stays on this Mac."))
                        }
                        Spacer(minLength: 2)
                        HStack(spacing: 3) {
                            ForEach(Example.allCases, id: \.self) { choice in
                                Button(choice.title) { start(choice) }
                                    .buttonStyle(PawDemoTab(selected: choice == example))
                                    .accessibilityAddTraits(choice == example ? .isSelected : [])
                            }
                        }
                        .padding(3).background(PawTheme.well, in: Capsule())
                    }
                    Group {
                        if let selection {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(verbatim: selection).font(.system(size: 17, weight: .semibold))
                                HStack(spacing: 12) {
                                    Text(PawL10n.tr("这次演示只在小屋里进行。", "This demo runs inside the house.")).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                                    Button(PawL10n.tr("再试一次", "Try again")) { start(example) }.buttonStyle(PawSoftButtonStyle(compact: true))
                                }
                            }
                        } else {
                            exampleContent
                        }
                    }.frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
                }
                .padding(.trailing, 12)
            }
        }
        .task(id: run) {
            guard example == .work else { return }
            for step in 1...20 {
                do { try await Task.sleep(for: .milliseconds(170)) } catch { return }
                progress = step * 5
            }
        }
    }

    @ViewBuilder private var exampleContent: some View {
        switch example {
        case .ask:
            VStack(alignment: .leading, spacing: 12) {
                Text(PawL10n.tr("周末想去哪儿？来选一个吧。", "Where should we go this weekend?")).font(.system(size: 18, weight: .semibold))
                HStack(spacing: 12) {
                    Button(PawL10n.tr("去公园散步", "A park walk")) { choose(PawL10n.tr("选好了，周末去公园散步！", "A walk in the park it is!")) }.buttonStyle(PawPrimaryButtonStyle())
                    Button(PawL10n.tr("去看展", "The gallery")) { choose(PawL10n.tr("选好了，周末去看展！", "We’re off to the gallery!")) }.buttonStyle(PawSoftButtonStyle())
                }
            }
        case .work:
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(progress == 100 ? PawL10n.tr("行程整理好了，出发吧！", "Plans ready. Let’s go!") : PawL10n.tr("正在整理周末行程…", "Planning our weekend…"))
                        .font(.system(size: 17, weight: .semibold))
                    Spacer()
                    if progress == 100 {
                        Button(PawL10n.tr("重播", "Replay")) { start(.work) }.buttonStyle(PawSoftButtonStyle(compact: true))
                    } else {
                        Text("\(progress)%").monospacedDigit()
                    }
                }
                ProgressView(value: Double(progress), total: 100).tint(PawTheme.mint)
                    .animation(reduceMotion ? nil : .linear(duration: 0.17), value: progress)
            }
        case .ime:
            VStack(alignment: .leading, spacing: 12) {
                Text(PawL10n.tr("“周末见” 用英文怎么说？", "How do I say “周末见” in English?")).font(.system(size: 17, weight: .semibold))
                Button { choose(PawL10n.tr("选中了 “See you this weekend!”", "You picked “See you this weekend!”")) } label: {
                    Label("See you this weekend!", systemImage: "character.bubble")
                }
                .buttonStyle(PawSoftButtonStyle())
            }
        }
    }

    private func start(_ choice: Example) {
        selection = nil
        example = choice
        progress = 0
        run &+= 1
    }

    private func choose(_ answer: String) {
        PawHaptics.tick()
        selection = answer
    }
}

private struct PawDemoTab: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: selected ? .semibold : .regular))
            .foregroundStyle(selected ? PawTheme.accent : PawTheme.muted)
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(selected || configuration.isPressed ? PawTheme.glassFillStrong : Color.clear, in: Capsule())
            .contentShape(Capsule())
    }
}

struct PawDeadline: View {
    let until: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tick in
            let seconds = max(0, Int(ceil(until.timeIntervalSince(tick.date))))
            Label(String(format: "%d:%02d", seconds / 60, seconds % 60), systemImage: "timer")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(seconds <= 10 ? PawTheme.danger : PawTheme.muted)
                .accessibilityLabel("剩余 \(seconds) 秒")
        }.fixedSize()
    }
}

private struct PawUnsentReplies: View {
    @ObservedObject var state: AppState
    @ObservedObject var drafts: PawInboxDrafts

    var body: some View {
        ForEach(drafts.unsent) { item in
            let name = state.bridgeHub?.codex.localName(for: item.source) ?? item.source
            PawCard(padding: 16, radius: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Label(item.unconfirmed ? "\(name) 的补充接收未确认" : "给 \(name) 的草稿未发送",
                              systemImage: item.unconfirmed ? "exclamationmark.bubble" : "doc.text")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        Button("复制草稿") {
                            guard drafts.unsent.contains(where: { $0.id == item.id }), item.until > Date() else { return }
                            NSPasteboard.general.clearContents()
                            let copied = NSPasteboard.general.setString(item.text, forType: .string)
                            state.showToast(copied ? "草稿已复制" : "复制失败，请选中文字重试", error: !copied)
                        }.buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                        Button { drafts.discard(item) } label: { Image(systemName: "xmark") }
                            .buttonStyle(.plain).accessibilityLabel("清除草稿").help("清除草稿")
                    }
                    Text(verbatim: item.text).font(.system(size: 13)).lineLimit(3).textSelection(.enabled)
                    HStack {
                        Text(item.unconfirmed ? "请先核对原会话，再决定是否重发。倒计时后清除草稿。" : "等待已结束。草稿只在小屋临时保留，倒计时后清除。")
                        PawDeadline(until: item.until)
                    }.font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                }
            }
        }
    }
}

private struct PawDraftField: View {
    let placeholder: String
    let target: PawInboxDrafts.Target
    let recipientName: String
    let limit: Int
    @ObservedObject var drafts: PawInboxDrafts
    let hub: PawBridgeHub
    var blocked: String? = nil
    let send: (String) -> Bool
    @PawViewState private var failed = false

    private var draft: Binding<String> { drafts.field(target, hub: hub) }
    private var trimmed: String { draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { PawBridgeJSON.validContent(trimmed, limit: limit) }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                TextField(placeholder, text: draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.plain)
                    .padding(10)
                    .background(NeuInsetSurface(radius: 12, depth: 2))
                    .accessibilityLabel("给 \(recipientName) 的回复")
                PawTaskIcon(symbol: "arrow.up", label: "发送给 \(recipientName)") {
                    if !trimmed.isEmpty && valid { failed = !send(trimmed) }
                }
                .disabled(!valid || trimmed.isEmpty || blocked != nil)
                .opacity(!valid || trimmed.isEmpty || blocked != nil ? 0.55 : 1)
                .fixedSize()
            }
            if let blocked {
                Text(verbatim: blocked).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
            } else if failed || !valid {
                Text(failed ? "发送失败，收件人可能已离开。" : "请控制在 \(limit) 字以内，并移除特殊控制字符。")
                    .font(.system(size: 12)).foregroundStyle(PawTheme.danger)
            }
        }
    }
}

private struct PawInboxQuestion: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    let question: PawAskRequest
    @PawViewState private var ready = false

    var body: some View {
        let receiver = hub.questionReceiver(question)
        let name = receiver?.displayName ?? question.source
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Label(name, systemImage: "questionmark.bubble.fill")
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(PawTheme.accent).lineLimit(2)
                    .help(name)
                Spacer()
                PawDeadline(until: question.expiresAt)
                Button("略过") {
                    guard state.canConfirmReply, hub.pendingAsk == question else { return }
                    hub.resolveAsk(id: question.id, status: "dismissed")
                }.buttonStyle(PawSoftButtonStyle(compact: true)).disabled(!ready)
                    .accessibilityLabel("略过 \(name) 的提问")
            }
            if let details = receiver?.displayDetails, !details.isEmpty {
                Text(verbatim: details).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
            }
            if let title = question.title {
                Text(verbatim: title).font(.system(size: 13, weight: .medium)).foregroundStyle(PawTheme.muted)
            }
            Text(verbatim: question.prompt).font(.system(size: 16.5, weight: .semibold)).textSelection(.enabled)
            if let detail = question.detail {
                Text(verbatim: detail).font(.system(size: 13)).lineSpacing(2).textSelection(.enabled)
            }
            if !question.actions.isEmpty {
                PawFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(question.actions) { action in
                        Button { _ = respond(choice: action) } label: {
                            Text(verbatim: action.label).fixedSize(horizontal: false, vertical: true)
                        }
                        .buttonStyle(PawActionButtonStyle(style: action.style))
                        .disabled(!ready)
                        .accessibilityLabel("回复 \(name)，\(action.label)")
                    }
                }
            }
            if question.allowInput {
                PawDraftField(placeholder: question.inputPlaceholder ?? "写下你的回复…", target: .init(question),
                              recipientName: name, limit: 500, drafts: state.inboxDrafts, hub: hub) {
                    respond(text: $0)
                }
            }
            Text("回复仅发给当前提问方，请核对来源。")
                .font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
            if hub.questions.count > 1 {
                Text(verbatim: "另有 \(hub.questions.count - 1) 个问题等你回复 · " +
                    hub.questions.dropFirst().map { hub.questionReceiver($0)?.displayName ?? $0.source }.joined(separator: "、"))
                    .lineLimit(2).font(.system(size: 12, weight: .medium)).foregroundStyle(PawTheme.muted)
            }
        }
        .task {
            do { try await Task.sleep(for: .milliseconds(340)) } catch { return }
            ready = true
        }
    }

    private func respond(choice: PawAskAction? = nil, text: String? = nil) -> Bool {
        ready && state.reply(question, choice: choice, text: text)
    }
}

private struct PawInboxMessage: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    let receiver: PawCommandReceiver

    var body: some View {
        let task = receiver.isDesktopTask
        let status = hub.displayStatuses.singleTask(for: receiver.source)
        let full = task && hub.codex.pendingCount(for: receiver.id) >= PawCodexTasks.maxPending
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Label(task ? receiver.displayName : "传话给 " + receiver.displayName, systemImage: task ? "pencil" : "paperplane.fill")
                    .font(.system(size: 14.5, weight: .semibold)).lineLimit(2).truncationMode(.middle)
                    .help(receiver.displayName)
                Spacer()
                if task, let url = hub.codex.threadURL(for: receiver.id) {
                    Button {
                        guard hub.codex.threadURL(for: receiver.id) == url else { return }
                        if !NSWorkspace.shared.open(url) { state.showToast("打开失败，请在 Codex 侧栏找到原会话", error: true) }
                    } label: { Label("原会话", systemImage: "arrow.up.right") }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                    .accessibilityLabel("在 Codex 中打开 \(receiver.displayName)")
                } else if !task { PawDeadline(until: receiver.expiresAt) }
                Button(task ? "停止跟随" : "结束等待") {
                    if state.canConfirmReply { state.inboxDrafts.end(receiver, hub: hub) }
                }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                    .accessibilityLabel((task ? "停止跟随 " : "结束等待 ") + receiver.displayName)
                    .help(task ? "仅结束这次联动，Codex 会继续执行。未取走的补充会保留 5 分钟。" : "关闭这次传话")
            }
            if task, !receiver.displayDetails.isEmpty {
                Text(verbatim: "Codex · " + receiver.displayDetails).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
            }
            if task, let status {
                HStack {
                    Text(verbatim: status.label).font(.system(size: 13.5, weight: .medium))
                    if let value = status.progress {
                        ProgressView(value: value).tint(PawTheme.mint).frame(maxWidth: 100)
                        Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                    }
                }.foregroundStyle(PawTheme.mint)
            }
            PawDraftField(placeholder: task ? "输入新指令…" : "只发给这位助手，一次一条…", target: .init(receiver),
                          recipientName: receiver.displayName, limit: 240, drafts: state.inboxDrafts, hub: hub,
                          blocked: full ? "5 条补充都在排队，等 Codex 取走后可以继续发送。" : nil) { message in
                guard state.canConfirmReply else { return false }
                let ok = state.inboxDrafts.send(message, to: receiver, hub: hub)
                let receipt = task ? receiver.sendingLabel : "已传给 \(receiver.displayName)"
                state.showToast(ok ? receipt : "未能发送，请检查任务是否仍在进行", error: !ok)
                return ok
            }
            Text(task ? receiver.deliveryNote : "也可以在其他应用里选中文字，右键选「服务」→「用爪爪发送所选文字…」。")
                .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
        }
    }
}

private struct PawConnectionGuide: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    let setup: PawAgentSetup
    let illustrated: Bool

    private typealias Host = PawAgentSetup.Host
    private struct Registration: Identifiable {
        let host: Host
        let executable: URL
        var id: Host { host }
    }

    private var host: Host { state.setupHost }
    @PawViewState private var pending: Registration?
    private var registering: Bool { state.registrationPending }
    private var results: [Host: PawAgentSetup.Result] { state.setupResults }
    @PawViewState private var details = false
    @PawViewState private var openDuringTask = false

    // Activity labels are self-reported. Confirm tool paths separately via
    // an explicit check or registration, and keep both hints in memory.
    private static func activity(for host: Host, events: [PawBridgeEvent]) -> String? {
        guard host == .codex || host == .claude else { return nil }
        let name = host.rawValue.lowercased()
        var received = false
        for event in events.reversed() {
            let source = event.source.lowercased()
            guard source == name || (host == .codex && source.hasPrefix("codex · ")) || (host == .claude && source == "claude-code") else { continue }
            switch event.type {
            case "codex.collected": return "本次 Codex 已取走补充"
            case "ask.resolved" where event.payload["status"] == "answered",
                 "listen.closed" where event.payload["status"] == "received":
                return "本次已与「\(host.rawValue)」互动"
            case "say", "status.updated", "ask.opened", "ask.queued", "listen.opened", "ime.hint":
                received = true
            default: break
            }
        }
        return received ? "本次已收到「\(host.rawValue)」的消息" : nil
    }

    var body: some View {
        PawCard(padding: illustrated ? 14 : 18, radius: 26) {
            if !illustrated && !registering && pending == nil && !details && !openDuringTask {
                Button { openDuringTask = true } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(PawTheme.muted)
                        Label(PawL10n.tr("连接其他应用", "Connect other apps"), systemImage: "link.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text(PawL10n.tr("助手、输入法与快捷指令", "Agents, input methods and Shortcuts")).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                guide
            }
        }
        .onChange(of: illustrated) { _, resting in
            if resting { openDuringTask = false }
        }
        .alert(item: $pending) { registration in
            let name = registration.host.rawValue
            return Alert(title: Text(PawL10n.tr("添加到 \(name)？", "Add Pawside to \(name)?")),
                         message: Text(PawL10n.tr("会调用 \(registration.executable.path) 在当前用户的 \(name) 配置中添加 pawside。助手可以通过爪爪报告进度、向你提问，并接收你主动发出的回复。", "This runs \(registration.executable.path) to add pawside to your \(name) configuration. The agent can report progress, ask questions and receive replies you choose to send.")),
                         primaryButton: .default(Text(PawL10n.tr("添加爪爪", "Add Pawside"))) { register(registration) },
                         secondaryButton: .cancel(Text(PawL10n.tr("取消", "Cancel"))))
        }
    }

    private var guide: some View {
        let activity = Self.activity(for: host, events: hub.recentEvents)
        return HStack(spacing: 22) {
            if illustrated { PawInboxMeadow(state: state, selector: nil, mood: .happy) }
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    if illustrated {
                        Text(PawL10n.tr("连接应用", "Connect an app")).font(.system(size: 15, weight: .semibold))
                    } else {
                        Button { openDuringTask = false; details = false } label: {
                            Label("收起", systemImage: "chevron.up").font(.system(size: 13, weight: .medium))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    HStack(spacing: 3) {
                        ForEach(Host.allCases) { item in
                            Button(item.rawValue) { state.setupHost = item; details = false }
                                .buttonStyle(PawDemoTab(selected: item == host))
                                .accessibilityAddTraits(item == host ? .isSelected : [])
                        }
                    }
                    .padding(3).background(PawTheme.well, in: Capsule())
                }
                if host == .ime { inputGuide }
                else if host == .codex {
                    PawCodexDesktopGuide(state: state, hub: hub, setup: setup, activity: activity)
                } else if host == .dsh {
                    PawDshGuide(state: state, hub: hub, setup: setup)
                } else { agentGuide(activity: activity) }
                DisclosureGroup(isExpanded: $details) {
                    VStack(alignment: .leading, spacing: 10) {
                        if host == .codex {
                            note("仅需手动调用桌宠工具时，可单独登记 MCP。")
                            agentGuide(activity: activity)
                        }
                        Text(verbatim: setup.cliPath).font(.system(size: 11.5, design: .monospaced))
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        PawFlowLayout(spacing: 10, lineSpacing: 10) {
                            copyButton("复制工具路径", setup.cliPath)
                            if host != .ime && host != .dsh {
                                if host != .other {
                                    if results[host]?.succeeded ?? (activity != nil) {
                                        Button("核对并添加…") {
                                            if let url = results[host]?.registeredTool ?? setup.executableURL(host) {
                                                pending = Registration(host: host, executable: url)
                                            } else {
                                                chooseProgram(host)
                                            }
                                        }
                                        .buttonStyle(PawSoftButtonStyle(compact: true))
                                        .disabled(registering)
                                        .help("核对工具路径，确认后将爪爪添加到 \(host.rawValue)。保留已有的同名配置。")
                                    }
                                    if setup.executableURL(host) != nil || results[host]?.succeeded == true {
                                        Button("另选命令行工具…") { chooseProgram(host) }
                                            .buttonStyle(PawSoftButtonStyle(compact: true))
                                            .disabled(registering)
                                    }
                                    Button("复制手动配置") { copyConfig() }.buttonStyle(PawSoftButtonStyle(compact: true))
                                    if let command = host.removal(using: results[host]) {
                                        copyButton("复制移除命令", command).disabled(registering)
                                    }
                                    if host != .codex {
                                        Button("复制自动进度配置") { copyConfig(hooks: true) }
                                            .buttonStyle(PawSoftButtonStyle(compact: true))
                                    }
                                }
                            }
                            copyButton("复制终端提问示例", PawAgentSetup.quote(setup.cliPath) + " ask '周末去哪儿？' --actions '公园,展馆' --timeout 45")
                            if let url = Bundle.main.url(forResource: "README", withExtension: "md", subdirectory: "Integrations") {
                                Button("查看接入文件") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                    .buttonStyle(PawSoftButtonStyle(compact: true))
                            }
                        }
                        if host == .claude {
                            note("自动进度可按需合并到 ~/.claude/settings.json。助手会把事件交给本机工具，桌宠只显示简短状态。保留已有配置，按助手提示确认信任。")
                        }
                        if host == .dsh {
                            note("插件由上方管理。移动爪爪后，请在对应 profile 更新插件链接；MCP 的命令路径可在该 profile 的 patch 中核对。关闭连接会保留 profile 中的插件。")
                        } else {
                            note("移动爪爪后，请同步更新工具路径。关闭连接会保留配置。移除时，请在助手里核对并删除自己添加的爪爪配置。")
                        }
                    }.padding(.top, 10)
                } label: {
                    Text("工具路径与手动配置").font(.system(size: 12.5, weight: .medium))
                }
            }.padding(.trailing, illustrated ? 8 : 0)
        }
    }

    @ViewBuilder private func agentGuide(activity: String?) -> some View {
        let offerTask = results[host]?.succeeded ?? (activity != nil)
        let seconds = results[host]?.replySeconds ?? 45
        let duration = seconds.isMultiple(of: 60) ? "\(seconds / 60) 分钟" : "\(seconds) 秒"
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                if let activity {
                    Label(activity, systemImage: "bubble.left.and.bubble.right")
                        .font(.system(size: 13.5, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if host == .codex && results[host] == nil && setup.executableURL(host) != nil {
                        note("名称由助手提供。点下方「检查 Codex」核对路径和可用回复时间。")
                    } else {
                        note("名称由助手提供。可在「工具路径与手动配置」核对登记。")
                    }
                }
                if host == .other {
                    note("将 MCP 配置合并到支持本机 stdio 的助手中，再新开会话。")
                } else if let result = results[host] {
                    Text(verbatim: activity != nil && result.succeeded ? "本次已确认登记路径。" : result.message)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(result.succeeded ? PawTheme.mint : PawTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                } else if host == .codex && activity == nil && setup.executableURL(host) != nil {
                    note("已经添加过，点下方「检查 Codex」核对路径。首次使用请点「添加到 Codex」。")
                } else if activity == nil {
                    note("将爪爪添加到 \(host.rawValue) 后，新开会话，试着让它通过桌宠提问或汇报进度。")
                }
                if !hub.settings.allowInteractiveAsk {
                    note("提问和传话已关闭，可在「互动与隐私」中开启。")
                }
            }
            PawFlowLayout(spacing: 10, lineSpacing: 8) {
                if registering {
                    ProgressView().controlSize(.small)
                } else if host == .other {
                    Button("复制 MCP 配置") { copyConfig() }.buttonStyle(PawPrimaryButtonStyle()).fixedSize()
                } else if !offerTask, let url = setup.executableURL(host) {
                    Button("添加到 \(host.rawValue)") { pending = Registration(host: host, executable: url) }
                        .buttonStyle(PawPrimaryButtonStyle()).fixedSize()
                } else if !offerTask {
                    Button("选择命令行工具…") { chooseProgram(host) }
                        .buttonStyle(PawSoftButtonStyle()).fixedSize()
                }
                if hub.settings.allowInteractiveAsk {
                    copyButton("复制完整任务", setup.taskPrompt(host, seconds: seconds), primary: offerTask)
                        .help("粘贴到助手的新会话，让宠物带你一起写一句自我介绍。")
                    copyButton("复制提问示例", setup.userPrompt(host, seconds: seconds))
                    copyButton("复制传话示例", setup.listenPrompt(host, seconds: seconds))
                        .help("粘贴到助手的新会话。助手等候时，可在桌宠旁输入，或选中文字通过系统服务发送。")
                } else {
                    copyButton("复制示例提示词", "请调用爪爪的 paw_say，让桌宠告诉我一条散步建议。")
                }
            }
            if hub.settings.allowInteractiveAsk {
                note("把完整任务粘贴到助手的新会话，给宠物写一句自我介绍。先选语气，再点铅笔图标，比如「喜欢追泡泡」。两次回复各有 \(duration)。")
            }
        }
        if !offerTask, let tool = host.executable, setup.executableURL(host) == nil {
            note("请从安装位置选择 \(tool) 文件，或展开手动配置。合并配置前，请检查是否已有指向该工具的配置。")
        }
    }

    private var inputGuide: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label((hub.imeSourceName ?? hub.imeBadge).map { "当前输入源 · " + $0 } ?? "切换时显示输入源", systemImage: "keyboard")
                    .font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(1)
                    .help(hub.imeSourceName ?? "切换输入法时在桌宠旁显示名称")
                Spacer()
                Toggle("切换提示", isOn: Binding(
                    get: { hub.settings.showIMESwitchBadge },
                    set: { value in hub.updateSettings { $0.showIMESwitchBadge = value } }
                )).toggleStyle(PawSwitchStyle(showsLabel: true))
            }
            note("把示例粘贴到「快捷指令」的「运行 Shell 脚本」中，或由写作应用主动传入建议。点选后复制，由你决定何时粘贴。")
            PawFlowLayout(spacing: 10, lineSpacing: 8) {
                copyButton("复制输入建议示例", setup.imeExample)
                if hub.settings.allowShortcuts {
                    copyButton("复制系统链接示例", "pawside://say?text=Hello&mood=happy")
                }
                Button("试试点选复制") {
                    hub.showIMEHint(source: "爪爪演示", badge: "译", text: "选一句复制", suggestions: [
                        PawAskAction(id: "zh", label: "周五见！"), PawAskAction(id: "en", label: "See you Friday!")
                    ], ttl: 30)
                    state.openAIHub()
                }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                .disabled(hub.activeIMEHint != nil || hub.pendingAsk != nil)
            }
        }
    }

    private func chooseProgram(_ host: Host) {
        guard let name = host.executable else { return }
        let panel = NSOpenPanel()
        panel.message = "请选择你信任的 \(host.rawValue) 命令行工具「\(name)」。下一步核对路径后再添加。"
        panel.prompt = "核对路径"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.lastPathComponent == name, FileManager.default.isExecutableFile(atPath: url.path) else {
            state.showToast("请选择名为 \(name) 的可执行文件", error: true)
            return
        }
        pending = Registration(host: host, executable: url)
    }

    private func register(_ registration: Registration) {
        guard hub.isRunning && !registering else { return }
        state.registrationPending = true
        let config = setup
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                config.register(registration.host, executable: registration.executable)
            }.value
            state.setupResults[registration.host] = result
            state.registrationPending = false
            state.showToast(result.message, error: !result.succeeded)
        }
    }

    private func copyConfig(hooks: Bool = false) {
        let config = setup, selected = host
        Task {
            let text = await Task.detached(priority: .userInitiated) {
                config.configuration(selected, hooks: hooks)
            }.value
            guard let text else { state.showToast("读取配置失败，请检查应用是否完整", error: true); return }
            copy(text, title: "配置")
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func copyButton(_ title: String, _ value: String, primary: Bool = false) -> some View {
        let button = Button(title) { copy(value, title: String(title.dropFirst(2))) }
        if primary {
            button.buttonStyle(PawPrimaryButtonStyle()).fixedSize()
        } else {
            button.buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
        }
    }

    private func copy(_ value: String, title: String) {
        NSPasteboard.general.clearContents()
        let ok = NSPasteboard.general.setString(value, forType: .string)
        state.showToast(ok ? "已复制\(title)" : "复制失败，请重试", error: !ok)
    }
}
