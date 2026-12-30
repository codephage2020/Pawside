import AppKit
import CryptoKit

struct PetMakerJob: Codable, Sendable {
    static let outputNames = ["companion.png", "motion.png", "hunt.png", "flow.png"]
    static var titles: [String] {
        PawL10n.isEnglish ? ["Everyday", "Run & stretch", "Play & pounce", "Turn & rest"] : ["日常陪伴", "跑跳伸展", "互动扑抓", "转身休息"]
    }
    static var root: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let base = PetRecord.testing ? PetRecord.library : documents ?? PetRecord.library
        return base.appendingPathComponent("爪爪创作任务", isDirectory: true)
    }
    static var current: URL { PetMakerSecret.directory.appendingPathComponent("current-pet.json") }

    let record: PetRecord
    let photoCount: Int
    let agent: String?
    // Save the destination and preview choice with the job, never its key.
    var apiSettings: PetImageEndpoint?
    var previewFirst: Bool?
    struct Redraw: Codable, Sendable {
        let index: Int
        let installed: Bool
        let id: UUID
        var filename: String { "redraw-\(id.uuidString).png" }
    }
    var redraw: Redraw?
    var folder: URL { Self.root.appendingPathComponent(record.id, isDirectory: true) }
    var isAgent: Bool { agent != nil }
    var output: URL { folder.appendingPathComponent("output", isDirectory: true) }
    var references: [String] { (1...photoCount).map { String(format: "reference/%02d.jpg", $0) } }
    var templates: [String] {
        Self.outputNames.enumerated().map { String(format: "templates/%02d-%@", $0.offset + 1, $0.element) }
    }
    var prompts: [String] { Self.outputNames.indices.map { PetPrompt.prompt(dog: record.dog, index: $0) } }
    var instructions: String {
        let guides = templates, text = prompts
        return Self.outputNames.indices.map { index in
            "## \(Self.titles[index])\n\n\(guides[index]) → output/\(Self.outputNames[index])\n\n\(text[index])"
        }.joined(separator: "\n\n")
    }

    static func load() -> Self? {
        guard let data = try? PetRecord.readFile(current, limit: 8192),
              let job = try? JSONDecoder().decode(Self.self, from: data),
              UUID(uuidString: job.record.id) != nil, PetRecord.validName(job.record.name),
              PhotoSource.photoCount.contains(job.photoCount),
              job.redraw.map({ outputNames.indices.contains($0.index) }) ?? true else { return nil }
        return job
    }

    func remember() throws {
        try Self.ensure(PetMakerSecret.directory)
        try JSONEncoder().encode(self).write(to: Self.current, options: .atomic)
    }

    func forget() throws {
        if Self.load()?.record.id == record.id { try FileManager.default.removeItem(at: Self.current) }
        try? FileManager.default.removeItem(at: taskFile)
    }

    func stopAgent() throws {
        guard isAgent, FileManager.default.fileExists(atPath: folder.path) else { return }
        try Self.checkDirectory(folder)
        try Data().write(to: folder.appendingPathComponent(".paw-cancel"), options: .atomic)
    }

    static func checkDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard values.isDirectory == true, values.isSymbolicLink == false else { throw PetFailure(PawL10n.tr("请检查任务目录。", "Check the workspace folder.")) }
    }

    static func ensure(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try checkDirectory(url)
    }

    private struct Pending: Codable {
        let index: Int
        let endpoint: String
        let task: String
    }
    private var taskFile: URL { PetMakerSecret.directory.appendingPathComponent(record.id + ".json") }
    var hasPendingTask: Bool { FileManager.default.fileExists(atPath: taskFile.path) }

    private func pendingTask() throws -> Pending? {
        guard hasPendingTask else { return nil }
        return try JSONDecoder().decode(Pending.self, from: PetRecord.readFile(taskFile, limit: 4096))
    }

    @discardableResult
    func checkTaskEndpoint(_ endpoint: String) throws -> Int? {
        guard let pending = try pendingTask() else { return nil }
        guard pending.endpoint == endpoint, Self.outputNames.indices.contains(pending.index) else {
            throw PetFailure(PawL10n.tr("原接口还有待取回的作品。请用原接口继续，换服务商请取消后新建任务。",
                                        "A request is pending at the previous endpoint. Resume there, or cancel this project before switching services."))
        }
        return pending.index
    }

    func checkRedrawEndpoint(_ endpoint: String) throws {
        if let pending = try checkTaskEndpoint(endpoint), redraw?.index != pending {
            throw PetFailure(PawL10n.tr("请先继续取回上次提交的动作。", "Resume the outstanding group first."))
        }
    }

    func taskID(index: Int, endpoint: String) throws -> String? {
        guard let pending = try pendingTask(), pending.index == index, pending.endpoint == endpoint else { return nil }
        return pending.task
    }

    func saveTask(_ task: String?, index: Int, endpoint: String) throws {
        try Task.checkCancellation()
        if let task {
            let pending = Pending(index: index, endpoint: endpoint, task: task)
            try JSONEncoder().encode(pending).write(to: taskFile, options: .atomic)
        } else { try clearTask() }
    }

    func clearTask() throws {
        if hasPendingTask { try FileManager.default.removeItem(at: taskFile) }
    }
}

