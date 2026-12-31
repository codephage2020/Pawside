import AppKit
import SwiftUI

struct PawDshGuide: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    let setup: PawAgentSetup

    @PawViewState private var profiles: [PawDshSetup.Profile] = []
    @PawViewState private var refreshing = false
    @PawViewState private var busy: String?
    @PawViewState private var feedback: String?
    @PawViewState private var failed = false
    @PawViewState private var pending: Action?
    @PawViewState private var pluginDir: URL?
    @PawViewState private var pluginVersion: String?
    @PawViewState private var availableUpdate: PawDshPluginStore.Update?
    @PawViewState private var checkingUpdate = false
    @PawViewState private var installingUpdate = false
    @PawViewState private var loaded = false

    private struct Action: Identifiable {
        enum Kind: String, Sendable {
            case install, repair, updateLink, remove
        }

        let kind: Kind
        let profile: PawDshSetup.Profile

        var id: String { profile.name + ":" + kind.rawValue }
    }

    private var tool: URL? {
        [state.dshTool, setup.executableURL(.dsh)].compactMap { $0 }.first { url in
            url.lastPathComponent == "dsh"
                && FileManager.default.isExecutableFile(atPath: url.path)
                && (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
        }
    }
    private var worker: PawDshSetup { PawDshSetup(pluginDir: pluginDir) }
    private var store: PawDshPluginStore {
        PawDshPluginStore(installDir: PawBridgePaths.dshPluginInstallURL,
                          bundledDir: PawBridgePaths.bundledDshPluginURL,
                          pawBin: PawBridgePaths.bundledCLIPath)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            note(PawL10n.tr("把 pawside-dsh 插件安装到 dsh profile，获得与 Codex 桌面端一致的进度、提问和补充指令联动。",
                            "Install pawside-dsh into a dsh profile for the same progress, questions and instructions as the Codex desktop integration."))
            pluginRow
            if loaded && pluginDir == nil {
                note(PawL10n.tr("当前爪爪缺少内置的 pawside-dsh 插件，请更新爪爪后重试。",
                                "This copy of Pawside is missing the bundled pawside-dsh plugin. Update Pawside and try again."), issue: true)
            }
            if let tool {
                toolRow(tool)
                if profiles.isEmpty { emptyProfiles } else { profileList }
            } else {
                missingTool
            }
            if let feedback { note(feedback, issue: failed) }
            if !hub.settings.allowInteractiveAsk {
                note(PawL10n.tr("「提问和传话」已关闭；开启后，dsh 的提问可显示在桌宠卡片里。",
                                "Questions and messages are off. Turn them on to answer dsh questions in Pawside cards."))
            }
            note(PawL10n.tr("安装或移除后，新开一轮 dsh 会话或重启宿主后生效。",
                            "Start a new dsh session or restart the host after installing or removing."))
        }
        .task { await reload() }
        .alert(item: $pending) { action in alert(for: action) }
    }

    private var pluginRow: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("pawside-dsh")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                Text(pluginSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(availableUpdate == nil ? PawTheme.muted : PawTheme.mint)
            }
            Spacer(minLength: 6)
            if checkingUpdate || installingUpdate {
                ProgressView().controlSize(.small)
            } else {
                Button(PawL10n.tr("检查更新", "Check for Updates")) { checkForUpdate() }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                    .disabled(pluginDir == nil || refreshing || busy != nil)
                if let availableUpdate {
                    Button(PawL10n.tr("安装 v\(availableUpdate.version)", "Install v\(availableUpdate.version)")) {
                        installUpdate(availableUpdate)
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                    .disabled(refreshing || busy != nil)
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 14))
    }

    private var pluginSummary: String {
        if let update = availableUpdate {
            return PawL10n.tr("当前 v\(pluginVersion ?? "?") · 可更新到 v\(update.version)",
                              "Installed v\(pluginVersion ?? "?") · v\(update.version) available")
        }
        if let pluginVersion { return PawL10n.tr("已安装 v\(pluginVersion)", "Installed v\(pluginVersion)") }
        if loaded && pluginDir == nil { return PawL10n.tr("插件目录不可用", "Plugin directory unavailable") }
        return PawL10n.tr("正在准备插件目录…", "Preparing the plugin directory…")
    }

    private func checkForUpdate() {
        guard !checkingUpdate else { return }
        let store = self.store
        checkingUpdate = true
        availableUpdate = nil
        feedback = nil
        failed = false
        Task {
            do {
                let update = try await store.checkForUpdate()
                availableUpdate = update
                failed = false
                feedback = update.map {
                    PawL10n.tr("发现新版本 v\($0.version)。", "Version \($0.version) is available.")
                } ?? PawL10n.tr("已是最新版本。", "You’re up to date.")
            } catch let failure as PawDshPluginStore.Failure {
                failed = true
                feedback = updateFailure(failure)
            } catch {
                failed = true
                feedback = PawL10n.tr("检查更新失败。", "Could not check for updates.")
            }
            checkingUpdate = false
        }
    }

    private func installUpdate(_ update: PawDshPluginStore.Update) {
        guard !installingUpdate else { return }
        let store = self.store
        installingUpdate = true
        feedback = nil
        failed = false
        Task {
            do {
                try await store.install(update)
                availableUpdate = nil
                failed = false
                feedback = PawL10n.tr("pawside-dsh 已更新到 v\(update.version)。新开一轮 dsh 会话或重启宿主后生效。",
                                      "pawside-dsh is now v\(update.version). Start a new dsh session or restart the host.")
            } catch let failure as PawDshPluginStore.Failure {
                failed = true
                feedback = updateFailure(failure)
            } catch {
                failed = true
                feedback = PawL10n.tr("安装更新失败，现有版本已保留。", "The update failed; the installed version was kept.")
            }
            installingUpdate = false
            state.showToast(feedback ?? "", error: failed)
            await reload(keepFeedback: true)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Label(PawL10n.tr("DeepSeek Harness", "DeepSeek Harness"), systemImage: "terminal")
                .font(.system(size: 14, weight: .semibold))
            Text("dsh")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(PawTheme.muted)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(PawTheme.well, in: Capsule())
            Spacer(minLength: 6)
            Button(refreshing ? PawL10n.tr("检查中…", "Checking…") : PawL10n.tr("刷新", "Refresh")) {
                Task { await reload() }
            }
            .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
            .disabled(refreshing || busy != nil || checkingUpdate || installingUpdate)
        }
    }

    private func toolRow(_ tool: URL) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal").font(.system(size: 12)).foregroundStyle(PawTheme.mint)
            Text(verbatim: tool.path)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(PawTheme.muted)
                .lineLimit(1).truncationMode(.middle)
                .help(tool.path).textSelection(.enabled)
            Spacer(minLength: 6)
            Button(PawL10n.tr("更改…", "Change…")) { chooseProgram() }
                .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                .disabled(busy != nil)
        }
    }

    private var missingTool: some View {
        VStack(alignment: .leading, spacing: 8) {
            note(PawL10n.tr("未找到 dsh 命令行工具。先安装 DeepSeek Harness，或手动选择 dsh 文件。",
                            "dsh was not found. Install DeepSeek Harness, or choose the dsh executable."), issue: true)
            Button(PawL10n.tr("选择 dsh 命令行工具…", "Choose dsh…")) { chooseProgram() }
                .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                .disabled(busy != nil)
        }
    }

    private var emptyProfiles: some View {
        note(PawL10n.tr("还没有找到 dsh profile。先运行一次 dsh，再点刷新。",
                        "No dsh profiles yet. Run dsh once, then refresh."))
    }

    private var profileList: some View {
        VStack(spacing: 0) {
            ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                if index > 0 { Divider() }
                profileRow(profile)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 4)
        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 14))
    }

    private func profileRow(_ profile: PawDshSetup.Profile) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: profile.name)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                Text(verbatim: statusText(profile))
                    .font(.system(size: 12))
                    .foregroundStyle(statusColor(profile))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if busy == profile.name {
                ProgressView().controlSize(.small)
            } else if profile.isDesktop {
                if pluginDir != nil {
                    Button(PawL10n.tr("复制插件目录", "Copy plugin path")) { copyPluginDirectory() }
                        .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                }
            } else if !profile.isDesktop && pluginDir != nil {
                actionButton(profile)
            }
        }
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private func actionButton(_ profile: PawDshSetup.Profile) -> some View {
        switch profile.state {
        case .absent:
            actionButton(PawL10n.tr("安装", "Install"), profile: profile, kind: .install)
        case .disabled:
            actionButton(PawL10n.tr("启用", "Enable"), profile: profile, kind: .repair)
        case .broken:
            actionButton(PawL10n.tr("修复", "Repair"), profile: profile, kind: .repair)
        case .enabled:
            HStack(spacing: 6) {
                if !worker.linksToBundledPlugin(profile) {
                    actionButton(PawL10n.tr("更新链接", "Update link"), profile: profile, kind: .updateLink)
                }
                actionButton(PawL10n.tr("移除", "Remove"), profile: profile, kind: .remove)
            }
        case .invalid:
            EmptyView()
        }
    }

    private func actionButton(_ title: String, profile: PawDshSetup.Profile, kind: Action.Kind) -> some View {
        Button(title) { pending = Action(kind: kind, profile: profile) }
            .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
            .disabled(busy != nil || refreshing || checkingUpdate || installingUpdate)
    }

    private func statusText(_ profile: PawDshSetup.Profile) -> String {
        switch profile.state {
        case .absent:
            return profile.isDesktop
                ? PawL10n.tr("由 DSH Desktop 管理，请在 DSH Desktop 的插件页安装。",
                             "Managed by DSH Desktop. Install it from the DSH Desktop plugins page.")
                : PawL10n.tr("未安装", "Not installed")
        case .enabled:
            return profile.isDesktop
                ? PawL10n.tr("已启用 · 由 DSH Desktop 管理", "Enabled · managed by DSH Desktop")
                : worker.linksToBundledPlugin(profile)
                    ? PawL10n.tr("已启用 · 使用爪爪管理的插件目录", "Enabled · using Pawside’s managed plugin")
                    : PawL10n.tr("已启用 · 链接位置与爪爪管理的插件目录不同", "Enabled · linked to a different plugin location")
        case .disabled:
            return PawL10n.tr("已安装，未启用", "Installed, not enabled")
        case .broken(.missingDependency):
            return PawL10n.tr("需要修复：缺少依赖记录", "Needs repair: dependency entry is missing")
        case .broken(.brokenLink):
            return PawL10n.tr("需要修复：插件链接已失效", "Needs repair: plugin link is broken")
        case .invalid:
            return PawL10n.tr("package.json 无法读取", "package.json could not be read")
        }
    }

    private func statusColor(_ profile: PawDshSetup.Profile) -> Color {
        switch profile.state {
        case .enabled: return PawTheme.mint
        case .broken, .invalid: return PawTheme.danger
        default: return PawTheme.muted
        }
    }

    private func alert(for action: Action) -> Alert {
        let name = action.profile.name
        let path = pluginDir?.path ?? "pawside-dsh"
        let title: String
        let message: String
        let confirm: String
        switch action.kind {
        case .install:
            title = PawL10n.tr("安装到 \(name)？", "Install into \(name)?")
            message = PawL10n.tr("将运行 dsh plugin --profile \(name) add link:\(path)，把爪爪管理的 pawside-dsh 插件链接进这个 profile。之后可在本页更新插件，其他插件会保留。",
                                  "This runs dsh plugin --profile \(name) add link:\(path) to link Pawside’s managed pawside-dsh plugin into this profile. You can update it from this page, and other plugins stay unchanged.")
            confirm = PawL10n.tr("安装", "Install")
        case .updateLink:
            title = PawL10n.tr("更新 \(name) 的插件链接？", "Update the plugin link for \(name)?")
            message = PawL10n.tr("将先移除再从爪爪管理的插件目录重新安装 pawside-dsh，让这个 profile 跟随插件更新。其他插件会保留。",
                                  "This removes and reinstalls pawside-dsh from Pawside’s managed plugin directory so this profile follows plugin updates. Other plugins stay unchanged.")
            confirm = PawL10n.tr("更新链接", "Update Link")
        case .repair:
            title = PawL10n.tr("修复 \(name)？", "Repair \(name)?")
            message = PawL10n.tr("将按当前状态补齐缺失的依赖或 bundle 登记；需要重新安装时，会先移除再从爪爪管理的插件目录安装 pawside-dsh。其他插件会保留。",
                                  "This restores a missing dependency or bundle entry. When a reinstall is needed, it removes and reinstalls pawside-dsh from Pawside’s managed plugin directory. Other plugins stay unchanged.")
            confirm = PawL10n.tr("修复", "Repair")
        case .remove:
            title = PawL10n.tr("从 \(name) 移除？", "Remove from \(name)?")
            message = PawL10n.tr("将运行 dsh plugin --profile \(name) remove pawside-dsh。这个 profile 的其他插件和设置会保留。",
                                  "This runs dsh plugin --profile \(name) remove pawside-dsh. Other plugins and settings in this profile stay unchanged.")
            confirm = PawL10n.tr("移除", "Remove")
        }
        let primary: Alert.Button = action.kind == .remove
            ? .destructive(Text(confirm)) { perform(action) }
            : .default(Text(confirm)) { perform(action) }
        return Alert(title: Text(title), message: Text(message), primaryButton: primary,
                     secondaryButton: .cancel(Text(PawL10n.tr("取消", "Cancel"))))
    }

    private func perform(_ action: Action) {
        guard let tool, busy == nil else { return }
        let worker = self.worker
        let name = action.profile.name
        let kind = action.kind
        busy = name
        feedback = nil
        failed = false
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> PawDshSetup.Outcome in
                switch kind {
                case .install: return worker.install(profile: name, using: tool)
                case .repair, .updateLink: return worker.repair(profile: name, using: tool)
                case .remove: return worker.remove(profile: name, using: tool)
                }
            }.value
            busy = nil
            switch outcome {
            case .success:
                failed = false
                feedback = successMessage(action)
            case .failure(let failure):
                failed = true
                feedback = failureMessage(failure, action: action)
            }
            state.showToast(feedback ?? "", error: failed)
            await reload(keepFeedback: true)
        }
    }

    private func successMessage(_ action: Action) -> String {
        let name = action.profile.name
        switch action.kind {
        case .install, .repair:
            return PawL10n.tr("已把 pawside-dsh 安装到 \(name)。新开一轮 dsh 会话或重启宿主后生效。",
                              "pawside-dsh is installed in \(name). Start a new dsh session or restart the host.")
        case .updateLink:
            return PawL10n.tr("已把 \(name) 的 pawside-dsh 链接更新到爪爪管理的插件目录。新开一轮 dsh 会话或重启宿主后生效。",
                              "The pawside-dsh link in \(name) now uses Pawside’s managed plugin directory. Start a new dsh session or restart the host.")
        case .remove:
            return PawL10n.tr("已从 \(name) 移除 pawside-dsh。", "pawside-dsh was removed from \(name).")
        }
    }

    private func failureMessage(_ failure: PawDshSetup.Failure, action: Action) -> String {
        let name = action.profile.name
        switch failure {
        case .missingPlugin:
            return PawL10n.tr("当前爪爪缺少内置的 pawside-dsh 插件，请更新爪爪后重试。",
                              "This copy of Pawside is missing the bundled pawside-dsh plugin. Update Pawside and try again.")
        case .missingTool:
            return PawL10n.tr("未找到 dsh 命令行工具，请手动选择 dsh 文件。",
                              "The dsh executable was not found. Choose the dsh file.")
        case .invalidProfile:
            return PawL10n.tr("profile 名称无效。", "The profile name is invalid.")
        case .desktopManaged:
            return PawL10n.tr("DSH Desktop 的 profile 由桌面端管理。",
                              "The DSH Desktop profile is managed by the desktop app.")
        case .timedOut:
            return PawL10n.tr("dsh 命令超时，请稍后重试。", "The dsh command timed out. Try again later.")
        case .verificationFailed:
            return PawL10n.tr("dsh 已返回命令结果，但 profile 的实际状态没有变为预期值。请刷新后重试。",
                              "dsh returned a result, but the profile did not end in the expected state. Refresh and try again.")
        case .command(let detail):
            switch action.kind {
            case .install:
                return PawL10n.tr("安装到 \(name) 失败：\(detail)", "Install into \(name) failed: \(detail)")
            case .repair:
                return PawL10n.tr("修复 \(name) 失败：\(detail)", "Repair \(name) failed: \(detail)")
            case .updateLink:
                return PawL10n.tr("更新 \(name) 的插件链接失败：\(detail)", "Updating the plugin link for \(name) failed: \(detail)")
            case .remove:
                return PawL10n.tr("从 \(name) 移除失败：\(detail)", "Remove from \(name) failed: \(detail)")
            }
        }
    }

    @MainActor
    private func reload(keepFeedback: Bool = false) async {
        if !keepFeedback {
            feedback = nil
            failed = false
        }
        refreshing = true
        let store = self.store
        let result = await Task.detached(priority: .utility) {
            () -> (URL?, String?, [PawDshSetup.Profile], PawDshPluginStore.Failure?) in
            do {
                let directory = try store.prepare()
                return (directory, store.installedVersion(),
                        PawDshSetup(pluginDir: directory).profiles(), nil)
            } catch let failure as PawDshPluginStore.Failure {
                return (nil, nil, PawDshSetup(pluginDir: nil).profiles(), failure)
            } catch {
                return (nil, nil, PawDshSetup(pluginDir: nil).profiles(), .missingBundledPlugin)
            }
        }.value
        pluginDir = result.0
        pluginVersion = result.1
        profiles = result.2
        loaded = true
        if let failure = result.3 {
            failed = true
            feedback = updateFailure(failure)
        } else if let update = availableUpdate, update.version == pluginVersion {
            availableUpdate = nil
        }
        refreshing = false
    }

    private func updateFailure(_ failure: PawDshPluginStore.Failure) -> String {
        switch failure {
        case .missingBundledPlugin:
            return PawL10n.tr("当前爪爪缺少内置的 pawside-dsh 插件，请更新爪爪后重试。",
                              "This copy of Pawside is missing the bundled pawside-dsh plugin. Update Pawside and try again.")
        case .invalidManifest, .invalidDownloadURL:
            return PawL10n.tr("更新源返回的插件信息无效，请稍后重试。",
                              "The update source returned invalid plugin information. Try again later.")
        case .incompatible(let compat):
            return PawL10n.tr("这个插件版本需要更新的爪爪（兼容标记 \(compat)）。请先更新爪爪。",
                              "This plugin release needs a newer Pawside (compatibility \(compat)). Update Pawside first.")
        case .network:
            return PawL10n.tr("连不上更新源，请检查网络后重试。", "Could not reach the update source. Check your connection and try again.")
        case .responseTooLarge:
            return PawL10n.tr("更新包超出大小限制。", "The update package exceeds the size limit.")
        case .checksumMismatch:
            return PawL10n.tr("更新包校验失败，现有版本已保留。", "The update package failed verification; the installed version was kept.")
        case .invalidArchive, .invalidPackage:
            return PawL10n.tr("更新包内容无效，现有版本已保留。", "The update package is invalid; the installed version was kept.")
        case .installFailed:
            return PawL10n.tr("写入插件目录失败，现有版本已保留。", "Could not write the plugin directory; the installed version was kept.")
        }
    }

    private func chooseProgram() {
        let panel = NSOpenPanel()
        panel.message = PawL10n.tr("请选择 DeepSeek Harness 的 dsh 命令行工具。",
                                   "Choose the dsh command-line tool for DeepSeek Harness.")
        panel.prompt = PawL10n.tr("选择", "Choose")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard url.lastPathComponent == "dsh", FileManager.default.isExecutableFile(atPath: url.path) else {
            state.showToast(PawL10n.tr("请选择名为 dsh 的可执行文件", "Choose an executable named dsh"), error: true)
            return
        }
        state.dshTool = url
    }

    private func copyPluginDirectory() {
        guard let path = pluginDir?.path else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(path, forType: .string)
        state.showToast(PawL10n.tr("已复制爪爪管理的 dsh 插件目录", "Copied Pawside’s managed dsh plugin path"))
    }

    private func note(_ text: String, issue: Bool = false) -> some View {
        Text(verbatim: text)
            .font(.system(size: 12.5))
            .foregroundStyle(issue ? PawTheme.danger : PawTheme.muted)
            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }
}
