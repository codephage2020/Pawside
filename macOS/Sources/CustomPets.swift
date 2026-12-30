import AppKit
import UniformTypeIdentifiers

struct PetFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Atlas {
    static let suffixes = ["", "-motion", "-hunt", "-flow"]
    static let betweenSuffix = "-between"
    static let allSuffixes = suffixes + [betweenSuffix]
    static func validatedFrames(_ data: Data, strictGutters: Bool = false) throws -> [CGImage] {
        let invalid = PetFailure(PawL10n.tr("每组动作需要一张 4 列 3 行的透明 PNG。", "Each group needs a transparent PNG with four columns and three rows."))
        guard data.count <= 16 * 1024 * 1024, data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
            let frames = try? decode(data, requireGutters: strictGutters), frames.count == 12
        else { throw invalid }
        var pixels = Set<Data>()
        for frame in frames {
            guard let raw = frame.dataProvider?.data as Data?, pixels.insert(raw).inserted else {
                throw PetFailure(PawL10n.tr("每组需要 12 个不同的姿态，请检查重复的格子。", "Each group needs 12 different poses. Check for duplicates."))
            }
        }
        return frames
    }
    static func decode(_ data: Data) throws -> [CGImage] {
        try decode(data, requireGutters: false)
    }
    private static func decode(_ data: Data, requireGutters: Bool) throws -> [CGImage] {
        let invalid = PetFailure(PawL10n.tr("动作图需要透明背景、四列三行、每格一只完整宠物。", "Use a transparent four-by-three grid with one complete pet per cell."))
        guard data.count <= 16 * 1024 * 1024,
            let src = CGImageSourceCreateWithData(data as CFData, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
            let canvasWidth = props[kCGImagePropertyPixelWidth as String] as? Int,
            let canvasHeight = props[kCGImagePropertyPixelHeight as String] as? Int,
            (512...4096).contains(canvasWidth), (384...4096).contains(canvasHeight),
            canvasWidth * canvasHeight <= 10_000_000,
            let image = CGImageSourceCreateImageAtIndex(src, 0, nil)
        else { throw invalid }
        func context(_ width: Int, _ height: Int) throws -> CGContext {
            guard
                let contextBuffer = CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw invalid }
            return contextBuffer
        }
        let source = try context(canvasWidth, canvasHeight)
        source.draw(image, in: CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
        guard let bytes = source.data?.assumingMemoryBound(to: UInt8.self) else { throw invalid }
        var rows = [Int](repeating: 0, count: canvasHeight)
        for index in 0..<(canvasWidth * canvasHeight) {
            let offset = index * 4
            let alpha = Int(bytes[offset + 3])
            if alpha > 128 { rows[index / canvasWidth] += 1 }
            if alpha < 160 {
                let opacity = max(0, (alpha - 52) * 160 / 108)
                for channel in 0..<3 {
                    bytes[offset + channel] = UInt8(Int(bytes[offset + channel]) * opacity / max(1, alpha))
                }
                bytes[offset + 3] = UInt8(opacity)
            }
        }
        guard let cleaned = source.makeImage() else { throw invalid }
        func gutters(_ counts: [Int], _ parts: Int) -> [Int] {
            let step = counts.count / parts
            var cuts = [0]
            for index in 1..<parts {
                let mid = index * step
                func cost(_ columnIndex: Int) -> Int {
                    (counts[columnIndex - 1] + counts[columnIndex] + counts[columnIndex + 1]) * 20 + abs(mid - columnIndex)
                }
                let range = (mid - step / 5)...(mid + step / 5)
                cuts.append(range.min { cost($0) < cost($1) }!)
            }
            return cuts + [counts.count]
        }
        let ys = gutters(rows, 3)
        if requireGutters, ys.dropFirst().dropLast().contains(where: { rows[$0] > canvasWidth / 200 }) {
            throw invalid
        }
        var result = [CGImage]()
        for row in 0..<3 {
            let band = ys[row]..<ys[row + 1]
            var cols = [Int](repeating: 0, count: canvasWidth)
            for rowIndex in band {
                for columnIndex in 0..<canvasWidth where bytes[4 * (rowIndex * canvasWidth + columnIndex) + 3] > 128 {
                    cols[columnIndex] += 1
                }
            }
            let xs = gutters(cols, 4)
            if requireGutters, xs.dropFirst().dropLast().contains(where: { cols[$0] > band.count / 100 }) {
                throw invalid
            }
            for col in 0..<4 {
                let span = xs[col]..<xs[col + 1]
                var left = canvasWidth
                var right = 0
                var top = canvasHeight
                var bottom = 0
                var count = 0
                for rowIndex in band {
                    for columnIndex in span where bytes[4 * (rowIndex * canvasWidth + columnIndex) + 3] > 128 {
                        left = min(left, columnIndex)
                        right = max(right, columnIndex)
                        top = min(top, rowIndex)
                        bottom = max(bottom, rowIndex)
                        count += 1
                    }
                }
                let fill = Double(count) / Double(band.count * span.count)
                guard fill > 0.045, fill < 0.90,
                    let sprite = cleaned.cropping(
                        to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1))
                else { throw invalid }
                let contextBuffer = try context(320, 320)
                let scale = 284.0 / Double(max(sprite.width, sprite.height))
                let width = Double(sprite.width) * scale
                contextBuffer.interpolationQuality = .high
                contextBuffer.draw(
                    sprite, in: CGRect(x: (320 - width) / 2, y: 18, width: width, height: Double(sprite.height) * scale))
                guard let frame = contextBuffer.makeImage() else { throw invalid }
                result.append(frame)
            }
        }
        return result
    }
}

