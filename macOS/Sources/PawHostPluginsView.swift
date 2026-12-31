import AppKit
import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Online Signed Host Plugin Catalog Market

@MainActor
final class PawHostMarket: ObservableObject {
    static let shared = PawHostMarket()
    private static let sourceKey = "PawHostPluginMarketSource"
    static let defaultSource = PawMarketSource.standard
    /// Official catalog Ed25519 public key (raw 32 bytes Base64) pinned for the official catalog.
    static let officialPinnedPublicKey: String? = "H8H1Tpb4XYuNjtPHAHfCCInS0R/YXl5dIAOWuqXCDBY="

    @Published private(set) var sourceAddress: String
    @Published private(set) var catalog: PawHostCatalog?
    @Published private(set) var loading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var lastUpdated: Date?

    private let store: PawHostPackageStore

    init(supportDir: URL = PawBridgePaths.supportDir) {
        self.store = PawHostPackageStore(supportDir: supportDir)
        let saved = UserDefaults.standard.string(forKey: Self.sourceKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceAddress = (saved?.isEmpty == false ? saved! : Self.defaultSource)
    }

    func setSource(_ raw: String) throws {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? Self.defaultSource : trimmed
        _ = try PawMarketSource(target)
        sourceAddress = target
        if target == Self.defaultSource {
            UserDefaults.standard.removeObject(forKey: Self.sourceKey)
        } else {
            UserDefaults.standard.set(target, forKey: Self.sourceKey)
        }
        catalog = nil
        errorMessage = nil
    }

    func refresh() async {
        guard !loading else { return }
        loading = true
        errorMessage = nil
        let addr = sourceAddress
        let store = self.store
        let pinnedOfficial = (addr.lowercased() == Self.defaultSource.lowercased()) ? Self.officialPinnedPublicKey : nil
        do {
            let source = try PawMarketSource(addr)
            let url = source.base.appendingPathComponent("host-index.json")
            let data = try await Self.fetch(url: url, limit: PawHostValidator.maxCatalogBytes)
            let pins = store.trustPins.load()
            let preDecoded = try JSONDecoder().decode(PawHostCatalog.self, from: data)
            let existingPin = pins.catalogs[preDecoded.catalogId]
            let pinnedKey = pinnedOfficial ?? existingPin?.publicKey
            let minRev = existingPin?.maxSeenRevision ?? 0
            let validated = try PawHostValidator.validateCatalog(
                data,
                pinnedPublicKey: pinnedKey,
                minRevision: minRev,
                now: Date()
            )
            try store.trustPins.pinOrVerifyCatalog(validated, sourceURL: source.base.absoluteString)
            catalog = validated
            lastUpdated = Date()
        } catch let err as PawHostPluginError {
            errorMessage = err.description
        } catch {
            errorMessage = PawL10n.tr("无法加载宿主插件目录：\(error.localizedDescription)",
                                      "Could not load host plugin catalog: \(error.localizedDescription)")
        }
        loading = false
    }

    func downloadAndVerify(_ entry: PawHostCatalogEntry) async throws -> PawVerifiedHostPackage {
        guard let catalog else {
            throw PawHostPluginError.invalidCatalog("尚未加载宿主插件目录")
        }
        let source = try PawMarketSource(sourceAddress)
        return try await store.downloadAndVerify(
            entry: entry,
            catalog: catalog,
            baseURL: source.base,
            downloader: Self.fetch
        )
    }

    @Sendable static func fetch(url: URL, limit: Int) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Pawside-Host-Market/1", forHTTPHeaderField: "User-Agent")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw PawHostPluginError.ioFailed("HTTP 请求失败")
        }
        guard data.count <= limit else {
            throw PawHostPluginError.ioFailed("返回内容超过大小限制")
        }
        return data
    }
}

// MARK: - Host Plugins Tab View

struct PawHostPluginsView: View {
    @ObservedObject var state: AppState
    @ObservedObject var hub: PawBridgeHub
    @Binding var pendingImportURL: URL?
    @StateObject private var hostMarket = PawHostMarket.shared