struct OpenPetMaker: Sendable {
    let job: PetMakerJob
    let portraits: URL

    init(job: PetMakerJob, portraits: URL? = nil) {
        self.job = job
        self.portraits = portraits ?? (Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Portraits")
    }

    private func guide(_ index: Int) throws -> Data {
        let name = (job.record.dog ? "bai" : "liu") + Atlas.suffixes[index] + ".png"
        return try PetRecord.readFile(portraits.appendingPathComponent(name))
    }

    func prepare(photos: [Data]) async throws {
        guard UUID(uuidString: job.record.id) != nil, PetRecord.validName(job.record.name),
              PhotoSource.photoCount.contains(photos.count), job.photoCount == photos.count else {
            throw PetFailure(PawL10n.tr("请填写名字。\(PhotoSource.selectionHint)", "Enter a name. \(PhotoSource.selectionHint)"))
        }
        try Task.checkCancellation()
        try PetMakerJob.ensure(PetMakerJob.root)
        try FileManager.default.createDirectory(at: job.folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var ready = false
        defer { if !ready { try? FileManager.default.removeItem(at: job.folder) } }
        for name in ["reference", "templates", "output"] { try PetMakerJob.ensure(job.folder.appendingPathComponent(name)) }
        func write(_ data: Data, _ path: String) throws {
            try Task.checkCancellation()
            try data.write(to: job.folder.appendingPathComponent(path), options: .atomic)
        }
        for (photo, path) in zip(photos, job.references) { try write(photo, path) }
        for (index, path) in job.templates.enumerated() { try write(guide(index), path) }
        let brief: [String: Any] = [
            "pet": job.record.dog ? "dog" : "cat", "references": job.references, "templates": job.templates,
            "outputs": PetMakerJob.outputNames.map { "output/" + $0 }, "prompts": job.prompts,
            "specifications": ["Transparent PNG", "4 columns, 3 rows", "12 distinct full-body poses per atlas"]
        ]
        try write(JSONSerialization.data(withJSONObject: brief, options: [.prettyPrinted, .sortedKeys]), "brief.json")
        let readme = """
        # 爪爪桌宠动画

        以 reference/ 中同一只宠物的照片为外观依据，按 prompt.md 逐组生成。每组的第一张输入是对应的姿态模板，之后依次附上全部照片。
        向 output/ 写入 companion.png、motion.png、hunt.png 和 flow.png。每张透明 PNG 包含四列三行、12 个不同的完整全身姿态，各格之间留透明空隙。保留照片中宠物的脸、体型、毛色、花纹、爪子、尾巴和耳朵。
        """
        try write(Data(readme.utf8), "README.md")
        try write(Data(job.instructions.utf8), "prompt.md")
        ready = true
    }

    func loadPhotos() async throws -> [Data] {
        try PetMakerJob.checkDirectory(job.folder)
        try PetMakerJob.checkDirectory(job.folder.appendingPathComponent("reference"))
        return try job.references.map { path in
            let data = try PetRecord.readFile(job.folder.appendingPathComponent(path), limit: 3 * 1024 * 1024)
            guard data.starts(with: [0xff, 0xd8]) else { throw PetFailure(PawL10n.tr("参考照片损坏，请重新选择。", "The reference is damaged. Choose a different photo.")) }
            return data
        }
    }

    private func fingerprint(_ frames: [CGImage]) throws -> SHA256.Digest {
        var digest = SHA256()
        for frame in frames {
            guard let pixels = frame.dataProvider?.data as Data? else { throw PetFailure(PawL10n.tr("无法读取动作图。", "Could not read the artwork.")) }
            digest.update(data: pixels)
        }
        return digest.finalize()
    }

    private func templateFingerprints() throws -> Set<SHA256.Digest> {
        var seen = Set<SHA256.Digest>()
        for name in ["bai", "liu", "fan"] {
            for suffix in Atlas.suffixes {
                try Task.checkCancellation()
                let url = portraits.appendingPathComponent(name + suffix + ".png")
                seen.insert(try fingerprint(Atlas.decode(PetRecord.readFile(url))))
            }
        }
        return seen
    }

    private func validate(_ data: Data, seen: inout Set<SHA256.Digest>) throws -> [CGImage] {
        let frames = try Atlas.validatedFrames(data)
        let digest = try fingerprint(frames)
        guard seen.insert(digest).inserted else {
            throw PetFailure(PawL10n.tr("动作图与模板或已有动作重复，请按参考照片重新生成。", "This group repeats a template or existing poses. Generate it again using the reference photos."))
        }
        return frames
    }

    struct Candidate: Sendable {
        let frames: [CGImage]
        let data: Data
        let original: Data
    }

    private var changed: PetFailure {
        PetFailure(PawL10n.tr("原动作文件已变化，请检查工作区。", "The original artwork changed. Check the project folder."))
    }

    // A redraw owns the job's single polling ticket. Restoring with no API is
    // strictly local, including when all four original groups are installed.
    func candidate(api: PetMakerAPI?, groups: [Int: [CGImage]]) async throws -> Candidate? {
        guard let edit = job.redraw, groups[edit.index] != nil else { throw changed }
        try PetMakerJob.checkDirectory(job.folder)
        try PetMakerJob.checkDirectory(job.output)
        let draft = job.folder.appendingPathComponent(edit.filename)
        let saved = FileManager.default.fileExists(atPath: draft.path)
        guard saved || api != nil else { return nil }
        var seen = try templateFingerprints()
        var original = Data()
        for index in PetMakerJob.outputNames.indices {
            try Task.checkCancellation()
            let target = job.output.appendingPathComponent(PetMakerJob.outputNames[index])
            guard let current = groups[index] else {
                if edit.installed { throw changed }
                continue
            }
            let data = try PetRecord.readFile(target)
            let frames = try validate(data, seen: &seen)
            guard try fingerprint(frames) == fingerprint(current) else { throw changed }
            if index == edit.index { original = data }
        }
        if edit.installed {
            let file = try job.record.checkedFolder().appendingPathComponent("pet" + Atlas.suffixes[edit.index] + ".png")
            guard try PetRecord.readFile(file) == original else { throw changed }
        }
        let data: Data
        if saved {
            data = try PetRecord.readFile(draft)
        } else if let api, !job.isAgent {
            let endpoint = api.settings.endpoint
            if let other = try job.checkTaskEndpoint(endpoint), other != edit.index { throw changed }
            let task = try job.taskID(index: edit.index, endpoint: endpoint)
            let photos = try await loadPhotos()
            try Task.checkCancellation()
            data = try await api.generate(guide: guide(edit.index), references: photos, prompt: job.prompts[edit.index],
                                          existingTask: task) { id in
                try job.saveTask(id, index: edit.index, endpoint: endpoint)
            }
        } else { return nil }
        try Task.checkCancellation()
        let frames: [CGImage]
        do { frames = try validate(data, seen: &seen) }
        catch {
            if !saved && !job.isAgent { try job.clearTask() }
            throw error
        }
        if !saved {
            try PetMakerJob.checkDirectory(job.folder)
            try data.write(to: draft, options: .atomic)
        }
        if !job.isAgent { try job.clearTask() }
        return Candidate(frames: frames, data: data, original: original)
    }

    func finishRedraw(_ reviewed: Candidate?, accept: Bool) throws -> PetMakerJob {
        guard let edit = job.redraw, !accept || reviewed != nil else { throw changed }
        let candidate = accept ? reviewed : nil
        var next = job
        next.redraw = nil
        let target = job.output.appendingPathComponent(PetMakerJob.outputNames[edit.index])
        var installed: URL?
        if let candidate {
            try PetMakerJob.checkDirectory(job.folder)
            try PetMakerJob.checkDirectory(job.output)
            guard try PetRecord.readFile(target) == candidate.original else { throw changed }
            if edit.installed {
                let file = try job.record.checkedFolder().appendingPathComponent("pet" + Atlas.suffixes[edit.index] + ".png")
                guard try PetRecord.readFile(file) == candidate.original else { throw changed }
                installed = file
            }
            try candidate.data.write(to: target, options: .atomic)
        }
        var installedChanged = false
        do {
            if let candidate, let installed {
                try candidate.data.write(to: installed, options: .atomic)
                installedChanged = true
            }
            if edit.installed { try next.forget() }
            else {
                try job.clearTask()
                try next.remember()
            }
        } catch {
            if let candidate {
                try candidate.original.write(to: target, options: .atomic)
                if installedChanged, let installed { try candidate.original.write(to: installed, options: .atomic) }
            }
            throw error
        }
        let draft = job.folder.appendingPathComponent(edit.filename)
        if let reviewed, (try? PetMakerJob.checkDirectory(job.folder)) != nil,
           (try? PetRecord.readFile(draft)) == reviewed.data {
            try? FileManager.default.removeItem(at: draft)
        }
        return next
    }

    enum Update: Sendable {
        case drawing(Int)
        case ready(Int, [CGImage])
        case invalid(Int, String)
    }

    func render(api: PetMakerAPI?, previewOnly: Bool = false, preserving completed: Set<Int> = [],
                progress: @MainActor @Sendable (Update) -> Void) async throws -> Bool {
        try PetMakerJob.checkDirectory(job.folder)
        let pendingIndex = try api.flatMap { try job.checkTaskEndpoint($0.settings.endpoint) }
        let references = api == nil ? [] : try await loadPhotos()
        let indices = PetMakerJob.outputNames.indices
        // Verify every group shown as complete before making any paid request.
        var order = indices.filter { completed.contains($0) }
        // An interrupted async job owns the single saved polling ticket.
        // Collect it before a replacement submission could overwrite it.
        if let pendingIndex, !completed.contains(pendingIndex) { order.append(pendingIndex) }
        order += indices.filter { !completed.contains($0) && $0 != pendingIndex }
        var seen = try templateFingerprints()
        var sheets = [Int: Data]()
        var inspected = [Int: Date]()

        repeat {
            try Task.checkCancellation()
            try PetMakerJob.checkDirectory(job.output)
            for index in order where sheets[index] == nil {
                try Task.checkCancellation()
                let target = job.output.appendingPathComponent(PetMakerJob.outputNames[index])
                if let date = try? target.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   inspected[index] != date {
                    inspected[index] = date
                    do {
                        let data = try PetRecord.readFile(target)
                        let frames = try validate(data, seen: &seen)
                        sheets[index] = data
                        await progress(.ready(index, frames))
                        continue
                    } catch {
                        await progress(.invalid(index, error.localizedDescription))
                    }
                }
                guard let api, !job.isAgent, job.redraw == nil else { continue }
                if completed.contains(index) {
                    let note = PawL10n.tr("已完成的动作文件丢失或损坏。请还原文件，或再次点击继续以重新生成，可能产生费用。",
                                          "A completed group is missing or damaged. Restore the file or resume again to regenerate it. Charges may apply.")
                    await progress(.invalid(index, PawL10n.tr("请检查文件", "Check file")))
                    throw PetFailure(note)
                }
                if previewOnly && index > 0 && index != pendingIndex { continue }
                await progress(.drawing(index))
                let endpoint = api.settings.endpoint
                let pending = try job.taskID(index: index, endpoint: endpoint)
                let data = try await api.generate(guide: guide(index), references: references, prompt: job.prompts[index],
                                                  existingTask: pending) { task in
                    try job.saveTask(task, index: index, endpoint: endpoint)
                }
                try Task.checkCancellation()
                let frames: [CGImage]
                do { frames = try validate(data, seen: &seen) }
                catch {
                    try job.saveTask(nil, index: index, endpoint: endpoint)
                    throw error
                }
                try Task.checkCancellation()
                try PetMakerJob.checkDirectory(job.output)
                try data.write(to: target, options: .atomic)
                try job.saveTask(nil, index: index, endpoint: endpoint)
                sheets[index] = data
                await progress(.ready(index, frames))
            }
            // A restored redraw only reads the original groups. The user decides
            // whether the separate candidate should replace one of them.
            if job.redraw != nil { return false }
            if sheets.count == indices.count {
                try job.record.install(indices.compactMap { sheets[$0] })
                return true
            }
            guard job.isAgent else { return false }
            try await Task.sleep(for: .seconds(1))
        } while true
    }
}

extension PetRecord {
    // Publish all files in one move. A cancelled or failed import never
    // exposes a partial pet to the gallery or the active roster.
    func install(_ images: [Data]) throws {
        try Task.checkCancellation()
        guard UUID(uuidString: id) != nil, Self.validName(name), images.count == Atlas.suffixes.count
        else { throw PetFailure(PawL10n.tr("请检查名字和动作图。", "Check the pet name and artwork.")) }
        let manager = FileManager.default
        try PetMakerJob.ensure(Self.root)
        let stage = Self.root.appendingPathComponent(".install-" + UUID().uuidString, isDirectory: true)
        try PetMakerJob.ensure(stage)
        defer { try? manager.removeItem(at: stage) }
        for (suffix, image) in zip(Atlas.suffixes, images) {
            try image.write(to: stage.appendingPathComponent("pet" + suffix + ".png"))
        }
        try JSONEncoder().encode(self).write(to: stage.appendingPathComponent("pet.json"))
        try Task.checkCancellation()
        try manager.moveItem(at: stage, to: folder)
    }
}
