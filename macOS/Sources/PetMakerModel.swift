import AppKit
import SwiftUI
import Vision

@MainActor
final class PetMakerModel: ObservableObject {
    @Published private(set) var photos = [PhotoSource.Photo]()
    @Published var dog: Bool?
    @Published private(set) var job: PetMakerJob?
    @Published private(set) var frames = [Int: [CGImage]]()
    @Published private(set) var candidate: OpenPetMaker.Candidate?
    @Published private(set) var issues = [Int: String]()
    @Published private(set) var drawing: Int?
    @Published private(set) var running = false
    @Published private(set) var installed = false
    @Published private(set) var stopping = false
    @Published var problem: String?
    var onInstalled: ((PetRecord) -> Void)?
    var onReplaced: ((PetRecord) -> Void)?
    private var work: Task<Void, Never>?

    enum Requirement {
        case photos, name, species, consent, key
        var prompt: String {
            switch self {
            case .photos: return PawL10n.tr("请选择照片", "Choose photos")
            case .name: return PawL10n.tr("请填写 1–16 个字的名字", "Enter a name with 1–16 characters")
            case .species: return PawL10n.tr("请确认是猫咪还是狗狗", "Choose Cat or Dog")
            case .consent: return PawL10n.tr("请确认照片使用权", "Confirm permission to use the photos")
            case .key: return PawL10n.tr("使用此接口需填写密钥", "Enter a key to use this API")
            }
        }
    }

    func requirement(name: String, authorized: Bool) -> Requirement? {
        if photos.isEmpty { return .photos }
        if !PetRecord.validName(name.trimmingCharacters(in: .whitespacesAndNewlines)) { return .name }
        if dog == nil { return .species }
        return authorized ? nil : .consent
    }

    private nonisolated static func read(_ urls: [URL]) async throws -> [PhotoSource.Photo] {
        guard PhotoSource.photoCount.contains(urls.count) else { throw PetFailure(PhotoSource.selectionHint) }
        return try urls.map { url in
            try Task.checkCancellation()
            return try PhotoSource.Photo(url)
        }
    }

    nonisolated static func agreedSpecies(_ hints: [Bool?]) -> Bool? {
        let recognized = Set(hints.compactMap { $0 })
        return recognized.count == 1 ? recognized.first : nil
    }

    private nonisolated static func animalHint(_ photos: [PhotoSource.Photo]) async throws -> Bool? {
        var hints = [Bool?]()
        for photo in photos {
            try Task.checkCancellation()
            let request = VNRecognizeAnimalsRequest()
            try? VNImageRequestHandler(cgImage: photo.thumbnail, orientation: .up).perform([request])
            guard let results = request.results, !results.isEmpty else { continue }
            guard results.count == 1 else { return nil }
            guard let label = results[0].labels.first, label.confidence >= 0.7 else { continue }
            if label.identifier == VNAnimalIdentifier.cat.rawValue { hints.append(false) }
            if label.identifier == VNAnimalIdentifier.dog.rawValue { hints.append(true) }
        }
        return agreedSpecies(hints)
    }

