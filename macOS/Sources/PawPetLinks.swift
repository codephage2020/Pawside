import AppKit
import Combine
import SwiftUI

/// One stable destination per pet and project. A connection is bound to a profile, never a seat.
@MainActor final class PawPetLinks: ObservableObject {
    private static let storageKey = "paw.links.v1"
    @Published private(set) var records: [PawLinkRecord] = []
    @Published private(set) var working = Set<String>()
    @Published private(set) var waiting = Set<String>()
    @Published private(set) var issues = [String: String]()
    @Published private(set) var reviewing = false
    @Published var notice: String?
    private var scheduled = [String: Task<Void, Never>]()
    private var builds = [String: Task<Void, Never>]()
    private var changedDuringSync = Set<String>()
    private var subscriptions = Set<AnyCancellable>()
    private weak var state: AppState?
    private var panel: NSPanel?
    private let present: @MainActor (PawLinkApproval) -> NSPanel
    private var review: Task<Void, Never>?
    private var activeTicket: String?
    private var receipts = [String: (Date, PawLinkReceipt)]()
    private var nextRequest = Date.distantPast
    private let defaults: UserDefaults
    private let pages: PawPages
    private let buildDelays: [Duration]

    init(defaults: UserDefaults = prefs, pages: PawPages = PawPages(),
         buildDelays: [Duration] = [10, 15, 30, 60, 120, 240].map { .seconds($0) },
         present: @escaping @MainActor (PawLinkApproval) -> NSPanel = { $0.showPanel() }) {
        self.defaults = defaults
        self.pages = pages
        self.buildDelays = buildDelays
        self.present = present
    }

