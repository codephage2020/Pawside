import AppKit
import SwiftUI

/// Connected agents can supply artwork directly. An API request always
/// waits for a local decision before any reference is sent or a key is read.
@MainActor final class PawDrawingInbox {
    struct Target {
        let owner: String
        let displayName: String
        let poses: [CGImage]
    }

    private final class Job {
        let ticket = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
        let pet: String
        let target: Target
        let brief: PawActionBrief
        var receipt: PawDrawingReceipt
        var workspace: PawActionWorkspace?
        var work: Task<Void, Never>?
        var approval: NSPanel?

        init(pet: String, target: Target, brief: PawActionBrief) {
            self.pet = pet
            self.target = target
            self.brief = brief
            receipt = PawDrawingReceipt(status: "awaitingApproval", name: brief.name, ticket: ticket)
        }

        @MainActor func clean() {
            work?.cancel()
            work = nil
            approval?.orderOut(nil)
            approval = nil
            workspace?.remove()
            workspace = nil
        }
    }

    private var active = [String: Job]()
    private var results = [String: (Date, PawDrawingReceipt)]()
    private var nextPrompt = Date.distantPast
    private let lookup: (String) -> Target?
    private let installed: (String, String, String) -> Bool

    init(lookup: @escaping (String) -> Target?, installed: @escaping (String, String, String) -> Bool) {
        self.lookup = lookup
        self.installed = installed
    }

    func reset() {
        for job in active.values { job.clean() }
        active.removeAll()
        results.removeAll()
    }

    func handle(_ request: PawDrawingRequest) -> PawDrawingReceipt {
        results = results.filter { Date().timeIntervalSince($0.value.0) < 300 }
        if let ticket = request.ticket {
            if let job = active[ticket] {
                if request.cancel == true { finish(job, status: "cancelled") }
                return job.receipt
            }
            return results[ticket]?.1 ?? PawDrawingReceipt(status: "expired", message: "创作任务已结束或凭据已过期。")
        }
        guard let pet = request.pet, let prompt = request.prompt, let target = lookup(pet) else {
            return PawDrawingReceipt(status: "failed", message: "请从 paw_get_state 选择一只出场伙伴的准确 ID。")
        }
        guard active.count < 3, !active.values.contains(where: { $0.target.owner == target.owner }) else {
            return PawDrawingReceipt(status: "failed", message: "已有动作正在绘制，请等它完成后再试。")
        }
        do {
            let brief = try PawActionBrief(name: request.name, prompt: prompt,
                                           actions: PawCustomAction.load(target.owner, from: prefs))
            let job = Job(pet: pet, target: target, brief: brief)
            if request.provider == "api" {
                let endpoint = try PetMakerAPI.actionEndpoint.validated()
                guard Date() >= nextPrompt, !active.values.contains(where: { $0.approval != nil }) else {
                    throw PetFailure("请稍后再请求生图确认。")
                }
                nextPrompt = Date().addingTimeInterval(30)
                active[job.ticket] = job
                ask(job, endpoint: endpoint)
            } else {
                let workspace = try PawActionWorkspace(poses: target.poses)
                job.workspace = workspace
                job.receipt = PawDrawingReceipt(status: "drawing", name: brief.name, ticket: job.ticket,
                    reference: workspace.reference.path, output: workspace.output.path, imagePrompt: brief.imagePrompt,
                    message: "用生图工具参考 reference 绘制，写入 output 后会自动收取。请用 paw_action_result 核实保存结果。")
                active[job.ticket] = job
                run(job) { try await workspace.wait(poses: target.poses) }
            }
            return job.receipt
        } catch {
            return PawDrawingReceipt(status: "failed", message: (error as? PetFailure)?.message ?? "无法准备动作工作区。")
        }
    }

