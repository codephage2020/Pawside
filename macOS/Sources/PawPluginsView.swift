import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PluginSheet: Identifiable {
    enum Kind { case add, edit, review, detail }
    let kind: Kind
    let plugin: PawPlugin
    var origin: PawPluginOrigin? = nil
    var suppliedByApp = false
    var id: String { plugin.id }
}

extension PawMarketListing {
    // The bundled package is pinned by the app. A stale or altered catalog
    // must never redirect another package to this privileged review.
    func matchingBundledCodex() -> PawPlugin? {
        guard id == PawPlugin.codexID, allowed, origin == PawPlugin.codexOrigin,
              let plugin = try? PawPlugin.bundledCodex(), plugin.isCodex, plugin.summary == summary else { return nil }
        return plugin
    }
}

private struct PluginNotice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    var action: String? = nil
    var destructive = true
    var confirm: (() -> Void)? = nil
}

private enum PluginPage: String, CaseIterable, Identifiable {
    case builtIn = "内置", discover = "发现", installed = "已安装"
    var id: Self { self }
    var title: String {
        switch self {
        case .builtIn: return PawL10n.tr("内置", "Built-in")
        case .discover: return PawL10n.tr("发现", "Discover")
        case .installed: return PawL10n.tr("已安装", "Installed")
        }
    }
}

private enum PluginCategory: String, CaseIterable, Identifiable {
    case all = "全部", typing = "打字", activate = "切换应用", events = "应用事件"
    var id: Self { self }
    var title: String {
        switch self {
        case .all: return PawL10n.tr("全部", "All")
        case .typing: return PawL10n.tr("打字", "Typing")
        case .activate: return PawL10n.tr("切换应用", "App Switch")
        case .events: return PawL10n.tr("应用事件", "App Events")
        }
    }
    func includes(_ item: PawPlugin) -> Bool {
        switch self {
        case .all: return true
        case .typing: return item.automatic(.typing) != nil
        case .activate: return item.automatic(.activate) != nil
        case .events: return !item.external.isEmpty
        }
    }
}