    @PawViewState private var profiles: [PawHostProfile] = []
    @PawViewState private var selectedProfile: String = ""
    @PawViewState private var refreshing = false
    @PawViewState private var downloadingId: String?
    @PawViewState private var editingSource = false
    @PawViewState private var sourceDraft = ""
    @PawViewState private var feedback: String?
    @PawViewState private var failed = false
    @PawViewState private var verifiedCandidate: PawVerifiedHostPackage?
    @PawViewState private var candidatePlan: PawHostInstallPlan?
    @PawViewState private var cleanDataOnRemove = false
    @PawViewState private var pendingRemoval: PawHostInstalledPlugin?
    @PawViewState private var cachedVersionsByPlugin: [String: [PawCachedHostVersion]] = [:]
    @PawViewState private var thinClientReady = false

    private var dshTool: URL? {
        let setup = PawAgentSetup(cliPath: PawBridgePaths.bundledCLIPath)
        return [state.dshTool, setup.executableURL(.dsh)].compactMap { $0 }.first { url in
            url.lastPathComponent == "dsh"
                && FileManager.default.isExecutableFile(atPath: url.path)
                && (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
        }
    }

    private func makeCenter() -> PawHostPluginCenter {
        let adapter = PawDshHostAdapter(dshExecutable: dshTool)
        return PawHostPluginCenter(supportDir: PawBridgePaths.supportDir, adapters: [adapter])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerCard
            onlineCatalogSection
            if let feedback {
                HStack(spacing: 8) {
                    Image(systemName: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(failed ? PawTheme.danger : PawTheme.mint)
                    Text(feedback)
                        .font(.system(size: 12.5))
                        .foregroundStyle(failed ? PawTheme.danger : PawTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 12))
            }
            if let verified = verifiedCandidate, let plan = candidatePlan {
                planReviewCard(verified: verified, plan: plan)
            }
            profilesSection
        }
        .task {
            await reload()
            if hostMarket.catalog == nil { await hostMarket.refresh() }
        }
        .onChange(of: pendingImportURL, initial: true) { _, url in
            guard let url else { return }
            pendingImportURL = nil
            inspectLocalPackage(url)
        }
        .alert(item: $pendingRemoval) { item in
            Alert(
                title: Text(PawL10n.tr("移除宿主插件 \(item.hostPackageName)？",
                                       "Remove host plugin \(item.hostPackageName)?")),
                message: Text(cleanDataOnRemove
                              ? PawL10n.tr("将从 \(item.profile) 移除该插件、吊销桥凭据，并清理声明的宿主持久数据。",
                                           "Removes the plugin from \(item.profile), revokes bridge credentials, and deletes declared persistent data.")
                              : PawL10n.tr("将从 \(item.profile) 移除该插件并吊销桥凭据，宿主持久数据会保留。",
                                           "Removes the plugin from \(item.profile) and revokes bridge credentials. Host data is kept.")),
                primaryButton: .destructive(Text(PawL10n.tr("移除", "Remove"))) {
                    performRemove(item, cleanData: cleanDataOnRemove)
                },
                secondaryButton: .cancel(Text(PawL10n.tr("取消", "Cancel")))
            )
        }
    }

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Label(PawL10n.tr("外部宿主插件", "External Host Plugins"), systemImage: "shippingbox")
                    .font(.system(size: 14, weight: .semibold))
                Text("dsh")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(PawTheme.muted)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(PawTheme.well, in: Capsule())
                Spacer()
                Button(PawL10n.tr("导入 .pawpkg…", "Import .pawpkg…")) { pickPackage() }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                Button(refreshing ? PawL10n.tr("检查中…", "Checking…") : PawL10n.tr("刷新", "Refresh")) {
                    Task {
                        await reload()
                        await hostMarket.refresh()
                    }
                }
                .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                .disabled(refreshing || hostMarket.loading)
            }
            Text(PawL10n.tr("宿主插件代码由外部宿主运行，爪爪负责 Ed25519 验签、两阶段兼容预检、不可变版本缓存、回滚与受限桥凭据。",
                            "Host plugin code runs in the external host. Pawside handles Ed25519 verification, two-stage compatibility checks, immutable version caching, rollback, and scoped bridge credentials."))
                .font(.system(size: 12))
                .foregroundStyle(PawTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Image(systemName: thinClientReady ? "checkmark.seal.fill" : "exclamationmark.circle")
                    .foregroundStyle(thinClientReady ? PawTheme.mint : PawTheme.muted)
                Text(PawL10n.tr("稳定 paw 桥入口：\(PawBridgePaths.thinClientURL.path)",
                                "Stable paw bridge: \(PawBridgePaths.thinClientURL.path)"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(PawTheme.muted)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(PawL10n.tr("复制路径", "Copy Path")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(PawBridgePaths.thinClientURL.path, forType: .string)
                    state.showToast(PawL10n.tr("已复制稳定桥入口路径", "Copied stable bridge path"))
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(PawTheme.accent)
            }
        }
        .padding(14)
        .background(PawTheme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private var onlineCatalogSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label(PawL10n.tr("在线宿主目录", "Online Host Catalog"), systemImage: "globe")
                    .font(.system(size: 13.5, weight: .semibold))
                if let cat = hostMarket.catalog {
                    Text("rev \(cat.revision)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(PawTheme.muted)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(PawTheme.well, in: Capsule())
                    if cat.signature != nil {
                        Label(cat.trustLevel == "official"
                              ? PawL10n.tr("官方已签名", "Official Signed")
                              : PawL10n.tr("Ed25519 已固定", "Ed25519 Pinned"),
                              systemImage: "checkmark.shield.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(PawTheme.mint)
                    }
                }
                Spacer()
                Button(editingSource ? PawL10n.tr("收起来源", "Close Source") : PawL10n.tr("目录来源", "Source")) {
                    sourceDraft = hostMarket.sourceAddress
                    editingSource.toggle()
                }
                .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
            }

            if editingSource {
                HStack(spacing: 8) {
                    TextField(PawL10n.tr("作者/仓库/子目录、HTTPS 或 http://127.0.0.1:端口",
                                         "owner/repo/path, HTTPS, or http://127.0.0.1:port"),
                              text: $sourceDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                    Button(PawL10n.tr("保存并刷新", "Save & Refresh")) {
                        do {
                            try hostMarket.setSource(sourceDraft)
                            editingSource = false
                            failed = false
                            Task { await hostMarket.refresh() }
                        } catch {
                            failed = true
                            feedback = "\(error)"
                        }
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                }
            }

            if hostMarket.loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(PawL10n.tr("正在校验已签名宿主目录…", "Verifying signed host catalog…"))
                        .font(.system(size: 12))
                        .foregroundStyle(PawTheme.muted)
                }
            } else if let err = hostMarket.errorMessage {
                Text(err)
                    .font(.system(size: 12))
                    .foregroundStyle(PawTheme.danger)
            } else if let cat = hostMarket.catalog {
                if cat.plugins.isEmpty {
                    Text(PawL10n.tr("当前宿主目录暂无可安装插件。", "No host plugins listed in this catalog."))
                        .font(.system(size: 12))
                        .foregroundStyle(PawTheme.muted)
                } else {
                    ForEach(cat.plugins, id: \.packagePath) { entry in
                        catalogEntryRow(entry, catalog: cat)
                    }
                }
            }
        }
        .padding(14)
        .background(PawTheme.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func catalogEntryRow(_ entry: PawHostCatalogEntry, catalog: PawHostCatalog) -> some View {
        let center = makeCenter()
        let preflight = center.preflight(entry: entry, catalog: catalog)
        let installedMatch = profiles.flatMap(\.plugins).first {
            $0.host == entry.host && ($0.pluginId == entry.id || $0.hostPackageName == entry.hostPackageName)
        }
        let isUpToDate = installedMatch?.version == entry.version
        let canUpdate = installedMatch?.version.map { PawHostValidator.isVersion(entry.version, newerThan: $0) } ?? false
        let isDownloading = downloadingId == entry.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.name)
                            .font(.system(size: 13, weight: .semibold))
                        Text("v\(entry.version)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(PawTheme.muted)
                        Text(entry.host)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(PawTheme.muted)
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(PawTheme.card, in: Capsule())
                    }
                    Text(entry.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(PawTheme.muted)
                }
                Spacer()
                if isDownloading {
                    ProgressView().controlSize(.small)
                } else if preflight.revokedReason != nil {
                    Label(PawL10n.tr("已吊销", "Revoked"), systemImage: "xmark.octagon.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PawTheme.danger)
                } else if !preflight.compat.compatible {
                    Text(PawL10n.tr("需更新 \(preflight.compat.missingProvider?.rawValue ?? "环境")",
                                    "Update \(preflight.compat.missingProvider?.rawValue ?? "env")"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(PawTheme.danger)
                } else {
                    Button(canUpdate
                           ? PawL10n.tr("更新到 v\(entry.version)", "Update to v\(entry.version)")
                           : (isUpToDate
                              ? PawL10n.tr("查看 / 重装", "Inspect")
                              : PawL10n.tr("下载并预览", "Download & Plan"))) {
                        downloadCatalogEntry(entry, revokedReason: preflight.revokedReason)
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true)).fixedSize()
                }
            }
            if let rev = preflight.revokedReason {
                Text(PawL10n.tr("安全拦截：\(rev)", "Security block: \(rev)"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(PawTheme.danger)
            } else if !preflight.compat.compatible {
                Text(preflight.compat.reasons.joined(separator: "；"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(PawTheme.danger)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 12))
    }

    private func planReviewCard(verified: PawVerifiedHostPackage, plan: PawHostInstallPlan) -> some View {
        let m = verified.manifest
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(m.name)  v\(m.version)")
                        .font(.system(size: 14, weight: .semibold))
                    Text("\(m.id) · \(m.publisher.name) · key \(m.publisher.keyId.prefix(12))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(PawTheme.muted)
                }
                Spacer()
                Label(verified.signature != nil
                      ? PawL10n.tr("Ed25519 已验签", "Ed25519 Verified")
                      : PawL10n.tr("本地未签名", "Local Unsigned"),
                      systemImage: verified.signature != nil ? "checkmark.shield.fill" : "exclamationmark.shield")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(verified.signature != nil ? PawTheme.mint : PawTheme.danger)
            }

            Text(m.summary)
                .font(.system(size: 12.5))
                .foregroundStyle(PawTheme.ink)

            if !profiles.isEmpty {
                HStack(spacing: 8) {
                    Text(PawL10n.tr("目标 profile：", "Target profile:"))
                        .font(.system(size: 12))
                        .foregroundStyle(PawTheme.muted)
                    Picker("", selection: $selectedProfile) {
                        ForEach(profiles) { prof in
                            Text(prof.mode == .handoff ? "\(prof.name) (移交)" : prof.name).tag(prof.name)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 200)
                    .onChange(of: selectedProfile) { _, newProfile in
                        rebuildPlan(verified: verified, profile: newProfile)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(PawL10n.tr("爪爪桥能力：\(m.bridgeCapabilities.joined(separator: ", "))",
                                "Bridge capabilities: \(m.bridgeCapabilities.joined(separator: ", "))"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(PawTheme.muted)
                if !m.bridgePermissions.events.isEmpty {
                    Text(PawL10n.tr("允许事件：\(m.bridgePermissions.events.joined(separator: ", "))",
                                    "Allowed events: \(m.bridgePermissions.events.joined(separator: ", "))"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(PawTheme.muted)
                }
                if let diff = plan.permissionDiff, diff.requiresReapproval {
                    Text(PawL10n.tr("权限变更需重新确认（新增能力：\(diff.addedCapabilities.joined(separator: ", "))；新增事件：\(diff.addedEvents.joined(separator: ", "))）",
                                    "Permission expansion requires re-approval"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PawTheme.danger)
                }
                if !plan.stage1Compat.compatible {
                    Text(PawL10n.tr("不兼容（需更新 \(plan.stage1Compat.missingProvider?.rawValue ?? "环境")）：\(plan.stage1Compat.reasons.joined(separator: "；"))",
                                    "Incompatible: \(plan.stage1Compat.reasons.joined(separator: "; "))"))
                        .font(.system(size: 12))
                        .foregroundStyle(PawTheme.danger)
                }
                if let rev = plan.revocationReason {
                    Text(PawL10n.tr("安全拦截（已吊销）：\(rev)", "Revoked: \(rev)"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PawTheme.danger)
                }
            }

            HStack(spacing: 10) {
                Button(PawL10n.tr("取消", "Cancel")) {
                    verifiedCandidate = nil
                    candidatePlan = nil
                }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                Spacer()
                Button(plan.profileMode == .handoff
                       ? PawL10n.tr("准备移交目录", "Prepare Handoff Directory")
                       : PawL10n.tr("确认授权并安装到 \(plan.profile)", "Approve & Install to \(plan.profile)")) {
                    executePlan(plan: plan, verified: verified)
                }
                .buttonStyle(PawSoftButtonStyle(compact: true))
                .disabled(plan.revocationReason != nil || !plan.stage1Compat.compatible || !plan.stage2NativeValid)
            }
        }
        .padding(14)
        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 16))
    }

    private var profilesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            if profiles.isEmpty {
                Text(PawL10n.tr("未检测到 dsh profile。可在「设置 → AI 互联 → dsh」配置 dsh 工具路径。",
                                "No dsh profiles found. Configure dsh in Settings → AI Hub."))
                    .font(.system(size: 12.5))
                    .foregroundStyle(PawTheme.muted)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(PawTheme.card, in: RoundedRectangle(cornerRadius: 16))
            } else {
                ForEach(profiles) { profile in
                    profileCard(profile)
                }
            }
        }
    }

    private func profileCard(_ profile: PawHostProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(profile.name)
                    .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                Text(profile.mode == .handoff
                     ? PawL10n.tr("外部桌面端托管 (handoff)", "Externally managed (handoff)")
                     : PawL10n.tr("可托管 (managed)", "Managed"))
                    .font(.system(size: 11))
                    .foregroundStyle(PawTheme.muted)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(PawTheme.well, in: Capsule())
                Spacer()
                Text(PawL10n.tr("\(profile.plugins.count) 个插件", "\(profile.plugins.count) plugins"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(PawTheme.muted)
            }
            if profile.plugins.isEmpty {
                Text(PawL10n.tr("当前 profile 尚未安装插件。", "No plugins installed in this profile."))
                    .font(.system(size: 12))
                    .foregroundStyle(PawTheme.muted)
            } else {
                ForEach(profile.plugins) { plugin in
                    installedPluginRow(plugin, mode: profile.mode)
                }
            }
        }
        .padding(14)
        .background(PawTheme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func installedPluginRow(_ item: PawHostInstalledPlugin, mode: PawHostProfileMode) -> some View {
        let pluginKey = item.pluginId ?? item.hostPackageName
        let cached = cachedVersionsByPlugin[pluginKey] ?? []
        let canRollback = mode == .managed && cached.count > 1 && item.pluginId != nil

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.hostPackageName)
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                        if let ver = item.version {
                            Text("v\(ver)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(PawTheme.muted)
                        }
                        Text(item.externallyManaged
                             ? PawL10n.tr("宿主自装", "Host-managed")
                             : PawL10n.tr("爪爪托管", "Pawside-managed"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(item.externallyManaged ? PawTheme.muted : PawTheme.mint)
                    }
                    if let issue = item.issue {
                        Text(PawL10n.tr("状态异常：\(issue)", "Issue: \(issue)"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(PawTheme.danger)
                    }
                }
                Spacer()
                if mode == .handoff, let dir = item.versionDir {
                    Button(PawL10n.tr("复制目录", "Copy Dir")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(dir, forType: .string)
                        state.showToast(PawL10n.tr("已复制不可变插件目录", "Copied immutable plugin directory"))
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true))
                } else if mode == .managed {
                    if canRollback, let pid = item.pluginId {
                        Button(PawL10n.tr("回滚上一版", "Rollback")) {
                            performRollback(host: item.host, pluginId: pid, profile: item.profile)
                        }
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                    }
                    Button(item.enabled ? PawL10n.tr("停用", "Disable") : PawL10n.tr("启用", "Enable")) {
                        toggleEnabled(item)
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true))
                    Button(PawL10n.tr("移除", "Remove")) {
                        cleanDataOnRemove = false
                        pendingRemoval = item
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true))
                }
            }
            if let pid = item.pluginId, let latestCached = cached.first, let eventRules = latestCached.manifest.events, !eventRules.isEmpty {
                eventPreferencesRow(host: item.host, pluginId: pid, rules: eventRules)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 12))
    }

    private func eventPreferencesRow(host: String, pluginId: String, rules: [PawHostEventRule]) -> some View {
        let store = PawHostEventPreferencesStore(supportDir: PawBridgePaths.supportDir)
        let pref = store.preference(host: host, pluginId: pluginId)
        return VStack(alignment: .leading, spacing: 4) {
            Text(PawL10n.tr("事件提醒偏好（点击切换静音）：", "Event reminders (click to mute):"))
                .font(.system(size: 11))
                .foregroundStyle(PawTheme.muted)
            HStack(spacing: 6) {
                ForEach(rules.prefix(6), id: \.event) { rule in
                    let muted = pref.mutedEvents.contains(rule.event)
                    Button {
                        try? store.update(host: host, pluginId: pluginId) { p in
                            if let idx = p.mutedEvents.firstIndex(of: rule.event) {
                                p.mutedEvents.remove(at: idx)
                            } else {
                                p.mutedEvents.append(rule.event)
                            }
                        }
                        Task { await reload() }
                    } label: {
                        Label(rule.label, systemImage: muted ? "bell.slash" : "bell")
                            .font(.system(size: 11))
                            .foregroundStyle(muted ? PawTheme.muted : PawTheme.ink)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(PawTheme.card, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(rule.mutable == false)
                }
            }
        }
    }

    // MARK: - Actions

    private func downloadCatalogEntry(_ entry: PawHostCatalogEntry, revokedReason: String?) {
        guard downloadingId == nil else { return }
        downloadingId = entry.id
        feedback = nil
        failed = false
        Task {
            do {
                let verified = try await hostMarket.downloadAndVerify(entry)
                verifiedCandidate = verified
                let defaultProf = profiles.first(where: { $0.mode == .managed })?.name ?? profiles.first?.name ?? "web"
                if selectedProfile.isEmpty { selectedProfile = defaultProf }
                rebuildPlan(verified: verified, profile: selectedProfile, revokedReason: revokedReason)
                failed = false
                feedback = PawL10n.tr("已下载并验签 \(verified.manifest.name) v\(verified.manifest.version)，请核对权限后安装。",
                                      "Downloaded and verified \(verified.manifest.name) v\(verified.manifest.version).")
            } catch {
                failed = true
                feedback = "\(error)"
            }
            downloadingId = nil
        }
    }

    private func pickPackage() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "pawpkg") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            inspectLocalPackage(url)
        }
    }

    private func inspectLocalPackage(_ url: URL) {
        do {
            let verified = try PawHostValidator.verifyArchive(at: url, requireSignature: false)
            verifiedCandidate = verified
            let defaultProf = profiles.first(where: { $0.mode == .managed })?.name ?? profiles.first?.name ?? "web"
            if selectedProfile.isEmpty { selectedProfile = defaultProf }
            rebuildPlan(verified: verified, profile: selectedProfile)
            failed = false
            feedback = PawL10n.tr("已校验 .pawpkg：\(verified.manifest.name) v\(verified.manifest.version)",
                                  "Verified .pawpkg: \(verified.manifest.name) v\(verified.manifest.version)")
        } catch {
            failed = true
            feedback = "\(error)"
        }
    }

    private func rebuildPlan(verified: PawVerifiedHostPackage, profile: String, revokedReason: String? = nil) {
        let center = makeCenter()
        do {
            candidatePlan = try center.buildPlan(verified: verified, profile: profile, revocationReason: revokedReason)
        } catch {
            failed = true
            feedback = "\(error)"
        }
    }

    private func executePlan(plan: PawHostInstallPlan, verified: PawVerifiedHostPackage) {
        let center = makeCenter()
        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try center.execute(plan: plan, verified: verified, userApproved: true)
                }.value
                failed = !result.applied && plan.profileMode == .managed
                feedback = result.message
                if let dir = result.installedVersionDir, plan.profileMode == .handoff {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(dir.path, forType: .string)
                }
                if result.applied {
                    verifiedCandidate = nil
                    candidatePlan = nil
                }
            } catch {
                failed = true
                feedback = "\(error)"
            }
            await reload()
        }
    }

    private func toggleEnabled(_ item: PawHostInstalledPlugin) {
        let center = makeCenter()
        Task {
            do {
                guard let adapter = center.adapter(for: item.host) else { return }
                try await Task.detached(priority: .userInitiated) {
                    try adapter.setEnabled(!item.enabled, hostPackageName: item.hostPackageName, profile: item.profile)
                }.value
                failed = false
                feedback = item.enabled
                    ? PawL10n.tr("已停用 \(item.hostPackageName)。", "Disabled \(item.hostPackageName).")
                    : PawL10n.tr("已启用 \(item.hostPackageName)。", "Enabled \(item.hostPackageName).")
            } catch {
                failed = true
                feedback = "\(error)"
            }
            await reload()
        }
    }

    private func performRollback(host: String, pluginId: String, profile: String) {
        let center = makeCenter()
        Task {
            do {
                let res = try await Task.detached(priority: .userInitiated) {
                    try center.rollbackOffline(host: host, pluginId: pluginId, profile: profile)
                }.value
                failed = !res.applied
                feedback = res.message
            } catch {
                failed = true
                feedback = "\(error)"
            }
            await reload()
        }
    }

    private func performRemove(_ item: PawHostInstalledPlugin, cleanData: Bool) {
        let center = makeCenter()
        let pid = item.pluginId ?? item.hostPackageName
        let persistentPaths = cachedVersionsByPlugin[pid]?.first?.manifest.hostEntry.persistentDataPaths ?? []
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try center.remove(host: item.host, pluginId: pid, hostPackageName: item.hostPackageName,
                                      profile: item.profile, cleanPersistentData: cleanData,
                                      persistentPaths: persistentPaths)
                }.value
                failed = false
                feedback = PawL10n.tr("已从 \(item.profile) 移除 \(item.hostPackageName)。",
                                      "Removed \(item.hostPackageName) from \(item.profile).")
            } catch {
                failed = true
                feedback = "\(error)"
            }
            await reload()
        }
    }

    private func reload() async {
        refreshing = true
        let center = makeCenter()
        let result = await Task.detached(priority: .userInitiated) {
            _ = try? PawBridgeThinClient.ensureInstalled(cliPath: PawBridgePaths.bundledCLIPath,
                                                         supportDir: PawBridgePaths.supportDir)
            _ = center.recoverPendingJournals()
            let profs = center.adapter(for: "dsh")?.inspectProfiles() ?? []
            var cacheMap: [String: [PawCachedHostVersion]] = [:]
            for p in profs {
                for item in p.plugins {
                    if let pid = item.pluginId {
                        cacheMap[pid] = center.store.cachedVersions(host: item.host, pluginId: pid)
                    }
                }
            }
            let ready = FileManager.default.isExecutableFile(atPath: PawBridgePaths.thinClientURL.path)
            return (profs, cacheMap, ready)
        }.value
        profiles = result.0
        cachedVersionsByPlugin = result.1
        thinClientReady = result.2
        if selectedProfile.isEmpty, let first = profiles.first(where: { $0.mode == .managed }) ?? profiles.first {
            selectedProfile = first.name
        }
        refreshing = false
    }
}