struct PetRecord: Codable, Equatable {
    let id: String, name: String, dog: Bool
    var speciesTitle: String { dog ? PawL10n.tr("狗狗", "Dog") : PawL10n.tr("猫咪", "Cat") }
    var symbol: String { dog ? "dog.fill" : "cat.fill" }
    // The smoke test must never enumerate the owner's voices or other data.
    static let testing = CommandLine.arguments.contains("--check")
    static let library: URL = {
        if testing {
            return FileManager.default.temporaryDirectory.appendingPathComponent(
                "PawCheck-" + UUID().uuidString, isDirectory: true)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
            "爪爪", isDirectory: true)
    }()
    static var root: URL { library.appendingPathComponent("Pets", isDirectory: true) }
    var folder: URL { Self.root.appendingPathComponent(id) }
    var actor: Pet { dog ? .bai : .liu }
    private func sheet(_ suffix: String) throws -> Data {
        guard UUID(uuidString: id) != nil else { throw PetFailure(PawL10n.tr("找不到这只伙伴的动作图。", "Pawside could not find the artwork for this pet.")) }
        return try Self.readFile(folder.appendingPathComponent("pet" + suffix + ".png"))
    }

    static func readFile(_ url: URL, limit: Int = 16 * 1024 * 1024) throws -> Data {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink == false,
            (1...limit).contains(info.fileSize ?? 0)
        else { throw PetFailure(PawL10n.tr("文件类型或大小不符合要求。", "Check the file type and size.")) }
        return try Data(contentsOf: url)
    }

    func sheets() throws -> [Data] {
        var result = try Atlas.suffixes.map(sheet)
        let url = folder.appendingPathComponent("pet" + Atlas.betweenSuffix + ".png")
        if let info = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
            info.isRegularFile == true, info.isSymbolicLink == false,
            (44...16 * 1024 * 1024).contains(info.fileSize ?? 0),
            let extra = try? Data(contentsOf: url, options: .mappedIfSafe)
        {
            result.append(extra)
        }
        return result
    }
    func thumbnail() throws -> CGImage? { try Atlas.decode(sheet("")).first }
    static func validName(_ name: String) -> Bool {
        (1...16).contains(name.count) && name.utf8.count <= 1024
            && name == name.trimmingCharacters(in: .whitespacesAndNewlines)
            && name.unicodeScalars.allSatisfy { scalar in
                !scalar.properties.isBidiControl && scalar.properties.generalCategory != .control
                    && !CharacterSet.newlines.contains(scalar)
            }
    }

    // Recheck the selected profile before changing a name or sending a
    // folder to the Trash. A stale dialog must never affect a replacement.
    func checkedFolder() throws -> URL {
        let invalid = PetFailure(PawL10n.tr("档案已变化，请重新打开后再试。", "This profile changed. Reopen it and try again."))
        guard UUID(uuidString: id) != nil else { throw invalid }
        for path in [Self.root, folder] {
            let info = try path.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true, info.isSymbolicLink == false else { throw invalid }
        }
        let data = try Self.readFile(folder.appendingPathComponent("pet.json"), limit: 4096)
        guard try JSONDecoder().decode(Self.self, from: data) == self else { throw invalid }
        return folder
    }

    func renamed(_ newName: String) throws -> PetRecord {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.validName(trimmed), UUID(uuidString: id) != nil
        else {
            throw PetFailure(PawL10n.tr("名字需要 1–16 个字。", "Enter a name with 1–16 characters."))
        }
        let updated = PetRecord(id: id, name: trimmed, dog: dog)
        let meta = try checkedFolder().appendingPathComponent("pet.json")
        try JSONEncoder().encode(updated).write(to: meta, options: .atomic)
        return updated
    }
    static func list() -> [Self] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { dir -> PetRecord? in
            guard UUID(uuidString: dir.lastPathComponent) != nil,
                (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
                let data = try? readFile(dir.appendingPathComponent("pet.json"), limit: 4096),
                let pet = try? JSONDecoder().decode(Self.self, from: data),
                validName(pet.name), pet.id == dir.lastPathComponent
            else { return nil }
            return pet
        }.sorted { $0.name < $1.name }
    }
}