private extension PawPlugin {
    var appName: String? {
        guard let bundleID else { return nil }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return bundleID }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func matches(_ search: String) -> Bool {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return ([name, id, appName ?? "", summary ?? "", bundleID ?? ""] +
                rules.flatMap { [$0.event, $0.label ?? "", $0.action.title, $0.triggerDisplayName ?? ""] })
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct PawPluginsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    @ObservedObject var plugins: PawPlugins
    @StateObject private var market = PawPluginMarket.shared
    @PawViewState private var page = PluginPage.builtIn
    @PawViewState private var marketCategory: String?
    @PawViewState private var request: PawMarketListing?
    @FocusState private var searching: Bool
    @PawViewState private var search = ""
    @PawViewState private var category = PluginCategory.all
    @PawViewState private var alphabetical = false
    @PawViewState private var discoveries = [PawPlugin]()
    @PawViewState private var bundledCodex: PawPlugin?
    @PawViewState private var sheet: PluginSheet?
    @PawViewState private var settingsAfterInstall: String?
    @PawViewState private var notice: PluginNotice?
    @PawViewState private var enableTypingAfterReview = false
    @PawViewState private var trial = ""
    @PawViewState private var beat = 0
    @PawViewState private var targeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var leadName: String { state.assignedSlots.first?.displayName ?? "毛孩子" }
    private var examples: URL? { Bundle.main.resourceURL?.appendingPathComponent("Integrations/plugins") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let warning = plugins.loadWarning {
                HStack {
                    Text(warning).font(.callout).foregroundStyle(PawTheme.danger).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button(PawL10n.tr("备份并重置…", "Backup & Reset…")) { recoverSettings() }
                }.padding(.horizontal, 12)
            }
            if let issue = hub.codexMigrationIssue {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(PawTheme.danger)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12)
            }
            toolbar
            switch page {
            case .builtIn: typingCard; builtins
            case .discover: discover
            case .installed: installed
            }
            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                Text(PawL10n.tr("可拖入 .pawplugin 文件，查看规则后再安装。", "Drop a .pawplugin file to inspect its rules before installing."))
                Spacer()
                Button(PawL10n.tr("本地示例", "Examples"), systemImage: "folder") {
                    if let examples { NSWorkspace.shared.open(examples) }
                }.buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                if let community = URL(string: "https://github.com/codephage2020/Pawside/blob/main/plugin/CONTRIBUTING.md") {
                    Link(destination: community) { Label(PawL10n.tr("参与共建", "Contribute"), systemImage: "person.2") }
                        .foregroundStyle(PawTheme.accent).padding(.leading, 8)
                }
                if page != .discover { PluginDeveloperMenu(documentation: market.documentationURL) }
            }
            .font(.system(size: 12)).foregroundStyle(PawTheme.muted).padding(.horizontal, 12)
        }
        .foregroundStyle(PawTheme.ink)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 25).strokeBorder(PawTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard urls.count == 1, let url = urls.first, url.isFileURL else { return false }
            review(url)
            return true
        } isTargeted: { targeted = $0 }
        .onAppear {
            if bundledCodex == nil { bundledCodex = try? PawPlugin.bundledCodex() }
            guard let examples, discoveries.isEmpty else { return }
            let urls = (try? FileManager.default.contentsOfDirectory(at: examples, includingPropertiesForKeys: nil)) ?? []
            discoveries = urls.filter { $0.pathExtension == "pawplugin" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .compactMap { try? PawPlugin.read($0) }
                .sorted { $0.rules.count > $1.rules.count }
        }
        .onChange(of: state.pluginImportURL, initial: true) { _, _ in receiveFile() }
        .onChange(of: state.pluginMarketID, initial: true) { _, _ in receiveMarketLink() }
        .onChange(of: state.pluginSettingsID, initial: true) { _, _ in receiveSettingsLink() }
        .onChange(of: followsMarket, initial: true) { _, visible in
            // Share one index refresh across rapid tab changes. A preview
            // download below remains owned by the page that requested it.
            if visible { Task { [market] in await market.refresh() } }
        }
        .task(id: request) {
            guard let selected = request else { return }
            await previewDownload(selected)
        }
        .onDisappear { request = nil }
        .sheet(item: $sheet, onDismiss: {
            if enableTypingAfterReview && !state.keyboardEnabled { state.onToggleKeyboard?() }
            enableTypingAfterReview = false
            receiveFile()
            receiveMarketLink()
            if let target = settingsAfterInstall {
                settingsAfterInstall = nil
                if sheet == nil, state.pluginSettingsID == nil { state.pluginSettingsID = target }
            }
            receiveSettingsLink()
        }) { item in
            PawPluginReview(state: state, plugins: plugins, item: item) { enable, saved in
                if saved && item.kind != .detail {
                    navigate(.installed)
                    if item.plugin.isCodex { settingsAfterInstall = item.id }
                }
                enableTypingAfterReview = enable
                sheet = nil
            }
        }
        .alert(item: $notice) { item in
            if let action = item.action, let confirm = item.confirm {
                return Alert(title: Text(item.title), message: Text(item.message),
                             primaryButton: item.destructive ? .destructive(Text(action), action: confirm)
                                : .default(Text(action), action: confirm),
                             secondaryButton: .cancel(Text(PawL10n.tr("取消", "Cancel"))))
            }
            return Alert(title: Text(item.title), message: Text(item.message), dismissButton: .default(Text(PawL10n.tr("好", "OK"))))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            NeuSegmentedPicker(items: PluginPage.allCases, selection: Binding(get: { page }, set: { navigate($0) }),
                               title: { $0 == .installed ? "\($0.title) · \(plugins.installed.count)" : $0.title },
                               compact: true).frame(width: 272)
            Spacer(minLength: 0)
            if page != .builtIn {
                HStack(spacing: 6) {
                    Button { searching = true } label: {
                        Image(systemName: "magnifyingglass").foregroundStyle(PawTheme.muted)
                    }.buttonStyle(.plain).accessibilityLabel(PawL10n.tr("搜索插件", "Search plugins")).keyboardShortcut("f")
                    TextField(PawL10n.tr("搜索插件、作者或应用", "Search plugins, authors or apps"), text: $search)
                        .focused($searching)
                        .textFieldStyle(.plain).font(.system(size: 12.5))
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).accessibilityLabel(PawL10n.tr("清除搜索", "Clear search"))
                    }
                }.padding(.horizontal, 10).frame(minWidth: 132, maxWidth: 235, minHeight: 32)
                    .background(NeuInsetSurface(radius: 11, depth: 2))
            }
            Button(PawL10n.tr("导入插件", "Import"), systemImage: "square.and.arrow.down", action: importFile)
                .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
            Button(PawL10n.tr("关联应用", "Link App"), systemImage: "plus", action: chooseApp)
                .buttonStyle(PawPrimaryButtonStyle()).fixedSize()
        }
    }

    private var typingCard: some View {
        PawCard(padding: 14, radius: 26) {
            HStack(spacing: 22) {
                PawPluginStage(state: state, beat: beat)
                    .frame(width: 234, height: 150)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Text(PawL10n.tr("打字陪伴", "Typing Companion")).font(.system(size: 17, weight: .bold))
                        Spacer()
                        Picker(PawL10n.tr("跟打范围", "Typing Scope"), selection: Binding(get: { plugins.linkedTypingOnly }, set: { value in
                            attempt { try plugins.setLinkedTypingOnly(value) }
                        })) {
                            Text(PawL10n.tr("所有应用", "All Apps")).tag(false)
                            Text(PawL10n.tr("仅关联应用", "Linked Apps")).tag(true)
                        }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 190)
                        .accessibilityLabel(PawL10n.tr("跟打范围", "Typing Scope"))
                        Toggle(PawL10n.tr("打字陪伴", "Typing Companion"), isOn: Binding(get: { state.keyboardEnabled }, set: { _ in state.onToggleKeyboard?() }))
                            .toggleStyle(PawSwitchStyle())
                    }
                    Text(typingExplanation)
                        .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Image(systemName: "keyboard").font(.system(size: 16)).foregroundStyle(PawTheme.muted)
                        TextField("在这里试打，看看\(leadName)的爪子", text: $trial)
                            .textFieldStyle(.plain).font(.system(size: 13))
                            .onChange(of: trial) { _, value in
                                if !value.isEmpty { beat &+= 1 }
                                if value.count > 96 { trial = String(value.suffix(64)) }
                            }
                            .onSubmit { trial = "" }
                        Button {
                            if trial.isEmpty { beat &+= 1 } else { trial = "" }
                        } label: {
                            Image(systemName: trial.isEmpty ? "play.circle.fill" : "xmark.circle.fill")
                                .font(.system(size: 17)).foregroundStyle(trial.isEmpty ? PawTheme.accent : PawTheme.muted)
                                .frame(width: 26, height: 27).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help(trial.isEmpty ? "试敲一下" : "清空试打内容")
                        .accessibilityLabel(trial.isEmpty ? "试敲一下" : "清空试打内容")
                    }
                    .padding(.leading, 12).padding(.trailing, 6).padding(.vertical, 5)
                    .background(NeuInsetSurface(radius: 12, depth: 2))
                    Text(reduceMotion ? "系统已开启减弱动态效果，预览保持静止。" :
                            state.isFocusing ? "专注中，预览暂时休息。" : "试打只在这片草地生效，离开后清空。")
                        .font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
                }
                .padding(.trailing, 8)
            }
        }.onDisappear { trial = "" }
    }

    private var typingExplanation: String {
        if plugins.linkedTypingOnly && !plugins.hasTypingBindings {
            return "点「关联应用」，选一个写作工具并设置打字动作。"
        }
        if plugins.linkedTypingOnly { return "只在设了打字动作的应用里响应。爪爪在本机按节奏拍爪。" }
        return "开启后，\(leadName)会跟着打字节奏敲键盘。单独关联的应用按各自的动作来。"
    }

    private var builtins: some View {
        PawCard(padding: 17, radius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                pluginRow(plugins.companion)
                NeuGrooveDivider()
                HStack(spacing: 12) {
                    PluginIcon(symbol: "character.bubble")
                    labels("输入源提示", hasInputPlugin ? "匹配插件时，优先使用插件的标记设置。" :
                                "切换输入法时，宠物举起语言小标记。")
                    Spacer()
                    Toggle("输入源提示", isOn: Binding(get: { hub.settings.showIMESwitchBadge }, set: { value in
                        hub.updateSettings { $0.showIMESwitchBadge = value }
                    })).toggleStyle(PawSwitchStyle())
                        .disabled(!hub.isRunning)
                }.padding(.top, 12)
                if !hub.isRunning {
                    NeuGrooveDivider().padding(.top, 14)
                    HStack(spacing: 10) {
                        Image(systemName: "link")
                        Text("内置功能需要开启本机连接。输入法插件、切换应用和跟打可单独使用。")
                        Spacer()
                        Button("前往 AI 互联", systemImage: "arrow.up.right") { state.openAIHub() }
                            .buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                    }.font(.system(size: 12)).foregroundStyle(PawTheme.muted).padding(.top, 14)
                }
            }
        }
    }

    private var codexBusy: Bool {
        hub.receivers.contains(where: \.isDesktopTask) || hub.questions.contains { $0.desktopTask == true }
            || state.inboxDrafts.unsent.contains(where: \.desktop)
    }

    private var codexPauseWarning: String {
        "Codex 会继续工作。爪爪将结束任务跟随和提问，并清除排队中的补充和桌面任务草稿。请先复制要保留的文字。"
    }

    private var hasMarketInstalls: Bool { plugins.installed.contains { $0.origin != nil } }
    private var followsMarket: Bool { page == .discover || (page == .installed && hasMarketInstalls) }
    private var hasInputPlugin: Bool { plugins.installed.contains { $0.enabled && $0.effective.usesInputSource } }
    private var marketBusy: Bool { request != nil || market.loadingID != nil }

    private func navigate(_ target: PluginPage, query: String = "") {
        request = nil
        searching = false
        category = .all
        marketCategory = nil
        search = query
        page = target
    }

    private func receiveMarketLink() {
        guard sheet == nil, let query = state.pluginMarketID else { return }
        state.pluginMarketID = nil
        navigate(.discover, query: query)
    }

    private func receiveSettingsLink() {
        guard sheet == nil, let id = state.pluginSettingsID else { return }
        state.pluginSettingsID = nil
        if let entry = plugins.entry(id) {
            navigate(.installed)
            showDetails(entry)
        } else {
            navigate(.discover, query: id)
        }
    }

    private func showDetails(_ entry: PawPlugins.Entry) {
        request = nil
        sheet = PluginSheet(kind: entry.personal ? .edit : .detail, plugin: entry.plugin, origin: entry.origin)
    }

    private func selectListing(_ listing: PawMarketListing) {
        guard !marketBusy, sheet == nil else { return }
        let current = plugins.entry(listing.id)
        switch listing.state(for: current) {
        case .installed, .newer:
            if let current { showDetails(current) }
        case .conflict:
            let local = current?.origin.map { "\($0.author) · \($0.source)" } ?? "本机导入"
            notice = PluginNotice(title: "请核对同一标识的插件",
                                  message: "已安装「\(current?.plugin.name ?? listing.id)」来自\(local)。市场版本来自 \(listing.author) · \(listing.origin.source)。来源、作者或同一版本的内容有差异，已保留现有插件。",
                                  action: "查看已安装", destructive: false) {
                if let entry = plugins.entry(listing.id) { showDetails(entry) }
            }
        case .available, .update:
            request = listing
        }
    }

    private func previewDownload(_ selected: PawMarketListing) async {
        defer { if !Task.isCancelled && request == selected { request = nil } }
        do {
            let plugin = try await market.fetch(selected)
            guard !Task.isCancelled, request == selected, sheet == nil else { return }
            guard market.listings.contains(selected) else {
                throw PawPlugin.Invalid("市场已更新。请重新选择插件，核对最新版本。")
            }
            sheet = PluginSheet(kind: .review, plugin: plugin, origin: selected.origin)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled,
                  request == selected, sheet == nil else { return }
            if market.listings.contains(selected), let plugin = selected.matchingBundledCodex() {
                notice = PluginNotice(title: "无法预览「\(selected.name)」的在线版本",
                                      message: error.localizedDescription + "\n\n爪爪随附的官方版本已通过校验，与目录中的版本和摘要一致。可先预览，再决定是否安装。",
                                      action: "查看随附版", destructive: false) {
                    guard sheet == nil, request == nil, market.listings.contains(selected) else { return }
                    sheet = PluginSheet(kind: .review, plugin: plugin, origin: selected.origin, suppliedByApp: true)
                }
                return
            }
            notice = PluginNotice(title: "暂时无法预览「\(selected.name)」", message: error.localizedDescription,
                                  action: "重试", destructive: false) {
                if market.listings.contains(selected) { selectListing(selected) }
            }
        }
    }

    private var online: some View {
        let clean = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = market.listings.filter { entry in
            (marketCategory == nil || marketCategory == entry.category) &&
            (clean.isEmpty || [entry.name, entry.author, entry.id, entry.summary, entry.category]
                .contains(where: { $0.localizedCaseInsensitiveContains(clean) }))
        }
        return VStack(alignment: .leading, spacing: 8) {
            MarketHeader(market: market, filter: $marketCategory, busy: marketBusy)
            if let note = market.notice {
                Label(note, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
            if !matches.isEmpty {
                let columns = matches.count == 1 ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 364), spacing: 14)]
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(matches) { listing in
                        MarketCard(listing: listing, installed: plugins.entry(listing.id),
                                   loading: request?.id == listing.id || market.loadingID == listing.id) {
                            selectListing(listing)
                        }.disabled(marketBusy)
                    }
                }
            } else if market.isLoading || !market.listings.isEmpty || market.notice == nil {
                Text(market.isLoading ? "正在获取插件目录…" : market.listings.isEmpty ?
                     "此来源还没有上架插件。" : "在线市场没有匹配的插件。")
                    .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted).padding(.horizontal, 6)
            }
        }
    }

    @ViewBuilder private var offlineCodex: some View {
        let origin = PawPlugin.codexOrigin
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if let plugin = bundledCodex,
           !market.listings.contains(where: { $0.id == plugin.id && $0.allowed }),
           plugin.matches(query) || origin.author.localizedCaseInsensitiveContains(query) || "开发".contains(query) {
            let listing = PawMarketListing(id: plugin.id, name: plugin.name, version: plugin.version,
                                           summary: plugin.summary ?? "", author: origin.author, category: "开发",
                                           sha256: origin.sha256, source: origin.source)
            VStack(alignment: .leading, spacing: 8) {
                Label("官方插件 · 离线可用", systemImage: "checkmark.shield")
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(PawTheme.muted)
                MarketCard(listing: listing, installed: plugins.entry(plugin.id), loading: false) {
                    request = nil
                    if let installed = plugins.entry(plugin.id) { showDetails(installed) }
                    else { sheet = PluginSheet(kind: .review, plugin: plugin, origin: origin, suppliedByApp: true) }
                }
            }
        }
    }

    private var discover: some View {
        let matches = discoveries.filter { $0.matches(search) }
        let visible = matches.filter(category.includes)
        return VStack(alignment: .leading, spacing: 14) {
            online
            offlineCodex
            if search.isEmpty || !matches.isEmpty {
                bundledHeader(matches)
                if visible.isEmpty { empty }
                else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 246), spacing: 14)], spacing: 14) {
                        ForEach(visible) { plugin in discoveryCard(plugin) }
                    }
                }
            }
        }
    }

    private func bundledHeader(_ matches: [PawPlugin]) -> some View {
        HStack(spacing: 6) {
            Label("随附插件", systemImage: "shippingbox")
                .font(.system(size: 13.5, weight: .semibold)).padding(.trailing, 8)
            ForEach(PluginCategory.allCases) { tab in
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { category = tab }
                } label: {
                    Text("\(tab.rawValue)  \(matches.filter(tab.includes).count)")
                }
                .buttonStyle(PawSoftButtonStyle(active: category == tab, compact: true))
                .accessibilityAddTraits(category == tab ? .isSelected : [])
            }
            Spacer()
            Label("离线可用", systemImage: "checkmark.shield")
                .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
        }
    }

    private func discoveryCard(_ plugin: PawPlugin) -> some View {
        let installed = plugins.entry(plugin.id)
        let isSame = installed?.plugin == plugin
        return Button {
            request = nil
            if let installed, isSame || installed.origin != nil { showDetails(installed) }
            else { sheet = PluginSheet(kind: .review, plugin: plugin) }
        } label: {
            PawCard(padding: 15, radius: 19) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 9) {
                        PluginIcon(bundle: plugin.bundleID, symbol: "puzzlepiece.extension")
                        labels(plugin.name, plugin.appName ?? plugin.id)
                        Spacer(minLength: 0)
                        Image(systemName: isSame ? "checkmark.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(isSame ? PawTheme.mint : PawTheme.accent)
                    }
                    Text(verbatim: plugin.summary ?? "")
                        .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
                        .lineSpacing(2).lineLimit(2, reservesSpace: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 10) {
                        if plugin.automatic(.typing) != nil { Image(systemName: "keyboard") }
                        if plugin.automatic(.activate) != nil { Image(systemName: "macwindow") }
                        if !plugin.external.isEmpty { Image(systemName: "link") }
                        Text("v" + plugin.version)
                        Spacer()
                        Text(isSame ? (installed?.enabled == true ? "已启用" : "已停用") :
                                installed == nil ? "查看详情" : "核对版本")
                            .foregroundStyle(isSame ? PawTheme.muted : PawTheme.accent)
                    }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(PawTheme.muted)
                }.contentShape(Rectangle())
            }
        }.buttonStyle(.plain)
            .help(isSame ? "配置插件" : "查看动作和安装范围")
    }

    private var installed: some View {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var matches = plugins.installed.filter {
            $0.plugin.matches(query) || $0.origin?.author.localizedCaseInsensitiveContains(query) == true ||
                $0.origin?.source.localizedCaseInsensitiveContains(query) == true
        }
        if alphabetical {
            matches.sort { $0.plugin.name.localizedStandardCompare($1.plugin.name) == .orderedAscending }
        }
        return VStack(alignment: .leading, spacing: 8) {
            if !matches.isEmpty {
                HStack {
                    Text("已启用 \(matches.filter(\.enabled).count) / \(matches.count)")
                    Spacer()
                    if hasMarketInstalls {
                        if let note = market.notice {
                            Text(verbatim: note).lineLimit(1).truncationMode(.tail).help(note)
                        }
                        if market.isLoading {
                            ProgressView().controlSize(.small).accessibilityLabel("正在检查更新")
                        } else {
                            Button("检查更新", systemImage: "arrow.clockwise") {
                                Task { await market.refresh(force: true) }
                            }.buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                                .disabled(marketBusy).keyboardShortcut("r")
                        }
                    }
                    Picker("排序", selection: $alphabetical) {
                        Text("最近添加").tag(false)
                        Text("按名称").tag(true)
                    }.labelsHidden().frame(width: 112).controlSize(.small)
                }.font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                PawCard(padding: 16, radius: 23) {
                    VStack(spacing: 0) {
                        ForEach(matches) { entry in
                            if entry.id != matches.first?.id { NeuGrooveDivider() }
                            pluginRow(entry)
                        }
                    }
                }
            } else { empty }
        }
    }

    private var empty: some View {
        let first = page == .installed && plugins.installed.isEmpty
        return PawCard(padding: 24, radius: 24) {
            HStack(spacing: 22) {
                PawPluginStage(state: state, action: .greet, nonce: 1).frame(width: 215, height: 148)
                VStack(alignment: .leading, spacing: 12) {
                    Text(first ? "让\(leadName)认识常用的应用" : "没有匹配的插件")
                        .font(.system(size: 16, weight: .bold))
                    Text(first ? "从「发现」挑一个插件，或直接为 Mac 应用设置动作。" : "换个关键词，或查看全部插件。")
                        .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
                    Button(first ? "发现插件" : "查看全部", systemImage: first ? "safari" : "arrow.counterclockwise") {
                        search = ""; category = .all
                        if first { navigate(.discover) }
                    }.buttonStyle(PawSoftButtonStyle(compact: true))
                }
                Spacer()
            }
        }
    }

    private func labels(_ name: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Text(verbatim: note).font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func note(_ item: PawPlugins.Entry) -> String {
        let plugin = item.effective
        if !item.enabled { return "已停用，规则保留在本机。" }
        if item.plugin.isCodex {
            return PawCodexDesktopGuide.status(state: state, hub: hub, entry: item)
        }
        let local = plugin.rules.compactMap { rule -> String? in
            guard let trigger = rule.trigger else { return nil }
            if trigger == .typing && !state.keyboardEnabled { return "打字陪伴待开启" }
            return (rule.triggerDisplayName ?? trigger.title) + rule.action.title
        }
        if plugin.rules.isEmpty { return "所有事件已关闭。" }
        if item.bundled { return hub.isRunning ? "接收其他应用发来的动作、进度和选择题。" : "等待本机连接开启。" }
        if plugin.usesInputSource && plugin.external.isEmpty {
            let badge = item.options.showInputBadge ? (item.options.showInputName ? "语言和名称" : "语言标记") : "仅播放动作"
            return "切换输入法试一试  ·  \(local.count) 条规则  ·  \(badge)"
        }
        let remote = plugin.external.isEmpty ? [] : [hub.isRunning ? "\(plugin.external.count) 个应用事件" : "应用事件待连接"]
        return (local + remote).joined(separator: "  ·  ")
    }

    private func pluginRow(_ item: PawPlugins.Entry) -> some View {
        HStack(spacing: 12) {
            PluginIcon(bundle: item.plugin.bundleID, symbol: item.plugin.usesInputSource ? "character.bubble" :
                       item.bundled ? "square.stack.3d.up" : "puzzlepiece.extension", codex: item.plugin.isCodex)
            Button {
                showDetails(item)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(verbatim: item.plugin.name).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if !item.bundled {
                            Text(verbatim: item.personal ? "自定义" : "v" + item.plugin.version)
                                .font(.system(size: 11, weight: .medium)).foregroundStyle(PawTheme.muted).lineLimit(1)
                            if let origin = item.origin {
                                Text(verbatim: origin.author).font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(PawTheme.mint).lineLimit(1).help(origin.source)
                            } else if !item.personal, let name = item.plugin.appName {
                                Text(verbatim: name).font(.system(size: 11, weight: .medium)).foregroundStyle(PawTheme.mint).lineLimit(1)
                            }
                        }
                    }
                    Text(verbatim: note(item)).font(.system(size: 12)).foregroundStyle(PawTheme.muted).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain)
            Spacer()
            if !item.bundled {
                if let listing = market.listings.first(where: { $0.id == item.id }),
                   case .update = listing.state(for: item) {
                    if request?.id == item.id {
                        ProgressView().controlSize(.small).accessibilityLabel("正在验证更新")
                    } else {
                        Button("更新至 \(listing.version)", systemImage: "arrow.up.circle") { selectListing(listing) }
                            .buttonStyle(PawSoftButtonStyle(compact: true)).disabled(marketBusy)
                            .help("预览新版本和权限后确认更新")
                    }
                }
                if !item.plugin.isCodex {
                    icon("square.and.arrow.up", title: "导出\(item.plugin.name)的规则") { export(item) }
                }
                icon("trash", title: "移除\(item.plugin.name)") {
                    let cleanup = "移除本机插件后，Codex 的会话指引、MCP 和 Hooks 会保留。可在「AI 互联」中管理外部配置。"
                    let message = item.plugin.isCodex ? (codexBusy ? codexPauseWarning + "\n\n" : "") + cleanup :
                        "这会移除本机规则，结束该插件的进度和提问。原应用会保留。"
                    notice = PluginNotice(title: "移除「\(item.plugin.name)」？", message: message,
                                          action: "移除") { attempt { try plugins.remove(item.id) } }
                }.disabled(item.plugin.isCodex && state.registrationPending)
            }
            icon(item.personal ? "pencil" : "slider.horizontal.3", title: item.personal ? "编辑动作" : "配置插件事件") {
                showDetails(item)
            }
            Toggle(item.plugin.name, isOn: Binding(get: { item.enabled }, set: { value in
                let apply = { attempt { try plugins.setEnabled(value, id: item.id) } }
                if !value && item.plugin.isCodex && codexBusy {
                    notice = PluginNotice(title: "暂停跟随 Codex？", message: codexPauseWarning,
                                          action: "暂停跟随", confirm: apply)
                } else if !value && plugins.hasQuestion(item.id) {
                    notice = PluginNotice(title: "停用「\(item.plugin.name)」？", message: "会结束该插件正在等待的提问。",
                                          action: "停用", confirm: apply)
                } else { apply() }
            })).toggleStyle(PawSwitchStyle())
                .disabled(item.plugin.isCodex && state.registrationPending)
                .help(item.enabled ? "停用插件" : "启用插件")
        }
        .padding(.vertical, 11)
    }

    private func icon(_ name: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name).font(.system(size: 15, weight: .medium))
                .foregroundStyle(PawTheme.muted).frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() }
        catch { notice = PluginNotice(title: "请检查插件设置", message: error.localizedDescription) }
    }

    private func recoverSettings() {
        let panel = NSSavePanel()
        panel.title = "备份并重置插件设置"
        panel.message = "保存原始数据后，已安装列表将清空，应用搭档保持关闭，打字范围设为仅关联应用。备份可能包含应用名称和自定义提示，请保存在私人目录。"
        panel.nameFieldStringValue = "爪爪插件设置备份.json"
        panel.allowedContentTypes = [.json]
        panel.prompt = "备份并重置"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        attempt { try plugins.backUpAndReset(to: url) }
    }

    private func export(_ item: PawPlugins.Entry) {
        attempt {
            let data = try item.effective.exportData()
            let panel = NSSavePanel()
            panel.title = "导出「\(item.plugin.name)」"
            panel.message = "只包含已打开的规则和对应的动作。请核对应用标识与提示文字。"
            panel.nameFieldStringValue = item.id + ".pawplugin"
            panel.canCreateDirectories = true
            panel.allowedContentTypes = [UTType(filenameExtension: "pawplugin") ?? .json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
        }
    }

    private func chooseApp() {
        request = nil
        let panel = NSOpenPanel()
        panel.title = "关联 Mac 应用"
        panel.prompt = "设置动作"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundle = Bundle(url: url)?.bundleIdentifier, bundle != Bundle.main.bundleIdentifier else {
            notice = PluginNotice(title: "请选择其他应用", message: "请选一个带有应用标识的 Mac 应用。")
            return
        }
        if let item = plugins.installed.first(where: { $0.personal && $0.plugin.bundleID?.lowercased() == bundle.lowercased() }) {
            sheet = PluginSheet(kind: .edit, plugin: item.plugin)
            return
        }
        let opening = plugins.owner(of: .activate, for: bundle)
        let writing = plugins.owner(of: .typing, for: bundle)
        if let opening, let writing {
            if opening.id == writing.id {
                showDetails(opening)
            } else {
                notice = PluginNotice(title: "这个应用已有两个联动",
                                      message: "切换动作由「\(opening.plugin.name)」提供，打字动作由「\(writing.plugin.name)」提供。可在「已安装」中调整。")
                navigate(.installed)
            }
            return
        }
        var name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        name = String(name.prefix(28))
        name = PawPlugins.availableName(name, among: plugins.installed, personal: true)
        let plugin = PawPlugin.personal(name: name, bundleID: bundle, activate: opening == nil ? .greet : nil,
                                        typing: writing == nil ? .type : nil)
        sheet = PluginSheet(kind: .add, plugin: plugin)
    }

    private func receiveFile() {
        guard sheet == nil, let url = state.pluginImportURL else { return }
        state.pluginImportURL = nil
        review(url)
    }

    private func review(_ url: URL) {
        request = nil
        attempt {
            let plugin = try PawPlugin.read(url)
            if let installed = plugins.entry(plugin.id), installed.origin != nil {
                if plugin == installed.plugin { showDetails(installed) }
                else { throw PawPlugin.Invalid("该标识由市场插件使用。请在「已安装」中更新，或先移除后再导入。") }
            } else {
                sheet = PluginSheet(kind: .review, plugin: plugin)
            }
        }
    }

    private func importFile() {
        request = nil
        let panel = NSOpenPanel()
        panel.title = "导入爪爪插件"
        panel.prompt = "查看规则"
        panel.allowedContentTypes = [UTType(filenameExtension: "pawplugin") ?? .json, .json]
        if panel.runModal() == .OK, let url = panel.url { review(url) }
    }
}

