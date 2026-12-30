import AppKit
import SwiftUI

struct PawLinkApproval: View {
    let name: String
    let fromAgent: Bool
    let target: String?
    let destination: PawLinkRecord.Destination
    let respond: (Bool) -> Void

    private var isPublic: Bool { if case .pages = destination { return true }; return false }

    func showPanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = PawL10n.tr("爪爪 · 确认连接", "Pawside · Review connection")
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        let view = NSHostingView(rootView: self)
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        return panel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(isPublic ? PawL10n.tr("公开发布「\(name)」？", "Publish \(name) publicly?") :
                    PawL10n.tr("将「\(name)」连接到这个项目？", "Connect \(name) to this project?"),
                  systemImage: isPublic ? "globe" : "folder")
                .font(.title2.bold())
            if fromAgent {
                Text(PawL10n.tr("助手请求的用途", "Agent’s requested use")).foregroundStyle(.secondary)
                Text(verbatim: target ?? PawL10n.tr("网站或应用", "Site or app"))
                    .lineLimit(3)
            }
            switch destination {
            case .project(let path):
                Text(PawL10n.tr("写入位置", "Destination")).foregroundStyle(.secondary)
                Text(verbatim: path).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Text(PawL10n.tr("爪爪会把名字、日常穿搭、动作图与自定义动作同步到这个目录下的独立文件夹。项目发布后，访客可以下载这些内容。",
                    "Pawside will sync the name, everyday outfit, artwork and custom actions to a dedicated subfolder. Visitors can download them when you publish the project."))
            case .pages(let owner):
                Text("GitHub Pages · \(owner)").font(.headline).textSelection(.enabled)
                Text(PawL10n.tr("爪爪将使用此账号的专用公开仓库，首次连接会创建仓库并开启 Pages。任何人都可下载名字、日常穿搭、动作图和自定义动作。后续修改会自动公开，断开后 Git 历史和已有副本仍会保留。",
                    "Pawside uses a dedicated public repository on this account and enables Pages on first connection. Anyone can download the name, everyday outfit, artwork and custom actions. Future changes publish automatically. Git history and existing copies remain after disconnection."))
            }
            Text(PawL10n.tr("原始照片、声音、生成提示和本机连接凭据留在 Mac 上。可在宠物档案的「嵌入」里暂停或断开。",
                            "Source photos, audio, prompts and credentials stay on your Mac. Pause or disconnect under Embed in the pet’s profile."))
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(PawL10n.tr("取消", "Cancel")) { respond(false) }.keyboardShortcut(.cancelAction)
                Button(isPublic ? PawL10n.tr("公开并自动同步", "Publish & Auto-Sync") :
                        PawL10n.tr("连接并同步", "Connect & Sync")) { respond(true) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 420, alignment: .leading).padding(22)
    }
}

struct PawLinkView: View {
    @ObservedObject var links: PawPetLinks
    let member: RosterMember
    let name: String
    let connected: Bool
    @PawViewState private var closing: PawLinkRecord?
    @PawViewState private var copied: String?