    func start(state: AppState) {
        guard self.state == nil else { return }
        self.state = state
        if let data = defaults.data(forKey: Self.storageKey),
           let saved = try? JSONDecoder().decode([PawLinkRecord].self, from: data) {
            records = saved.filter { PawLinkRecord.validID($0.id) }
            for link in records where link.withdrawal != nil {
                if link.withdrawal == .submitted { checkBuild(link) }
                else { issues[link.id] = Self.unconfirmed }
            }
        }
        state.$wardrobeRevision.dropFirst().sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        state.$customRecords.removeDuplicates().dropFirst().sink { [weak self] current in
            self?.profilesChanged(Set(current.map { RosterMember.custom(id: $0.id).id }))
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: PawActionFrames.changed)
            .receive(on: DispatchQueue.main).sink { [weak self] event in
                self?.refresh(member: event.object as? String)
            }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        refresh()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) { defaults.set(data, forKey: Self.storageKey) }
    }

    func missing(_ link: PawLinkRecord) -> Bool {
        guard let state else { return false }
        return !state.companionMembers.contains { $0.id == link.memberID }
    }

    func displayName(_ link: PawLinkRecord) -> String {
        if let member = state?.companionMembers.first(where: { $0.id == link.memberID }),
           let name = slot(for: member)?.displayName { return name }
        return link.lastName ?? PawL10n.tr("已移除的伙伴", "Removed pet")
    }

    private static var unconfirmed: String {
        PawL10n.tr("尚未确认停止展示，网页可能仍显示宠物。请检查部署并重试。",
                   "The pet may still be visible. Check the deployment and retry hiding it.")
    }

    private func profilesChanged(_ current: Set<String>) {
        for link in records where link.memberID.hasPrefix("custom-") && !link.paused {
            if current.contains(link.memberID) { schedule(link.id, delay: 1.5) }
            else if !working.contains(link.id) { pause(link) }
        }
    }

    private func refresh(member: String? = nil) {
        for record in records where !record.paused && (member == nil || record.memberID == member) {
            if missing(record) { pause(record) }
            else { schedule(record.id, delay: 1.5) }
        }
    }

    private func schedule(_ id: String, delay: Double) {
        scheduled[id]?.cancel()
        scheduled[id] = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self else { return }
            self.scheduled[id] = nil
            await self.sync(id)
        }
    }

    /// A successful git push only means Pages can start building. Match the exact
    /// commit before displaying a deployment as complete, even after a relaunch.
    private func checkBuild(_ link: PawLinkRecord) {
        let id = link.id
        builds.removeValue(forKey: id)?.cancel()
        let withdrawing = link.withdrawal == .submitted
        guard link.pagesCommit != nil, withdrawing || link.pagesCommit != link.deployedCommit else { return }
        builds[id] = Task { [weak self, pages, buildDelays] in
            for delay in buildDelays {
                do { try await Task.sleep(for: delay) } catch { return }
                let status = await Task.detached(priority: .utility) { () -> PawPages.Build? in
                    let result = try? pages.build(link)
                    if withdrawing, result == .built, (try? await pages.withdrawalIsLive(link)) != true {
                        return .pending
                    }
                    return result
                }.value
                guard !Task.isCancelled, let self, var current = self.find(id), current.paused == withdrawing,
                      current.withdrawal == link.withdrawal, current.pagesCommit == link.pagesCommit else { return }
                if status == .built {
                    if withdrawing {
                        let name = self.displayName(current)
                        self.forget(current)
                        self.notice = PawL10n.tr("已确认「\(name)」停止展示。", "Confirmed that \(name) is hidden.")
                        return
                    }
                    current.deployedCommit = link.pagesCommit
                    self.save(current)
                    break
                }
                if status == .failed {
                    if !withdrawing { self.issues[id] = PawLinkError.remote.localizedDescription }
                    break
                }
            }
            if withdrawing { self?.issues[id] = Self.unconfirmed }
            self?.builds[id] = nil
        }
    }

    private func find(_ id: String) -> PawLinkRecord? { records.first { $0.id == id } }

    private func save(_ link: PawLinkRecord) {
        if let i = records.firstIndex(where: { $0.id == link.id }) { records[i] = link }
        else { records.append(link) }
        persist()
    }

    func pause(_ link: PawLinkRecord) {
        guard !working.contains(link.id), var current = find(link.id) else { return }
        current.paused = true
        scheduled.removeValue(forKey: link.id)?.cancel()
        builds.removeValue(forKey: link.id)?.cancel()
        waiting.remove(link.id)
        save(current)
    }

    func retry(_ link: PawLinkRecord) {
        guard !working.contains(link.id), var current = find(link.id) else { return }
        if current.withdrawal != nil { withdraw(current); return }
        current.paused = false
        save(current)
        Task { await sync(link.id, manual: true) }
    }

    /// Failure keeps the record paused so automatic sync cannot republish withdrawn material.
    func withdraw(_ link: PawLinkRecord) {
        let id = link.id
        guard !working.contains(id), var current = find(id) else { return }
        pause(current)
        current.paused = true
        if current.isPublic {
            current.withdrawal = .requested
            save(current)
        }
        issues[id] = nil
        notice = nil
        working.insert(id)
        Task { [current] in
            defer { working.remove(id) }
            do {
                let package = PawLinkPackage.withdrawn(id: id)
                let submission = try await Task.detached(priority: .utility) { [pages] () -> PawPages.Submission? in
                    if current.isPublic {
                        if current.repositoryID != nil { return try pages.publish(package, for: current) }
                        guard current.pagesURL == nil, current.pagesCommit == nil else { throw PawLinkError.changed }
                    } else if let folder = current.folder, FileManager.default.fileExists(atPath: folder.path) {
                        try current.install(package)
                    }
                    return nil
                }.value
                if let submission, !submission.url.isEmpty {
                    var pending = current
                    pending.withdrawal = .submitted
                    pending.pagesCommit = submission.commit
                    pending.pagesURL = submission.url
                    save(pending)
                    checkBuild(pending)
                    return
                }
                forget(current)
            } catch { issues[id] = Self.reason(error) }
        }
    }

    func forget(_ link: PawLinkRecord) {
        scheduled.removeValue(forKey: link.id)?.cancel()
        builds.removeValue(forKey: link.id)?.cancel()
        records.removeAll { $0.id == link.id }
        issues[link.id] = nil
        waiting.remove(link.id)
        persist()
    }

    private static func reason(_ error: Error) -> String {
        if let failure = error as? PawLinkError { return failure.localizedDescription }
        if let failure = error as? PawPortablePet.Failure { return failure.localizedDescription }
        return PawPortablePet.Failure.destination.localizedDescription
    }

    private func sync(_ id: String, manual: Bool = false, ticket: String? = nil, page: PawLinkRecord.PageEdit? = nil) async {
        guard var link = find(id), !link.paused, link.withdrawal == nil else { complete(ticket, .init(status: "cancelled")); return }
        guard !working.contains(id) else {
            changedDuringSync.insert(id)
            complete(ticket, .init(status: "failed", message: PawLinkError.inProgress.localizedDescription))
            return
        }
        scheduled.removeValue(forKey: id)?.cancel()
        working.insert(id)
        waiting.remove(id)
        issues[id] = nil
        defer {
            working.remove(id)
            let changed = changedDuringSync.remove(id) != nil
            if missing(link) { pause(link) }
            else if changed { schedule(id, delay: 1.5) }
        }
        do {
            let (package, renderedName) = try await render(link)
            guard !missing(link) else { throw PawLinkError.unavailable }
            if link.isPublic {
                if link.revision != package.revision || manual {
                    if !manual, let updated = link.updated {
                        let delay = min(370, 370 - Date().timeIntervalSince(updated))
                        if delay > 0 {
                            waiting.insert(id)
                            schedule(id, delay: delay)
                            return
                        }
                    }
                    if link.repositoryID == nil {
                        link.repositoryID = try await Task.detached(priority: .utility) { [pages, link] in
                            try pages.provision(link)
                        }.value
                        save(link)
                    }
                    let submission = try await Task.detached(priority: .utility) { [pages, link] in
                        try pages.publish(package, for: link)
                    }.value
                    link.pagesURL = submission.url
                    link.pagesCommit = submission.commit
                }
            } else {
                try await Task.detached(priority: .utility) { [link] in try link.install(package) }.value
            }
            if link.revision != package.revision || manual {
                link.revision = package.revision
                link.updated = Date()
                link.lastName = renderedName
                save(link)
            } else if link.lastName == nil {
                link.lastName = renderedName
                save(link)
            }
            if link.isPublic { checkBuild(link) }
            if let page {
                try await Task.detached(priority: .userInitiated) { try page.apply() }.value
                notice = PawL10n.tr("已接入 \(page.url.lastPathComponent)，打开网页即可查看。", "Connected to \(page.url.lastPathComponent). Open the page to see your pet.")
            }
            complete(ticket, .init(status: "connected", url: link.base, script: link.script, webView: link.webView,
                message: link.isPublic ? "Submitted to Pages. Verify the URL after deployment before reporting it live." :
                    "Use the project's public base path for this folder. Integrate it in the authorized site or WebView and verify playback."))
        } catch {
            let message = Self.reason(error)
            issues[id] = message
            if let issue = error as? PawLinkError, [.remote, .unavailable, .login].contains(issue) {
                schedule(id, delay: 300)
            }
            complete(ticket, .init(status: "failed", message: message))
        }
    }

    private func slot(for member: RosterMember) -> RosterSlot? {
        guard let state, state.companionMembers.contains(member) else { return nil }
        return RosterSlot(slot: member.builtinPet ?? .bai, member: member,
                          record: member.customID.flatMap { state.record(for: $0) })
    }

    private func resolve(_ selector: String?) -> RosterMember? {
        guard let state, let selector else { return nil }
        let value = selector.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matches = state.companionMembers.filter { member in
            if value == member.id.lowercased() || value == member.customID?.lowercased() ||
                value == slot(for: member)?.displayName.lowercased() { return true }
            switch member.builtinPet {
            case .bai: return value == "bai"
            case .liu: return value == "liu" || value == "66"
            case .fan: return value == "fan"
            default: return false
            }
        }
        return matches.count == 1 ? matches.first : nil
    }

    private func render(_ link: PawLinkRecord) async throws -> (PawLinkPackage, String) {
        guard let state, let member = state.companionMembers.first(where: { $0.id == link.memberID }),
              let slot = slot(for: member) else { throw PawLinkError.unavailable }
        let photo: PhotoPet?
        if let record = slot.record {
            // The foreground gallery owns its preview cache. Background sync must not evict it.
            photo = try await Task.detached(priority: .utility) {
                try PhotoPet(record, sheets: record.sheets())
            }.value
        } else { photo = nil }
        guard let art = PawActionArtwork(member: member, photo: photo) else { throw PawLinkError.unavailable }
        let actions = PawCustomAction.load(member.id, from: defaults)
        guard actions.allSatisfy({ $0.isPlayable(owner: member.id, expanded: art.frames.count == 60) })
        else { throw PawPortablePet.Failure.actions }
        let look = state.wardrobe(for: member)
        let paw = PawCursorStyle(slot).artwork
        return try await Task.detached(priority: .utility) {
            var drawings = [UUID: [CGImage]]()
            for sheet in Set(actions.compactMap(\.sheet)) {
                drawings[sheet] = PawActionFrames.load(sheet, owner: member.id)?.frames
            }
            let frames = try art.frames.enumerated().map { index, image -> CGImage in
                guard !look.isEmpty else { return image }
                let cell = index < 48 ? index : Portraits.firstInbetween + index - 48
                let rect = CGRect(x: 24, y: 24, width: 192, height: 192)
                guard let g = CGContext(data: nil, width: 240, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { throw PawPortablePet.Failure.encode }
                g.interpolationQuality = .high
                g.draw(image, in: rect)
                PawWardrobeRenderer.draw(in: g, spriteRect: rect, maskImage: image, member: member,
                                         cellID: cell, isDog: slot.isDog, wardrobe: look)
                guard let dressed = g.makeImage() else { throw PawPortablePet.Failure.encode }
                return dressed
            }
            let name = slot.displayName
            let json = try PawPortablePet.artworkJSON(name: name, frames: frames, actions: actions,
                                                       drawings: drawings, paw: paw)
            return (try PawLinkPackage.make(id: link.id, artwork: json), name)
        }.value
    }

    // MARK: User-initiated connections

    func chooseProject(_ member: RosterMember) {
        guard let slot = slot(for: member), !reviewing else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = true
        picker.allowedContentTypes = [.html]
        picker.canChooseDirectories = true
        picker.canCreateDirectories = true
        picker.allowsMultipleSelection = false
        picker.message = PawL10n.tr("选择网页，自动插入「\(slot.displayName)」。选项目静态目录时只生成宠物文件。名字、日常穿搭和动作会持续写入这里，随项目一起发布。",
            "Choose an HTML page to insert \(slot.displayName), or a static folder for just the pet files. Name, everyday outfit and animations will sync here and ship with your project.")
        picker.prompt = PawL10n.tr("连接并同步", "Connect & Sync")
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do {
            let directory = try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
            try connectProject(member, at: directory ? url : url.deletingLastPathComponent(), page: directory ? nil : url)
        } catch { notice = Self.reason(error) }
    }

    func connectProject(_ member: RosterMember, at root: URL, page: URL? = nil) throws {
        connect(member, try PawLinkRecord.project(root.path), page: page, ticket: nil)
    }

    func choosePages(_ member: RosterMember) {
        beginReview(member, request: .init(github: true), ticket: nil)
    }

    private func connect(_ member: RosterMember, _ destination: PawLinkRecord.Destination, page: URL?, ticket: String?) {
        guard slot(for: member) != nil else {
            complete(ticket, .init(status: "failed", message: PawLinkError.unavailable.localizedDescription))
            return
        }
        var link = records.first { $0.memberID == member.id && $0.destination == destination }
            ?? PawLinkRecord(memberID: member.id, destination: destination)
        guard link.withdrawal == nil else {
            complete(ticket, .init(status: "failed", message: Self.unconfirmed))
            return
        }
        guard !working.contains(link.id) else {
            complete(ticket, .init(status: "failed", message: PawLinkError.inProgress.localizedDescription))
            return
        }
        let edit: PawLinkRecord.PageEdit?
        do { edit = try page.map { try link.prepareEmbed(in: $0) } }
        catch { notice = Self.reason(error); return }
        link.paused = false
        notice = nil
        save(link)
        if let ticket { complete(ticket, .init(status: "syncing", ticket: ticket)) }
        Task { await sync(link.id, manual: true, ticket: ticket, page: edit) }
    }

    // MARK: Agent requests

    func handle(_ request: PawLinkRequest) -> PawLinkReceipt {
        receipts = receipts.filter { Date().timeIntervalSince($0.value.0) < 900 }
        if let ticket = request.ticket {
            if request.cancel == true, activeTicket == ticket { endReview(.init(status: "cancelled")) }
            return receipts[ticket]?.1 ?? .init(status: "expired")
        }
        guard !reviewing, Date() >= nextRequest else {
            return .init(status: "failed", message: PawLinkError.busy.localizedDescription)
        }
        guard let member = resolve(request.pet) else {
            return .init(status: "failed", message: PawLinkError.unknownPet.localizedDescription)
        }
        nextRequest = Date().addingTimeInterval(3)
        let ticket = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let receipt = PawLinkReceipt(status: "awaitingApproval", ticket: ticket)
        receipts[ticket] = (Date(), receipt)
        beginReview(member, request: request, ticket: ticket)
        return receipt
    }

    func cancelRequests() {
        if activeTicket != nil { endReview(.init(status: "cancelled")) }
        receipts.removeAll()
    }

    private func complete(_ ticket: String?, _ receipt: PawLinkReceipt) {
        if let ticket {
            if receipts[ticket] != nil { receipts[ticket] = (Date(), receipt) }
        } else if let message = receipt.message, receipt.status == "failed" {
            notice = message
        }
    }

    private func endReview(_ receipt: PawLinkReceipt? = nil) {
        if let receipt { complete(activeTicket, receipt) }
        panel?.orderOut(nil)
        panel = nil
        activeTicket = nil
        reviewing = false
        review?.cancel()
        review = nil
    }

    private func beginReview(_ member: RosterMember, request: PawLinkRequest, ticket: String?) {
        guard !reviewing else { return }
        reviewing = true
        activeTicket = ticket
        notice = nil
        review = Task { [weak self, pages] in
            do {
                let destination = try await Task.detached(priority: .userInitiated) {
                    if request.github == true { return PawLinkRecord.Destination.pages(try pages.account()) }
                    return try PawLinkRecord.project(request.project ?? "")
                }.value
                guard !Task.isCancelled, let self else { return }
                guard let slot = self.slot(for: member) else { throw PawLinkError.unavailable }
                let approval = PawLinkApproval(name: slot.displayName,
                    fromAgent: ticket != nil, target: request.target, destination: destination) { [weak self] allow in
                    guard let self, self.activeTicket == ticket, self.panel != nil else { return }
                    guard allow else { self.endReview(.init(status: "cancelled")); return }
                    self.endReview()
                    self.connect(member, destination, page: nil, ticket: ticket)
                }
                let panel = self.present(approval)
                self.panel = panel
                try await Task.sleep(for: .seconds(180))
                if self.panel === panel { self.endReview(.init(status: "expired")) }
            } catch {
                guard !Task.isCancelled else { return }
                self?.endReview(.init(status: "failed", message: Self.reason(error)))
            }
        }
    }
}