private struct PluginDeveloperMenu: View {
    let documentation: URL?
    @PawViewState private var feedback: String?

    var body: some View {
        let directory = Bundle.main.resourceURL?.appendingPathComponent("Integrations/developer")
        let guide = directory?.appendingPathComponent("README.md")
        let toolkit = directory?.appendingPathComponent("pawkit.py")
        if let toolkit, FileManager.default.isReadableFile(atPath: toolkit.path) {
            Menu {
                Button("查看本地指南与工具", systemImage: "folder") {
                    let target = guide.flatMap { FileManager.default.isReadableFile(atPath: $0.path) ? $0 : nil }
                    NSWorkspace.shared.activateFileViewerSelecting([target ?? toolkit])
                }
                Button("复制创建输入法插件的命令", systemImage: "character.bubble") {
                    copy(toolkit, arguments: "init demo.language --template ime --name '语言小助手'")
                }
                Button("复制创建应用事件插件的命令", systemImage: "macwindow") {
                    copy(toolkit, arguments: "init demo.events --template events --name '进度小助手'")
                }
                Divider()
                if let guide = URL(string: "https://github.com/codephage2020/Pawside/blob/main/plugin/CONTRIBUTING.md") {
                    Link(destination: guide) { Label("提交插件到 Pawside", systemImage: "arrow.up.doc") }
                }
                if let documentation {
                    Link(destination: documentation) { Label("浏览市场仓库", systemImage: "arrow.up.right") }
                }
            } label: {
                Label(feedback ?? "开发与发布", systemImage: feedback == nil ? "hammer" : "doc.on.clipboard")
            }
            .menuStyle(.borderlessButton).fixedSize().foregroundStyle(PawTheme.accent).padding(.leading, 8)
            .task(id: feedback) {
                guard feedback != nil else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                feedback = nil
            }
        } else if let documentation {
            Link(destination: documentation) { Label("开发与发布", systemImage: "arrow.up.right") }
                .foregroundStyle(PawTheme.accent).padding(.leading, 8)
        }
    }

