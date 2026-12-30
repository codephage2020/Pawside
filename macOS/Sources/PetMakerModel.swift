import AppKit
import SwiftUI
import Vision

@MainActor
final class PetMakerModel: ObservableObject {
    @Published private(set) var photos = [PhotoSource.Photo]()
    @Published var dog = true
    @Published private(set) var job: PetMakerJob?
    @Published private(set) var frames = [Int: [CGImage]]()
    @Published private(set) var issues = [Int: String]()
    @Published private(set) var drawing: Int?
    @Published private(set) var running = false
    @Published private(set) var installed = false
    @Published private(set) var stopping = false
    @Published var problem: String?
    var onInstalled: ((PetRecord) -> Void)?
    private var work: Task<Void, Never>?

    private nonisolated static func read(_ urls: [URL]) async throws -> [PhotoSource.Photo] {
        guard PhotoSource.photoCount.contains(urls.count) else { throw PetFailure(PhotoSource.selectionHint) }
        return try urls.map { url in
            try Task.checkCancellation()
            return try PhotoSource.Photo(url)
        }
    }

    private nonisolated static func animalHint(_ image: CGImage) async -> Bool? {
        let request = VNRecognizeAnimalsRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        guard let results = request.results, results.count == 1,
              let label = results.first?.labels.first, label.confidence >= 0.7 else { return nil }
        if label.identifier == VNAnimalIdentifier.cat.rawValue { return false }
        if label.identifier == VNAnimalIdentifier.dog.rawValue { return true }
        return nil
    }

    func choose(_ urls: [URL]) {
        guard !urls.isEmpty, job == nil, !running, !stopping else { return }
        problem = nil
        running = true
        work = Task {
            defer { running = false }
            do {
                let selected = try await Self.read(urls)
                let hint = await Self.animalHint(selected[0].thumbnail)
                try Task.checkCancellation()
                if let hint { dog = hint }
                photos = selected
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }

    func restore() {
        guard let pending = PetMakerJob.load() else { return }
        if PetRecord.list().contains(where: { $0.id == pending.record.id }) {
            try? pending.forget()
            return
        }
        job = pending
        run(pending)
    }

    func start(name: String, dog: Bool, api: PetMakerAPI? = nil, runtime: PetAgentRuntime? = nil, previewFirst: Bool = false) {
        guard !running, job == nil, !photos.isEmpty else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PetRecord.validName(title) else { problem = PawL10n.tr("请填写 1–16 个字的名字。", "Enter a name with 1–16 characters."); return }
        let record = PetRecord(id: UUID().uuidString.lowercased(), name: title, dog: dog)
        let next = PetMakerJob(record: record, photoCount: photos.count,
                               agent: api == nil ? runtime?.name ?? PawL10n.tr("手动工作区", "Manual workspace") : nil,
                               apiSettings: api?.settings, previewFirst: api != nil && previewFirst)
        run(next, creating: true, api: api, runtime: runtime)
    }

    func resume(api: PetMakerAPI? = nil) {
        guard var job, !running, !installed, !stopping else { return }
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
                if complete {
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
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(PetAgentLauncher.message(job: job.folder, prompts: job.instructions), forType: .string)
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
        dog = true
        job = nil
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