    var body: some View {
        PawCard(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                Label(PawL10n.tr("连接网站或应用", "Connect a site or app"), systemImage: "link")
                    .font(.system(size: 16, weight: .bold))
                Text(connected ?
                    PawL10n.tr("对助手说「把 \(name) 放到网站右下角，点它时挥爪」。在爪爪确认项目后，助手就能直接接入。",
                        "Tell your agent “Add \(name) to the bottom right of my site and make it wave when clicked.” Approve the project here to let your agent finish setup.") :
                    PawL10n.tr("在「AI 互联」连接助手后，直接说「把 \(name) 接入我的网站」。也可以在这里选择网页或项目目录。",
                        "Connect an agent in AI Hub, then ask “Add \(name) to my website.” You can also choose a page or project folder here."))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button { links.chooseProject(member) } label: {
                        Label(PawL10n.tr("连接网页或目录…", "Connect page or folder…"), systemImage: "folder")
                    }.buttonStyle(PawPrimaryButtonStyle())
                    Button { links.choosePages(member) } label: {
                        Label(PawL10n.tr("创建公网链接…", "Create public link…"), systemImage: "globe")
                    }.buttonStyle(PawSoftButtonStyle())
                    if links.reviewing { ProgressView().controlSize(.small) }
                }.disabled(links.reviewing)
                Text(PawL10n.tr("名字、日常穿搭和动作会自动更新。本地目录随项目部署，公网链接由 GitHub Pages 托管。",
                    "Name, everyday outfit and actions sync automatically. Deploy local files with your project. Public links use GitHub Pages."))
                    .foregroundStyle(PawTheme.muted)
                if let notice = links.notice {
                    Text(notice).textSelection(.enabled)
                }
                ForEach(links.records.filter { $0.memberID == member.id }) { link in
                    Divider()
                    row(link)
                }
                ForEach(links.records.filter { links.missing($0) }) { link in
                    Divider()
                    Text(PawL10n.tr("\(links.displayName(link)) · 档案已移走，连接暂停。",
                                    "\(links.displayName(link)) · Profile removed. Sync paused.")).fontWeight(.medium)
                    row(link)
                }
            }
            .font(.system(size: 13)).foregroundStyle(PawTheme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .confirmationDialog(disconnectTitle, isPresented: Binding(
            get: { closing != nil }, set: { if !$0 { closing = nil } }
        ), titleVisibility: .visible, presenting: closing) { link in
            Button(PawL10n.tr("断开并停止展示", "Disconnect and hide"), role: .destructive) { links.withdraw(link) }
            Button(PawL10n.tr("仅停止同步，保留当前版本", "Stop syncing, keep this version")) { links.forget(link) }
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
        } message: { link in
            let note = link.isPublic ?
                PawL10n.tr("爪爪会提交空白版本，确认网页停止展示后移除连接。GitHub 仓库、历史版本和已有副本仍会保留。",
                            "Pawside submits a blank version and checks the site before removing the link. The repository, Git history and existing copies remain.") :
                PawL10n.tr("停止展示会清空连接目录中的宠物内容。已发布的网站需重新部署，网页中的引用会保留。",
                            "Hiding clears the generated pet files. The page keeps its reference. Redeploy your site to update it.")
            Text(verbatim: link.destinationLabel + "\n\n" + note)
        }
    }

    private var disconnectTitle: String {
        guard let closing else { return "" }
        let pet = links.displayName(closing)
        return PawL10n.tr("断开「\(pet)」的连接？", "Disconnect \(pet)?")
    }

    private func title(_ link: PawLinkRecord) -> String {
        switch link.destination {
        case .pages(let account): return "GitHub Pages · \(account)"
        case .project(let path):
            let folder = URL(fileURLWithPath: path)
            let project = folder.deletingLastPathComponent().lastPathComponent
            if ["public", "static", "assets", "dist", "www"].contains(folder.lastPathComponent.lowercased()) {
                return "\(project) / \(folder.lastPathComponent)"
            }
            return folder.lastPathComponent
        }
    }