    private func copy(_ toolkit: URL, arguments: String) {
        let command = "python3 -I -B \(PawAgentSetup.quote(toolkit.path)) \(arguments) --author '示例作者'"
        let board = NSPasteboard.general
        board.clearContents()
        feedback = board.setString(command, forType: .string) ? "已复制命令" : "复制失败"
    }
}

private struct MarketHeader: View {
    @ObservedObject var market: PawPluginMarket
    @Binding var filter: String?
    let busy: Bool
    @PawViewState private var sourcePresented = false

    private var categories: [String] { Set(market.listings.map(\.category)).sorted() }

    var body: some View {
        HStack(spacing: 12) {
            Label("在线市场", systemImage: "globe")
                .font(.system(size: 13.5, weight: .semibold)).fixedSize()
            if categories.count > 1 {
                Picker("分类", selection: $filter) {
                    Text("全部分类").tag(String?.none)
                    ForEach(categories, id: \.self) { Text(verbatim: $0).tag(Optional($0)) }
                }
                .labelsHidden().frame(width: 106).controlSize(.small)
            }
            PluginDeveloperMenu(documentation: market.documentationURL)
            Spacer(minLength: 0)
            if let last = market.lastUpdated {
                Text(verbatim: (market.notice == nil ? "上次同步 " : "本地缓存 ") +
                     last.formatted(date: .numeric, time: .shortened))
                    .lineLimit(1).fixedSize()
            }
            Button { sourcePresented.toggle() } label: {
                Label {
                    Text(verbatim: market.sourceLabel == PawMarketSource.standard ? "Pawside" : market.sourceLabel)
                        .lineLimit(1).truncationMode(.middle)
                } icon: { Image(systemName: "gearshape") }
                .foregroundStyle(PawTheme.accent)
                .padding(.horizontal, 5).frame(minHeight: 26)
                .contentShape(Rectangle())
            }
            .frame(maxWidth: market.sourceLabel == PawMarketSource.standard ? 86 : 212, alignment: .trailing)
            .buttonStyle(.plain).disabled(busy)
            .help("市场来源 · \(market.sourceLabel)").accessibilityLabel("设置市场来源")
            .accessibilityValue(market.sourceLabel)
            .popover(isPresented: $sourcePresented, arrowEdge: .bottom) {
                MarketSourceEditor(market: market) {
                    sourcePresented = false
                    filter = nil
                }
            }
            if market.isLoading {
                ProgressView().controlSize(.small).frame(width: 26, height: 26)
                    .accessibilityLabel("正在更新在线市场")
            } else {
                Button { Task { await market.refresh(force: true) } } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .semibold))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(busy)
                    .help("刷新在线市场 (⌘R)").accessibilityLabel("刷新在线市场").keyboardShortcut("r")
            }
        }
        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
        .onChange(of: categories) { _, available in
            if let filter, !available.contains(filter) { self.filter = nil }
        }
    }
}

