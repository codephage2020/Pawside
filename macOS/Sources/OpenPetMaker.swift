import AppKit
import CryptoKit

struct PetMakerJob: Codable, Sendable {
    static let outputNames = ["companion.png", "motion.png", "hunt.png", "flow.png"]
    static let titles = ["日常陪伴", "跑跳伸展", "互动扑抓", "转身休息"]
    static var root: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        let base = PetRecord.testing ? PetRecord.library : documents ?? PetRecord.library
        return base.appendingPathComponent("爪爪创作任务", isDirectory: true)
    }
    static var current: URL { PetMakerSecret.directory.appendingPathComponent("current-pet.json") }

    let record: PetRecord
    let photoCount: Int
    let agent: String?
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
              PhotoSource.photoCount.contains(job.photoCount) else { return nil }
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
        guard values.isDirectory == true, values.isSymbolicLink == false else { throw PetFailure("请检查任务目录。") }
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

    func taskID(index: Int, endpoint: String) throws -> String? {
        guard FileManager.default.fileExists(atPath: taskFile.path) else { return nil }
        let pending = try JSONDecoder().decode(Pending.self, from: PetRecord.readFile(taskFile, limit: 4096))
        guard pending.index == index, pending.endpoint == endpoint else { return nil }
        return pending.task
    }

    func saveTask(_ task: String?, index: Int, endpoint: String) throws {
        try Task.checkCancellation()
        if let task {
            let pending = Pending(index: index, endpoint: endpoint, task: task)
            try JSONEncoder().encode(pending).write(to: taskFile, options: .atomic)
        } else if FileManager.default.fileExists(atPath: taskFile.path) {
            try FileManager.default.removeItem(at: taskFile)
        }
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
            throw PetFailure("请填写名字。\(PhotoSource.selectionHint)")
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
            guard data.starts(with: [0xff, 0xd8]) else { throw PetFailure("参考照片损坏，请重新选择。") }
            return data
        }
    }

    private func fingerprint(_ frames: [CGImage]) throws -> SHA256.Digest {
        var digest = SHA256()
        for frame in frames {
            guard let pixels = frame.dataProvider?.data as Data? else { throw PetFailure("无法读取动作图。") }
            digest.update(data: pixels)
        }
        return digest.finalize()
    }

    private func install(_ sheets: [Data]) throws {
        try Task.checkCancellation()
        let manager = FileManager.default
        try PetMakerJob.ensure(PetRecord.root)
        let stage = PetRecord.root.appendingPathComponent(".install-" + UUID().uuidString, isDirectory: true)
        try PetMakerJob.ensure(stage)
        defer { try? manager.removeItem(at: stage) }
        for (suffix, sheet) in zip(Atlas.suffixes, sheets) {
            try sheet.write(to: stage.appendingPathComponent("pet" + suffix + ".png"))
        }
        try JSONEncoder().encode(job.record).write(to: stage.appendingPathComponent("pet.json"))
        try Task.checkCancellation()
        try manager.moveItem(at: stage, to: job.record.folder)
    }

    enum Update: Sendable {
        case drawing(Int)
        case ready(Int, [CGImage])
        case invalid(Int, String)
    }

    func render(api: PetMakerAPI?, progress: @MainActor @Sendable (Update) -> Void) async throws -> Bool {
        try PetMakerJob.checkDirectory(job.folder)
        let references = api == nil ? [] : try await loadPhotos()
        let indices = PetMakerJob.outputNames.indices
        var seen = Set<SHA256.Digest>()
        for name in ["bai", "liu", "fan"] {
            for suffix in Atlas.suffixes {
                try Task.checkCancellation()
                let url = portraits.appendingPathComponent(name + suffix + ".png")
                seen.insert(try fingerprint(Atlas.decode(PetRecord.readFile(url))))
            }
        }
        var sheets = [Int: Data]()
        var inspected = [Int: Date]()
        func validate(_ data: Data) throws -> [CGImage] {
            let frames = try Atlas.validatedFrames(data)
            let digest = try fingerprint(frames)
            guard seen.insert(digest).inserted else {
                throw PetFailure("动作图与模板或已有动作重复，请按参考照片重新生成。")
            }
            return frames
        }

        repeat {
            try Task.checkCancellation()
            try PetMakerJob.checkDirectory(job.output)
            for index in indices where sheets[index] == nil {
                try Task.checkCancellation()
                let target = job.output.appendingPathComponent(PetMakerJob.outputNames[index])
                if let date = try? target.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                   inspected[index] != date {
                    inspected[index] = date
                    do {
                        let data = try PetRecord.readFile(target)
                        let frames = try validate(data)
                        sheets[index] = data
                        await progress(.ready(index, frames))
                        continue
                    } catch {
                        await progress(.invalid(index, error.localizedDescription))
                    }
                }
                guard let api, !job.isAgent else { continue }
                await progress(.drawing(index))
                let endpoint = api.settings.endpoint
                let pending = try job.taskID(index: index, endpoint: endpoint)
                let data = try await api.generate(guide: guide(index), references: references, prompt: job.prompts[index],
                                                  existingTask: pending) { task in
                    try job.saveTask(task, index: index, endpoint: endpoint)
                }
                try Task.checkCancellation()
                let frames: [CGImage]
                do { frames = try validate(data) }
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
            if sheets.count == indices.count {
                try install(indices.compactMap { sheets[$0] })
                return true
            }
            guard job.isAgent else { return false }
            try await Task.sleep(for: .seconds(1))
        } while true
    }
}