final class PhotoPet {
    static var current: PhotoPet?
    static var slots = [Pet: PhotoPet]()
    static func custom(for pet: Pet) -> PhotoPet? {
        if !slots.isEmpty { return slots[pet] }
        return current?.record.actor == pet ? current : nil
    }
    let record: PetRecord
    let frames: [CGImage]
    private let betweenFrames: [CGImage]
    private var rim = [Int: CGImage]()
    init(_ record: PetRecord, sheets: [Data]) throws {
        self.record = record
        let required = Atlas.suffixes.count
        guard (required...Atlas.allSuffixes.count).contains(sheets.count) else {
            throw PetFailure(PawL10n.tr("需要四组完整的动作图，可附加一组扩帧。", "Include four complete groups of poses and, optionally, one in-between sheet."))
        }
        frames = try sheets.prefix(required).flatMap(Atlas.decode)

        if sheets.indices.contains(required) {
            betweenFrames = (try? Atlas.validatedFrames(sheets[required], strictGutters: true)) ?? []
        } else {
            betweenFrames = []
        }
    }
    var hasInbetweens: Bool { betweenFrames.count == 12 }
    func inbetween(_ index: Int, plain: Bool) -> CGImage? {
        guard betweenFrames.indices.contains(index) else { return nil }
        return image(betweenFrames[index], key: frames.count + index, plain: plain)
    }
    func frame(_ index: Int) -> CGImage {
        image(frames[index], key: index, plain: false)
    }
    private func image(_ source: CGImage, key: Int, plain: Bool) -> CGImage {
        if plain || !Portraits.outlined { return source }
        if let cached = rim[key] { return cached }
        let image = Portraits.outlineImage(source)
        rim[key] = image
        return image
    }
}

enum PhotoSource {
    static let photoCount = 1...4
    static var selectionHint: String {
        PawL10n.tr("请选择同一只猫咪或狗狗的 1–\(photoCount.upperBound) 张照片。", "Choose 1–\(photoCount.upperBound) photos of the same cat or dog.")
    }
    static let types: [UTType] = [.jpeg, .png, .heic, .webP]

    private static func cleanJPEG(_ data: Data) -> Data? {
        guard data.starts(with: [0xff, 0xd8]) else { return nil }
        var result = Data(data.prefix(2))
        var offset = 2
        while offset + 4 <= data.count {
            guard data[offset] == 0xff else { return nil }
            let marker = data[offset + 1]
            if marker == 0xda {
                result.append(data[offset...])
                return result
            }
            let size = (Int(data[offset + 2]) << 8) + Int(data[offset + 3])
            let end = offset + 2 + size
            guard size >= 2, end <= data.count else { return nil }
            if marker != 0xe1 { result.append(data[offset..<end]) }
            offset = end
        }
        return nil
    }

    struct Photo: Identifiable {
        let id = UUID()
        let jpeg: Data
        let thumbnail: CGImage

        // Reject empty transparent images before sending reference photos.
        private static func hasVisiblePixels(_ image: CGImage) -> Bool {
            switch image.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast: return true
            default: break
            }
            guard let mask = CGContext(data: nil, width: 32, height: 32, bitsPerComponent: 8, bytesPerRow: 128,
                                       space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let pixel = mask.data?.assumingMemoryBound(to: UInt8.self) else { return true }
            mask.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 32))
            return (0..<1024).contains { pixel[4 * $0 + 3] > 0 }
        }

        init(jpeg: Data) throws {
            guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(
                    source, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1280,
                    ] as CFDictionary)
            else { throw PetFailure(PawL10n.tr("请重新选择参考照片。", "Choose the reference photo again.")) }
            self.jpeg = jpeg
            thumbnail = image
        }
        init(_ url: URL) throws {
            let options: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 1280,
            ]
            guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String),
                PhotoSource.types.contains(where: { type.conforms(to: $0) }),
                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                min(image.width, image.height) >= 128,
                let jpeg = NSBitmapImageRep(cgImage: image).representation(
                    using: .jpeg, properties: [.compressionFactor: 0.9]),
                let data = PhotoSource.cleanJPEG(jpeg), data.count <= 3 * 1024 * 1024
            else { throw PetFailure(PawL10n.tr("请选择短边至少 128 像素的 JPG、PNG、HEIC 或 WebP 图片。",
                                               "Choose a JPG, PNG, HEIC or WebP image at least 128 pixels on each side.")) }
            guard Self.hasVisiblePixels(image) else {
                throw PetFailure(PawL10n.tr("这张图片是全透明的，请换一张照片。", "This image is transparent. Choose a different photo."))
            }
            self.jpeg = data
            thumbnail = image
        }
    }
}