private struct MarketSourceEditor: View {
    @ObservedObject var market: PawPluginMarket
    let changed: () -> Void
    @PawViewState private var address = ""
    @PawViewState private var issue: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("市场来源").font(.headline)
            Text(verbatim: market.sourceLabel).font(.callout).foregroundStyle(PawTheme.muted)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            TextField("留空使用默认市场", text: $address)
                .textFieldStyle(.roundedBorder).accessibilityLabel("自定义市场地址")
                .onChange(of: address) { _, _ in issue = nil }
            Text(verbatim: "填写 GitHub 用户名/仓库名，可带子目录。也支持 HTTPS 目录，开发时可用 http://127.0.0.1:端口。请勿填写密钥。")
                .fixedSize(horizontal: false, vertical: true)
            Label("此来源会收到目录和下载请求。切换后，已装插件仍可用，更新需回到原来源。", systemImage: "lock.shield")
                .foregroundStyle(PawTheme.muted).fixedSize(horizontal: false, vertical: true)
            if let issue { Text(verbatim: issue).foregroundStyle(PawTheme.danger).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Button("恢复默认") { address = "" }.disabled(address.isEmpty)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存并刷新") {
                    do {
                        try market.setSource(address.trimmingCharacters(in: .whitespacesAndNewlines))
                        changed()
                        Task { await market.refresh(force: true) }
                    } catch { issue = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 12)).foregroundStyle(PawTheme.ink)
        .padding(18).frame(width: 380)
        .onAppear { address = market.customSource }
    }
}

private struct MarketCard: View {
    let listing: PawMarketListing
    let installed: PawPlugins.Entry?
    let loading: Bool
    let select: () -> Void

    private var symbol: String {
        switch listing.category {
        case "输入法": return "character.bubble"
        case "效率": return "bolt"
        case "开发": return "terminal"
        case "创作": return "pencil.and.outline"
        case "生活": return "leaf"
        default: return "puzzlepiece.extension"
        }
    }

    private var action: (title: String, icon: String, color: Color) {
        switch listing.state(for: installed) {
        case .available: return ("预览安装", "arrow.down.circle", PawTheme.accent)
        case .update: return ("查看更新", "arrow.up.circle", PawTheme.accent)
        case .installed: return (installed?.enabled == true ? "已安装" : "已停用", "slider.horizontal.3", PawTheme.mint)
        case .newer: return ("本机版本较新", "checkmark.circle", PawTheme.muted)
        case .conflict: return ("核对来源", "exclamationmark.triangle", PawTheme.danger)
        }
    }

    var body: some View {
        Button(action: select) {
            PawCard(padding: 15, radius: 19) {
                HStack(spacing: 14) {
                    PluginIcon(symbol: symbol, codex: listing.id == PawPlugin.codexID && listing.allowed)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 7) {
                            Text(verbatim: listing.name).font(.system(size: 14.5, weight: .semibold)).lineLimit(1)
                            Text(verbatim: "v" + listing.version).font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(PawTheme.muted).lineLimit(1)
                        }
                        Text(verbatim: listing.category + "  ·  " + listing.author)
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(PawTheme.mint)
                            .lineLimit(1)
                        Text(verbatim: listing.summary)
                            .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
                            .lineLimit(2).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        if loading {
                            ProgressView().controlSize(.small)
                            Text("验证中")
                        } else {
                            Image(systemName: action.icon).font(.system(size: 18))
                            Text(action.title)
                        }
                    }
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(action.color).fixedSize()
                }.contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .help(listing.summary + "\n" + listing.id)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("market." + listing.id)
    }
}

private struct PluginIcon: View {
    var bundle: String? = nil
    let symbol: String
    var codex = false