    @ViewBuilder private func row(_ link: PawLinkRecord) -> some View {
        let busy = links.working.contains(link.id)
        let issue = links.issues[link.id]
        let deployed = link.pagesCommit != nil && link.deployedCommit == link.pagesCommit
        HStack {
            Label(title(link), systemImage: link.isPublic ? "globe" : "folder")
                .fontWeight(.semibold).lineLimit(1)
            Spacer()
            if link.withdrawal != nil {
                if issue == nil {
                    ProgressView().controlSize(.small)
                    Text(PawL10n.tr("正在停止展示…", "Hiding…"))
                } else {
                    Text(PawL10n.tr("停止展示待确认", "Hiding unconfirmed")).foregroundStyle(PawTheme.danger)
                }
            } else if busy {
                ProgressView().controlSize(.small)
                Text(PawL10n.tr("正在同步…", "Syncing…"))
            } else if link.paused {
                Text(PawL10n.tr("已暂停", "Paused"))
            } else if issue != nil {
                Text(PawL10n.tr("需要处理", "Needs attention")).foregroundStyle(PawTheme.danger)
            } else if links.waiting.contains(link.id) {
                Text(PawL10n.tr("等待部署", "Queued for deployment"))
            } else if let updated = link.updated {
                Text(link.isPublic ? (deployed ? PawL10n.tr("已部署", "Deployed") : PawL10n.tr("已提交", "Submitted")) :
                    PawL10n.tr("已同步", "Synced"))
                Text(updated.formatted(.dateTime.hour().minute())).monospacedDigit()
                    .help(updated.formatted(date: .abbreviated, time: .standard))
            }
        }
        if let path = link.folder?.deletingLastPathComponent().path ?? link.pagesURL ?? link.deploymentURL?.absoluteString {
            Text(verbatim: path).font(.system(size: 12, design: .monospaced)).lineLimit(1)
                .truncationMode(.middle).textSelection(.enabled).foregroundStyle(PawTheme.muted)
                .help(link.folder?.path ?? path)
        }
        if let issue { Text(issue).foregroundStyle(PawTheme.danger).textSelection(.enabled) }
        if link.isPublic && link.updated != nil && !deployed && !link.paused && issue == nil {
            Text(PawL10n.tr("Pages 部署通常需要几分钟。", "Allow a few minutes for Pages to deploy.")).foregroundStyle(PawTheme.muted)
        }
        if link.withdrawal != nil {
            HStack {
                if let url = link.deploymentURL {
                    Link(PawL10n.tr("查看部署记录", "View deployments"), destination: url)
                }
                Spacer()
                if issue != nil {
                    Button(PawL10n.tr("重试停止展示", "Retry hiding")) { links.withdraw(link) }
                        .buttonStyle(PawSoftButtonStyle(compact: true)).disabled(busy)
                }
            }
        } else {
            connectionActions(link, busy: busy, issue: issue)
        }
    }

    private func connectionActions(_ link: PawLinkRecord, busy: Bool, issue: String?) -> some View {
        HStack {
            if link.updated != nil, let script = link.script, let url = link.webView {
                if let folder = link.folder {
                    Button(PawL10n.tr("预览", "Preview")) { NSWorkspace.shared.open(folder.appendingPathComponent("pet.html")) }
                } else if let address = link.pagesURL {
                    Button(PawL10n.tr("复制链接", "Copy URL")) { copy(address, id: link.id) }
                }
                Button(PawL10n.tr("复制代码", "Copy embed")) { copy(script, id: link.id) }
                Button(PawL10n.tr("复制 WebView 地址", "Copy WebView URL")) { copy(url, id: link.id) }
                if copied == link.id { Image(systemName: "checkmark").foregroundStyle(PawTheme.accent) }
            }
            Spacer()
            if link.paused && !links.missing(link) {
                Button(PawL10n.tr("恢复同步", "Resume")) { links.retry(link) }
            } else if !link.paused {
                Button(issue == nil ? PawL10n.tr("立即同步", "Sync now") : PawL10n.tr("重试", "Retry")) { links.retry(link) }
            }
            Menu {
                if let folder = link.folder {
                    Button(PawL10n.tr("在访达中显示", "Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                }
                if !link.paused { Button(PawL10n.tr("暂停同步", "Pause sync")) { links.pause(link) } }
                Button(PawL10n.tr("断开连接…", "Disconnect…"), role: .destructive) { closing = link }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel(PawL10n.tr("连接选项", "Connection options"))
        }.buttonStyle(PawSoftButtonStyle(compact: true)).disabled(busy)
    }

    private func copy(_ text: String, id: String) {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(text, forType: .string) ? id : nil
    }
}