    func choose(_ urls: [URL]) {
        guard !urls.isEmpty, job == nil, !running, !stopping else { return }
        problem = nil
        running = true
        work = Task {
            defer { running = false }
            do {
                let selected = try await Self.read(urls)
                // Reordering the same references preserves a manual choice.
                let samePhotos = selected.map(\.jpeg).sorted { $0.lexicographicallyPrecedes($1) } ==
                    photos.map(\.jpeg).sorted { $0.lexicographicallyPrecedes($1) }
                let hint = samePhotos ? dog : try await Self.animalHint(selected)
                try Task.checkCancellation()
                dog = hint
                photos = selected
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func restore() {
        guard let pending = PetMakerJob.load() else { return }
        let profile = PetRecord.list().first { $0.id == pending.record.id }
        if pending.redraw?.installed == true {
            guard profile == pending.record else { try? pending.forget(); return }
            installed = true
        } else if profile != nil {
            try? pending.forget()
            return
        }
        job = pending
        run(pending)
    }

    func start(name: String, dog: Bool?, api: PetMakerAPI? = nil, runtime: PetAgentRuntime? = nil, previewFirst: Bool = false) {
        guard !running, job == nil, !photos.isEmpty else { return }
        guard let dog else {
            problem = PawL10n.tr("请确认是猫咪还是狗狗。", "Choose Cat or Dog first.")
            return
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PetRecord.validName(title) else { problem = PawL10n.tr("请填写 1–16 个字的名字。", "Enter a name with 1–16 characters."); return }
        let record = PetRecord(id: UUID().uuidString.lowercased(), name: title, dog: dog)
        let next = PetMakerJob(record: record, photoCount: photos.count,
                               agent: api == nil ? runtime?.name ?? PawL10n.tr("手动工作区", "Manual workspace") : nil,
                               apiSettings: api?.settings, previewFirst: api != nil && previewFirst)
        run(next, creating: true, api: api, runtime: runtime)
    }

    func resume(api: PetMakerAPI? = nil) {
        guard var job, !running, !installed, !stopping, job.redraw == nil else { return }
        if let api, !job.isAgent {
            do {
                try job.checkTaskEndpoint(api.settings.endpoint)
                job.apiSettings = api.settings
                try job.remember()
            } catch { problem = error.localizedDescription; return }
            self.job = job
        }
        run(job, api: api)
    }

    func redraw(_ index: Int, api: PetMakerAPI? = nil) {
        guard var job, !running, !stopping, candidate == nil, frames[index] != nil,
              job.isAgent == (api == nil), !job.isAgent || installed else { return }
        let checkingAgent = job.isAgent && job.redraw != nil
        do {
            if let edit = job.redraw, edit.index != index { return }
            if let api {
                try job.checkRedrawEndpoint(api.settings.endpoint)
                job.apiSettings = api.settings
            }
            if job.redraw == nil {
                job.redraw = .init(index: index, installed: installed, id: UUID())
            }
            try job.remember()
            self.job = job
        } catch { problem = error.localizedDescription; return }
        problem = nil
        running = true
        drawing = index
        work = Task {
            defer { running = false; drawing = nil }
            do {
                candidate = try await OpenPetMaker(job: job).candidate(api: api, groups: frames)
                if checkingAgent && candidate == nil && !Task.isCancelled {
                    problem = PawL10n.tr("还没找到新图。请让助手按提示词中的文件名保存到工作区，再点「检查新图」。",
                                         "The new image is missing. Ask your agent to save it in the project folder with the filename in the prompt, then check again.")
                }
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func cancelRedraw() async {
        guard job?.redraw != nil, !stopping else { return }
        stopping = true
        work?.cancel()
        await work?.value
        stopping = false
        finishRedraw(accept: false)
    }

    func finishRedraw(accept: Bool) {
        guard let job, let edit = job.redraw, !running, !stopping, !accept || candidate != nil else { return }
        do {
            self.job = try OpenPetMaker(job: job).finishRedraw(candidate, accept: accept)
            if accept, let candidate {
                frames[edit.index] = candidate.frames
                if installed { onReplaced?(job.record) }
            }
            candidate = nil
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func run(_ next: PetMakerJob, creating: Bool = false, api: PetMakerAPI? = nil, runtime: PetAgentRuntime? = nil) {
        running = true
        problem = nil
        issues.removeAll()
        let maker = OpenPetMaker(job: next)
        work = Task {
            defer {
                running = false
                drawing = nil
            }
            do {
                if creating {
                    try await maker.prepare(photos: photos.map(\.jpeg))
                    try Task.checkCancellation()
                    try next.remember()
                    job = next
                    if let runtime {
                        try PetAgentLauncher.launch(runtime, job: next.folder, prompts: next.instructions)
                    } else if next.isAgent {
                        copyPrompt()
                        NSWorkspace.shared.open(next.folder)
                    }
                }
                if photos.isEmpty, let images = try? await maker.loadPhotos() {
                    photos = images.compactMap { try? PhotoSource.Photo(jpeg: $0) }
                }
                try Task.checkCancellation()
                let previewOnly = next.previewFirst == true && frames[0] == nil
                let complete = try await maker.render(api: api, previewOnly: previewOnly, preserving: Set(frames.keys)) { [weak self] update in
                    guard let self, !Task.isCancelled else { return }
                    switch update {
                    case .drawing(let index):
                        drawing = index
                        issues[index] = nil
                    case .invalid(let index, let description):
                        issues[index] = description
                        frames[index] = nil
                    case .ready(let index, let images):
                        frames[index] = images
                        issues[index] = nil
                    }
                }
                if next.redraw != nil {
                    candidate = try await maker.candidate(api: nil, groups: frames)
                } else if complete {
                    installed = true
                    try? next.forget()
                    onInstalled?(next.record)
                }
            } catch {
                if !Task.isCancelled {
                    if error is URLError { problem = PawL10n.tr("网络连接中断。请检查网络，再继续未完成的动作。", "Check your connection and resume the unfinished groups.") }
                    else { problem = error.localizedDescription }
                }
            }
        }
    }

    func copyPrompt() {
        guard let job else { return }
        let message: String
        if let edit = job.redraw {
            message = """
            在爪爪工作区 \(job.folder.path) 仅重画「\(PetMakerJob.titles[edit.index])」这一组。
            以 reference/ 中的照片为外观依据，使用 \(job.templates[edit.index]) 的动作布局。
            将一张透明 PNG 写到工作区根目录的 \(edit.filename)，保留 output/ 全部原文件。
            \(job.prompts[edit.index])
            """
        } else {
            message = PetAgentLauncher.message(job: job.folder, prompts: job.instructions)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message, forType: .string)
    }

    func close() async -> Bool {
        guard !stopping else { return false }
        stopping = true
        defer { stopping = false }
        work?.cancel()
        await work?.value
        do {
            if !installed { try job?.stopAgent() }
            try job?.forget()
        } catch {
            problem = PawL10n.tr("本机处理已停止，请检查工作区和本机目录的写入权限。", "Processing stopped. Check that Pawside can write to the workspace and local folders.")
            return false
        }
        work = nil
        problem = nil
        photos.removeAll()
        dog = nil
        job = nil
        candidate = nil
        frames.removeAll()
        issues.removeAll()
        installed = false
        return true
    }
}

extension AppState {
    func chooseCreatorPhotos() {
        if maker.job != nil { showMaker = true }
        else { openCreator(urls: PawPhotoDrop.choose()) }
    }

    func openCreator(urls: [URL]) {
        guard !urls.isEmpty else { return }
        if maker.job == nil { maker.choose(urls) }
        showMaker = true
    }
}