    var body: some View {
        Group {
            if codex { PawCodexMark() }
            else if let bundle, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(PawTheme.mint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(PawTheme.mintSoft, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .frame(width: 38, height: 38)
        .accessibilityHidden(true)
    }
}

private struct InputPreview: Equatable {
    let badge: String
    let name: String?
    let duration: Double

    init(_ language: String, options: PawPlugins.Options) {
        let sample: (String, String)
        switch language {
        case "zh": sample = ("中", "拼音 - 简体")
        case "en": sample = ("En", "ABC")
        case "ja": sample = ("あ", "日文")
        case "ko": sample = ("한", "韩文")
        case "*": sample = ("FR", "法文")
        default:
            let code = language.uppercased()
            sample = (code, Locale(identifier: "zh-Hans").localizedString(forLanguageCode: language) ?? code)
        }
        badge = sample.0
        name = options.showInputName ? sample.1 : nil
        duration = options.inputDuration
    }
}

private struct PawPluginStage: View {
    @ObservedObject var state: AppState
    var beat: Int = 0
    var action: PawPlugin.Action? = nil
    var nonce: Int = 0
    var message: String? = nil
    var input: InputPreview? = nil
    var codex = false
    @PawViewState private var showingInput = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var gesture: PawReaction.Gesture? {
        guard let action else { return nil }
        switch action {
        case .type: return nil
        case .think: return .think
        case .say: return nil
        case .ask: return .wave
        default:
            if let mood = action.status?.mood { return PawReaction.Gesture(mood: mood) }
            return PawReaction.Gesture(action: action.rawValue)
        }
    }

    var body: some View {
        let lead = state.assignedSlots.first
        MeadowStageView(pets: [lead?.slot ?? .bai], skyMode: state.stageSky, focusCalm: state.isFocusing,
                        revision: state.stageRevision, activity: nil, activityNonce: 0, clipRadius: 16,
                        reactionNonce: nonce, previewGesture: gesture, previewBeat: action == .type ? nonce : beat)
            .overlay(alignment: message == nil ? .topLeading : .top) {
                if codex, let message {
                    PawThoughtBubble(tailOffset: -11, direction: .down) {
                        PawCodexGlance(id: "codex-sample-" + (action?.rawValue ?? "task"), title: message,
                                       status: action == .ask ? .waiting : action?.status)
                    }.padding(7).allowsHitTesting(false)
                } else if let message {
                    VStack(spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: action == .ask ? "questionmark.bubble.fill" :
                                    action == .success ? "checkmark.circle.fill" :
                                    action == .error ? "exclamationmark.triangle.fill" : "ellipsis.bubble.fill")
                                .foregroundStyle(PawTheme.accent)
                            Text(verbatim: message).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 14))
                        Circle().fill(.thickMaterial).frame(width: 6, height: 6).offset(x: -14)
                        Circle().fill(.thickMaterial).frame(width: 3, height: 3).offset(x: -10)
                    }
                    .padding(8).allowsHitTesting(false)
                    .transition(reduceMotion ? .identity : .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity))
                    .id(nonce)
                } else if input == nil {
                    Text(verbatim: lead?.displayName ?? "爪爪").font(.system(size: 12, weight: .semibold))
                        .lineLimit(1).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.regularMaterial, in: Capsule()).padding(9)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if showingInput, let input {
                    PawInputThought(badge: input.badge, name: input.name, maxWidth: 164)
                        .fixedSize().offset(x: 12, y: 5)
                        .transition(reduceMotion ? .identity : .opacity)
                        .id(nonce)
                }
            }
            .task(id: nonce) {
                guard let input else { showingInput = false; return }
                showingInput = true
                do { try await Task.sleep(for: .seconds(input.duration)) } catch { return }
                showingInput = false
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: showingInput)
            .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.19), value: nonce)
            .accessibilityLabel("动作预览。点击草地让宠物扑过去")
    }
}

private struct CodexInstallPreview: View {
    @ObservedObject var state: AppState
    let source: PawPluginOrigin?
    let suppliedByApp: Bool
    @PawViewState private var preview: PawPlugin.Action = .working
    @PawViewState private var nonce = 1