    private func run(_ job: Job, generate: @escaping () async throws -> PawActionFrames) {
        job.work = Task { [weak self, weak job] in
            do {
                let sheet = try await generate()
                try Task.checkCancellation()
                guard let self, let job, self.active[job.ticket] === job else { return }
                let owner = job.target.owner
                // A slot can change hands during generation. Keep the stable
                // owner and never install into a different pet occupying it.
                guard self.lookup(job.pet)?.owner == owner ||
                    (owner.hasPrefix("builtin-") || PetRecord.list().contains { "custom-" + $0.id == owner }) else {
                    throw PetFailure("已找不到原来的宠物档案。")
                }
                let latest = PawCustomAction.load(owner, from: prefs)
                let checked = try PawActionBrief(name: job.brief.name, prompt: job.brief.description, actions: latest)
                let action = checked.timeline(sheet)
                try PawActionFrames.save([action] + latest, owner: owner, new: sheet)
                let played = self.installed(job.pet, owner, action.name)
                self.finish(job, status: "saved", played: played)
            } catch {
                guard !Task.isCancelled, let job else { return }
                self?.finish(job, status: "failed", message: (error as? PetFailure)?.message ??
                             "生成或保存动作失败。请检查生图连接与本机可用空间。")
            }
        }
    }

    private func finish(_ job: Job, status: String, message: String? = nil, played: Bool? = nil) {
        guard active.removeValue(forKey: job.ticket) === job else { return }
        job.clean()
        job.receipt = PawDrawingReceipt(status: status, name: job.brief.name, message: message, played: played)
        if results.count >= 32, let oldest = results.min(by: { $0.value.0 < $1.value.0 })?.key {
            results.removeValue(forKey: oldest)
        }
        results[job.ticket] = (Date(), job.receipt)
    }

    private func ask(_ job: Job, endpoint: PetImageEndpoint) {
        let panel = NSPanel(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = PawL10n.tr("爪爪 · 生图确认", "Pawside · Approve artwork")
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        let view = NSHostingView(rootView: PawDrawingApproval(name: job.target.displayName, brief: job.brief,
            endpoint: endpoint, portrait: job.target.poses.first) { [weak self, weak job] allow in
                guard let self, let job, self.active[job.ticket] === job, job.approval != nil else { return }
                guard allow else { self.finish(job, status: "cancelled"); return }
                job.clean()
                job.receipt.status = "generating"
                self.run(job) { [brief = job.brief, poses = job.target.poses] in
                    let api = try PetMakerAPI.forActions(endpoint)
                    return try await brief.generate(api: api, poses: poses)
                }
            })
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panel.center()
        job.approval = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        job.work = Task { [weak self, weak job] in
            do { try await Task.sleep(for: .seconds(180)) } catch { return }
            if let job, job.approval != nil { self?.finish(job, status: "expired", message: "本次生图确认已超时。") }
        }
    }
}

private struct PawDrawingApproval: View {
    let name: String
    let brief: PawActionBrief
    let endpoint: PetImageEndpoint
    let portrait: CGImage?
    let respond: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                if let portrait {
                    Image(decorative: portrait, scale: 1).resizable().scaledToFit().frame(width: 60, height: 60)
                }
                Text(PawL10n.tr("为\(name)画「\(brief.name)」？", "Draw “\(brief.name)” for \(name)?"))
                    .font(.title3.bold()).lineLimit(2)
            }
            ScrollView { Text(verbatim: brief.description).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(height: 84)
            Text(PawL10n.tr("本机助手请求使用你的生图 API。点「生成一次」会将上面的描述和四张宠物原画发往以下服务，可能产生费用。",
                            "Your agent wants to use your image API. Generate once sends this description and four poses to the service below. Charges may apply."))
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "\(endpoint.url?.host ?? "") · \(endpoint.model)").font(.callout.bold())
                .lineLimit(3).textSelection(.enabled)
            HStack {
                Spacer()
                Button(PawL10n.tr("取消", "Cancel")) { respond(false) }.keyboardShortcut(.cancelAction)
                Button(PawL10n.tr("生成一次", "Generate once")) {
                    respond(true)
                }.buttonStyle(.borderedProminent)
            }
        }
        .padding(24).frame(width: 430)
    }
}