    private var example: String {
        switch preview {
        case .ask: return "语气轻松些？"
        case .success: return "已收到补充"
        default: return "校对欢迎卡"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    PawPluginStage(state: state, action: preview, nonce: nonce, message: example, codex: true)
                        .frame(width: 218, height: 165)
                    Label("示例预览，消息留在这里", systemImage: "play.circle")
                        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                }
                VStack(spacing: 4) {
                    sample(.working, "任务进度", "查看对话名称、模型和进度，点云朵展开。")
                    sample(.ask, "等你选择", "遇到需要你决定的事，点选或输入回复。")
                    sample(.success, "随时补充", "点铅笔追加要求。送达时间取决于会话连接。")
                }
            }
            if let source {
                Label {
                    Text(verbatim: (suppliedByApp ? "爪爪随附版  ·  " : "官方市场  ·  ") + source.source)
                        .textSelection(.enabled)
                } icon: { Image(systemName: suppliedByApp ? "shippingbox" : "network") }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(PawTheme.muted)
            }
            Label {
                Text("可分别授权会话指引、MCP 和 14 项本机事件。回复与补充可能交给云端模型处理，权限在 Codex 中确认。")
                    .fixedSize(horizontal: false, vertical: true)
            } icon: { Image(systemName: "lock.shield") }
            .font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
        }
    }

    private func sample(_ action: PawPlugin.Action, _ title: String, _ help: String) -> some View {
        Button {
            preview = action
            nonce &+= 1
        } label: {
            HStack(spacing: 12) {
                Image(systemName: preview == action ? "play.circle.fill" : "play.circle")
                    .font(.system(size: 19)).foregroundStyle(preview == action ? PawTheme.accent : PawTheme.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 13.5, weight: .semibold))
                    Text(help).font(.system(size: 12.5)).foregroundStyle(PawTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(preview == action ? PawTheme.mintSoft : .clear, in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("预览\(title)，\(help)")
        .accessibilityAddTraits(preview == action ? .isSelected : [])
    }
}

struct PawPluginReview: View {
    @ObservedObject var state: AppState
    @ObservedObject var plugins: PawPlugins
    let item: PluginSheet
    let finish: (Bool, Bool) -> Void
    @PawViewState private var options = PawPlugins.Options()
    @PawViewState private var activate: PawPlugin.Action?
    @PawViewState private var typing: PawPlugin.Action?
    @PawViewState private var enableTyping = true
    @PawViewState private var preview: PawPlugin.Action?
    @PawViewState private var selection: PawPlugin.Rule?
    @PawViewState private var nonce = 0
    @PawViewState private var copied: String?
    @PawViewState private var showsPublisher = false
    @PawViewState private var error: String?

    init(state: AppState, plugins: PawPlugins, item: PluginSheet, finish: @escaping (Bool, Bool) -> Void) {
        self.state = state
        self.plugins = plugins
        self.item = item
        self.finish = finish
        var preferences = plugins.entry(item.id)?.options.compatible(with: item.plugin) ?? .init()
        if item.kind == .review && !item.plugin.isCodex {
            for rule in item.plugin.rules {
                if let owner = plugins.owner(of: rule, for: item.plugin.bundleID),
                   owner.id != item.id { preferences.muted.insert(rule.event) }
            }
        }
        _options = State(initialValue: preferences)
        _enableTyping = State(initialValue: item.origin == nil)
        _activate = State(initialValue: item.plugin.automatic(.activate))
        _typing = State(initialValue: item.plugin.automatic(.typing))
        let automatic = item.plugin.automatic(.typing) ?? item.plugin.automatic(.activate)
        let first = item.plugin.rules.first { !preferences.muted.contains($0.event) } ?? item.plugin.rules.first
        _selection = State(initialValue: first)
        _preview = State(initialValue: item.kind == .edit || item.kind == .add ? automatic :
                         first.map { preferences.actions[$0.event] ?? $0.action })
    }

    private var plugin: PawPlugin { item.plugin }
    private var editing: Bool { item.kind == .add || item.kind == .edit }
    private var updating: Bool { item.kind == .review && plugins.entry(plugin.id) != nil }
    private var needsKeyboard: Bool {
        let followsTyping = editing ? typing != nil : options.applied(to: plugin).automatic(.typing) != nil
        return followsTyping && !state.keyboardEnabled && item.kind != .detail && !(updating && item.origin != nil)
    }
    private func otherOwner(_ rule: PawPlugin.Rule) -> String? {
        guard let owner = plugins.owner(of: rule, for: plugin.bundleID),
              owner.id != item.id else { return nil }
        return owner.plugin.name
    }

    private var defaults: PawPlugins.Options {
        if plugin.isCodex { return .init() }
        return .init(muted: Set(plugin.rules.filter { otherOwner($0) != nil }.map(\.id)))
    }

    private var source: PawPluginOrigin? {
        item.origin ?? (item.kind == .detail ? plugins.entry(plugin.id)?.origin : nil)
    }

    private func publisher(_ origin: PawPluginOrigin) -> some View {
        Button { showsPublisher.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: "shippingbox")
                Text(verbatim: origin.author).lineLimit(1).truncationMode(.middle)
                Image(systemName: "info.circle")
            }
            .font(.system(size: 12, weight: .medium)).foregroundStyle(PawTheme.mint)
        }
        .buttonStyle(.plain).frame(maxWidth: 164, alignment: .trailing)
        .help("核对作者、市场来源和安装包摘要")
        .accessibilityLabel("作者 \(origin.author)，核对发布信息")
        .popover(isPresented: $showsPublisher) {
            VStack(alignment: .leading, spacing: 10) {
                Text("发布信息").font(.headline)
                Text(verbatim: "\(origin.author)  ·  v\(origin.version)")
                Text(verbatim: origin.source)
                Divider()
                Text("安装包 SHA-256").font(.callout).foregroundStyle(PawTheme.muted)
                Text(verbatim: origin.sha256).font(.system(size: 11, design: .monospaced))
                Text("摘要用于确认下载内容与目录一致。请同时核对作者和市场来源。")
                    .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled).padding(16).frame(width: 346, alignment: .leading)
        }
    }

    private var submitLabel: String {
        switch item.kind {
        case .add: return "添加联动"
        case .edit: return "保存并启用"
        case .review:
            if !updating { return plugin.isCodex ? "安装并设置" : "安装并启用" }
            return item.origin == nil ? "替换并启用" : "确认更新"
        case .detail: return options == plugins.entry(plugin.id)?.options ? "完成" : "保存设置"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                PluginIcon(bundle: plugin.bundleID, symbol: plugin.usesInputSource ? "character.bubble" : "puzzlepiece.extension",
                           codex: plugin.isCodex)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: plugin.name).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text(verbatim: editing ? plugin.bundleID ?? "" : "\(plugin.id)  ·  \(plugin.version)")
                        .font(.system(size: 11.5)).foregroundStyle(PawTheme.muted).lineLimit(1)
                        .truncationMode(.middle).textSelection(.enabled)
                }
                Spacer(minLength: 0)
                if let source { publisher(source) }
                if !editing && options != defaults {
                    Button("恢复默认") {
                        options = defaults
                        if let selection { playRule(selection) }
                    }.buttonStyle(PawSoftButtonStyle(compact: true))
                }
                Button("取消") { finish(false, false) }.keyboardShortcut(.cancelAction)
                    .buttonStyle(PawSoftButtonStyle(compact: true))
            }
            if plugin.isCodex {
                if item.kind == .detail, let hub = state.bridgeHub {
                    PawCodexDesktopGuide(state: state, hub: hub, setup: PawAgentSetup(cliPath: PawBridgePaths.bundledCLIPath),
                                         activity: nil, plugin: plugin, muted: $options.muted, pointer: $options.codexPointer)
                } else {
                    CodexInstallPreview(state: state, source: source, suppliedByApp: item.suppliedByApp)
                }
            } else if editing { configure }
            else { inspect }
            if needsKeyboard {
                Toggle("同时开启打字陪伴，仅限设了打字动作的应用", isOn: $enableTyping)
                    .font(.system(size: 12.5)).tint(PawTheme.mint)
            }
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(PawTheme.danger) }
            if updating, let previous = plugins.entry(plugin.id) {
                if item.origin != nil {
                    Text("v\(previous.plugin.version) → v\(plugin.version)  ·  保留兼容设置及启停状态，结束旧版的进度和提问。")
                        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                } else {
                    Text("将替换「\(previous.plugin.name)」\(previous.plugin.version)，结束旧版正在展示的进度和提问。")
                        .font(.system(size: 12)).foregroundStyle(PawTheme.danger)
                }
            }
            HStack(spacing: 16) {
                Text(footnote).font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(submitLabel, action: save)
                    .buttonStyle(PawPrimaryButtonStyle()).fixedSize()
                    .accessibilityIdentifier("plugin.confirm")
                    .disabled(editing ? activate == nil && typing == nil :
                        item.kind == .review && !(updating && item.origin != nil) && options.muted.count == plugin.rules.count)
            }
        }
        .padding(22).frame(width: editing ? 528 : 712)
        .disabled(plugin.isCodex && state.registrationPending)
        .interactiveDismissDisabled(plugin.isCodex && state.registrationPending)
        .foregroundStyle(PawTheme.ink)
        .background(PawTheme.paper)
    }

    private var footnote: String {
        if plugin.isCodex {
            if item.kind == .detail {
                return "连接操作单独确认并即时生效。气泡和宠物鼠标随设置保存。"
            }
            return "安装后沿用已有授权。新增 Codex 配置和信任 Hooks 需分别确认。"
        }
        if editing { return "切换应用和打字节奏只在本机判断。每个应用可以设置不同的动作。" }
        if item.kind == .detail {
            if plugins.hasQuestion(plugin.id) { return "有选择题在等待。关闭对应事件会结束这次提问。" }
            if plugins.entry(plugin.id)?.enabled == false { return "插件已停用。设置会保存在本机，到「已安装」开启插件即可体验。" }
            if options.muted.count == plugin.rules.count { return "保存后所有规则会暂停，随时可以回来打开。" }
            if plugin.usesInputSource {
                return plugin.external.isEmpty ? "切换输入法即可体验。匹配时优先使用这里的设置。" :
                    "切换输入法在本机生效。应用事件需要开启本机连接。"
            }
            if plugin.external.isEmpty { return "关闭某条规则后，这个应用将沿用桌面默认动作。" }
            return "点复制图标可取得调用命令。应用事件需要开启本机连接。"
        }
        let allowed = options.applied(to: plugin)
        if allowed.rules.isEmpty {
            if updating && item.origin != nil { return "更新后所有规则将保持关闭。可随时在「已安装」里开启。" }
            return defaults.muted.count == plugin.rules.count ? "这些动作都有关联。请先到「已安装」关闭对应的规则。" :
                "请打开至少一条规则，选好后再安装。"
        }
        if allowed.usesInputSource {
            if !allowed.external.isEmpty { return "只在本机识别输入法切换。接收应用事件需要开启本机连接。" }
            if updating { return "只在本机识别输入法切换，输入内容留在原应用。" }
            return "只在本机识别输入法切换，输入内容留在原应用。安装后切换输入法试一试。"
        }
        if allowed.external.isEmpty { return "由这台 Mac 上的应用切换和打字动作触发。可随时在「已安装」里调整。" }
        if allowed.external.contains(where: { $0.action == .ask }) {
            return "开启本机连接后，应用可发送这些事件。选择题还需开启「提问和传话」。回答凭本次回执领取。"
        }
        return "开启本机连接后，应用可发送勾选的事件。请确认插件来源和允许展示的内容。"
    }

    private var configure: some View {
        HStack(spacing: 18) {
            PawPluginStage(state: state, action: preview, nonce: nonce + 1)
                .frame(width: 210, height: 166)
            VStack(alignment: .leading, spacing: 15) {
                actionMenu(.activate, selection: $activate)
                actionMenu(.typing, selection: $typing)
            }
        }
    }

    private func actionMenu(_ trigger: PawPlugin.Trigger, selection: Binding<PawPlugin.Action?>) -> some View {
        let title = trigger.title
        let owner = plugins.owner(of: trigger, for: plugin.bundleID).flatMap { $0.id == item.id ? nil : $0.plugin.name }
        return VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(PawTheme.muted)
            HStack(spacing: 7) {
                Picker(title, selection: selection) {
                    Text(owner.map { "沿用「\($0)」" } ?? "沿用默认").tag(nil as PawPlugin.Action?)
                    ForEach(PawPlugin.Action.allCases.filter(\.isMotion), id: \.rawValue) { action in
                        Text(action.title).tag(Optional(action))
                    }
                }
                .labelsHidden().frame(maxWidth: .infinity)
                .disabled(owner != nil && selection.wrappedValue == nil)
                .onChange(of: selection.wrappedValue) { _, value in play(value) }
                Button { play(selection.wrappedValue) } label: {
                    Image(systemName: "play.circle.fill").font(.system(size: 19)).foregroundStyle(PawTheme.accent)
                }.buttonStyle(.plain).disabled(selection.wrappedValue == nil)
                    .help("预览这个动作").accessibilityLabel("预览\(title)的动作")
            }
        }
    }

    private var inspect: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let summary = plugin.summary {
                Text(verbatim: summary).font(.system(size: 12.5))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    PawPluginStage(state: state, action: preview, nonce: nonce + 1, message: selection?.text, input: inputPreview)
                        .frame(width: 205, height: 161)
                    HStack(spacing: 6) {
                        Image(systemName: "play.circle.fill").foregroundStyle(PawTheme.accent)
                        Text(preview?.title ?? "预览").fontWeight(.semibold)
                    }.font(.system(size: 13))
                    Text("点播放图标试一试。预览只在这里展示。")
                        .font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    if let source {
                        Label {
                            Text(verbatim: source.source).lineLimit(2).truncationMode(.middle)
                        } icon: { Image(systemName: "network") }
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(PawTheme.muted)
                        .help(source.source).textSelection(.enabled)
                    }
                    if let bundle = plugin.bundleID {
                        Label(plugin.appName ?? bundle, systemImage: "macwindow")
                            .font(.system(size: 12, weight: .medium)).lineLimit(1).truncationMode(.middle)
                        Text(verbatim: bundle).font(.system(size: 11)).foregroundStyle(PawTheme.muted)
                            .lineLimit(2).truncationMode(.middle).help(bundle).textSelection(.enabled)
                    }
                }
                .frame(width: 205, alignment: .leading)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text("允许的规则").fontWeight(.semibold)
                        Spacer()
                        Text("\(plugin.rules.count - options.muted.count) / \(plugin.rules.count)")
                            .monospacedDigit().foregroundStyle(PawTheme.muted)
                    }
                    .font(.system(size: 12.5))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(plugin.rules) { rule in
                                if rule.id != plugin.rules.first?.id { Divider().padding(.horizontal, 11) }
                                ruleRow(rule)
                            }
                        }.padding(4)
                    }
                    .frame(height: plugin.usesInputSource ? 158 : 255)
                    .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 14))
                    if plugin.usesInputSource { inputOptions }
                }
            }
        }
    }

    private var inputPreview: InputPreview? {
        guard let language = selection?.language, options.showInputBadge else { return nil }
        return InputPreview(language, options: options)
    }

    private func previewInput() {
        let first = plugin.rules.first { $0.trigger == .inputSource }
        if let sample = selection?.language != nil ? selection : first { playRule(sample) }
    }

    private var inputOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 24) {
                Toggle("显示语言标记", isOn: $options.showInputBadge)
                    .accessibilityIdentifier("ime.showBadge")
                Toggle("附上输入法名称", isOn: $options.showInputName)
                    .disabled(!options.showInputBadge)
                    .accessibilityIdentifier("ime.showName")
            }
            .toggleStyle(.checkbox)
            .onChange(of: options.showInputBadge) { _, _ in previewInput() }
            .onChange(of: options.showInputName) { _, _ in previewInput() }
            HStack(spacing: 12) {
                Text("停留时间")
                Slider(value: Binding(get: { options.inputDuration }, set: {
                    options.inputDuration = ($0 * 10).rounded() / 10
                }), in: 0.5...5) { Text("停留时间") } onEditingChanged: { editing in
                    if !editing { previewInput() }
                }
                .labelsHidden().tint(PawTheme.mint)
                .accessibilityValue(String(format: "%.1f 秒", options.inputDuration))
                .accessibilityIdentifier("ime.duration")
                Text(String(format: "%.1f 秒", options.inputDuration)).monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
            }
            .disabled(!options.showInputBadge)
            .foregroundStyle(options.showInputBadge ? PawTheme.ink : PawTheme.muted)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10).padding(.top, 10)
    }

    private func ruleRow(_ rule: PawPlugin.Rule) -> some View {
        let muted = options.muted.contains(rule.id)
        let selected = selection?.id == rule.id
        let name = rule.triggerDisplayName ?? rule.label ?? rule.event
        let owner = otherOwner(rule)
        return HStack(spacing: 8) {
            Button { playRule(rule) } label: {
                Image(systemName: selected ? "play.circle.fill" : "play.circle")
                    .font(.system(size: 17)).foregroundStyle(selected ? PawTheme.accent : PawTheme.muted)
                    .frame(width: 26, height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("预览\(name)").help("预览\(name)")
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(.system(size: 12, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                if rule.label != nil && item.kind == .detail {
                    Text(verbatim: rule.event).font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(PawTheme.muted).lineLimit(1).truncationMode(.middle)
                }
            }.frame(width: 91, alignment: .leading).help(rule.event)
            Image(systemName: "arrow.right").font(.system(size: 10, weight: .bold)).foregroundStyle(PawTheme.muted)
            VStack(alignment: .leading, spacing: 3) {
                if let owner, muted {
                    Text("已由「\(owner)」关联").font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else if rule.action.isMotion {
                    Picker("宠物动作", selection: Binding(get: { options.actions[rule.event] ?? rule.action }, set: { value in
                        options.actions[rule.event] = value == rule.action ? nil : value
                        playRule(rule)
                    })) {
                        ForEach(PawPlugin.Action.allCases.filter(\.isMotion), id: \.rawValue) { action in
                            Text(action.title).tag(action)
                        }
                    }.labelsHidden().controlSize(.small).disabled(muted)
                        .accessibilityLabel("\(name)的动作")
                } else {
                    Text(rule.action.title).font(.system(size: 12.5, weight: .semibold))
                    if let text = rule.text {
                        Text(verbatim: text).font(.system(size: 11.5)).foregroundStyle(PawTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let choices = rule.choices {
                        Text(verbatim: choices.joined(separator: " / ")).font(.system(size: 11.5))
                            .foregroundStyle(PawTheme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if rule.trigger == nil && item.kind == .detail {
                Button { copyCommand(rule) } label: {
                    Image(systemName: copied == rule.id ? "checkmark" : "doc.on.doc")
                        .foregroundStyle(copied == rule.id ? PawTheme.mint : PawTheme.muted)
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).help("复制调用命令").accessibilityLabel("复制 \(rule.id) 命令")
            }
            Toggle("允许 " + name, isOn: Binding(get: { !options.muted.contains(rule.id) }, set: { value in
                if value { options.muted.remove(rule.id) } else { options.muted.insert(rule.id) }
            })).toggleStyle(PawSwitchStyle()).controlSize(.small)
                .disabled(owner != nil && muted)
        }
        .padding(.vertical, 7).padding(.horizontal, 9)
        .background(selected ? PawTheme.mintSoft : .clear, in: RoundedRectangle(cornerRadius: 10))
    }

    private func playRule(_ rule: PawPlugin.Rule) {
        selection = rule
        play(options.actions[rule.id] ?? rule.action)
    }

    private func play(_ action: PawPlugin.Action?) {
        preview = action
        nonce &+= 1
    }

    private func copyCommand(_ rule: PawPlugin.Rule) {
        let cli = PawAgentSetup.quote(PawBridgePaths.bundledCLIPath)
        let command = "\(cli) plugin emit \(plugin.id) \(rule.event)"
        let board = NSPasteboard.general
        board.clearContents()
        if board.setString(command, forType: .string) { copied = rule.id }
    }

    private func save() {
        do {
            if item.kind == .detail {
                if plugins.entry(plugin.id)?.options != options { try plugins.configure(options, id: plugin.id) }
                finish(false, true)
                return
            }
            let result = editing ? PawPlugin.personal(id: plugin.id, name: plugin.name, bundleID: plugin.bundleID ?? "",
                                                       activate: activate, typing: typing) : plugin
            let enable = needsKeyboard && enableTyping
            try plugins.install(result, personal: editing, replacing: item.kind == .edit || updating,
                                linkedTypingOnly: enable ? true : nil, options: editing ? nil : options,
                                origin: item.origin)
            finish(enable, true)
        } catch { self.error = error.localizedDescription }
    }
}
