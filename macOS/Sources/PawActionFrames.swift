import AppKit
import CryptoKit
import UniformTypeIdentifiers

/// A new action owns a strip of twelve actual drawings. Original sheets are
/// immutable. Only the sheet identifier and the timeline go in UserDefaults.
final class PawActionFrames {
    let id: UUID
    let frames: [CGImage]
    private var outlined = [Int: CGImage]()

    init(id: UUID = UUID(), frames: [CGImage]) {
        self.id = id
        self.frames = frames
    }

    func image(_ index: Int, outline: Bool) -> CGImage? {
        guard frames.indices.contains(index) else { return nil }
        if !outline { return frames[index] }
        if let cached = outlined[index] { return cached }
        let image = Portraits.outlineImage(frames[index])
        outlined[index] = image
        return image
    }

    static func png(_ frames: [CGImage], columns: Int, side: Int = 320) throws -> Data {
        let rows = frames.count / columns
        guard rows * columns == frames.count, rows > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: columns * side, height: rows * side, bitsPerComponent: 8,
                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PetFailure(PawL10n.tr("无法合成动作图。", "Could not combine the frames.")) }
        context.interpolationQuality = .high
        for (index, image) in frames.enumerated() {
            context.draw(image, in: CGRect(x: index % columns * side, y: (rows - 1 - index / columns) * side,
                                           width: side, height: side))
        }
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw PetFailure(PawL10n.tr("无法准备动作图。", "Could not prepare the artwork.")) }
        CGImageDestinationAddImage(writer, image, nil)
        guard CGImageDestinationFinalize(writer) else { throw PetFailure(PawL10n.tr("动作图保存失败。", "Could not save the artwork.")) }
        return data as Data
    }

    // Reference includes only four re-rendered, plain pet poses. No camera
    // originals, filenames, collars from the wardrobe or personal metadata.
    static func reference(_ poses: [CGImage]) throws -> Data {
        guard poses.count >= 48 else { throw PetFailure(PawL10n.tr("请先载入这只伙伴的原画。", "Load this pet’s artwork first.")) }
        return try png([poses[0], poses[12], poses[13], poses[39]], columns: 2)
    }

    // Compare small, premultiplied thumbnails. A model (or an agent) can
    // otherwise hand back one of the existing atlases, even with new metadata.
    private static func thumbnail(_ image: CGImage) throws -> [UInt8] {
        let side = 24
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let g = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let buffer = g.data?.assumingMemoryBound(to: UInt8.self)
        else { throw PetFailure(PawL10n.tr("无法检查新画的姿势。", "Could not verify the new poses.")) }
        g.interpolationQuality = .high
        g.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        return Array(UnsafeBufferPointer(start: buffer, count: side * side * 4))
    }

    static func decode(_ data: Data, originals: [CGImage]) throws -> PawActionFrames {
        let drawings: [CGImage]
        do { drawings = try Atlas.validatedFrames(data, strictGutters: true) }
        catch { throw PetFailure(PawL10n.tr("请让 AI 重新绘制 4 列 3 行的透明 PNG，每格保留一只完整的伙伴，12 个姿势各不相同。", "Ask for a transparent PNG in four columns and three rows with 12 different full-body poses.")) }
        let base = try originals.map(thumbnail)
        var newPoses = 0
        var distinct = [[UInt8]]()
        for image in drawings {
            let bytes = try thumbnail(image)
            func similar(_ other: [UInt8], tolerance: Int) -> Bool {
                var delta = 0
                for i in bytes.indices {
                    delta += abs(Int(bytes[i]) - Int(other[i]))
                    if delta > bytes.count * tolerance { return false }
                }
                return true
            }
            if !base.contains(where: { similar($0, tolerance: 8) }) { newPoses += 1 }
            if !distinct.contains(where: { similar($0, tolerance: 2) }) { distinct.append(bytes) }
        }
        guard newPoses >= 4, distinct.count >= 6 else {
            throw PetFailure(PawL10n.tr("这组图与原画太相似或重复太多。试试写清起手、动作高潮和收尾。", "Too many frames repeat or match the original. Describe how the action begins, peaks and ends."))
        }
        return PawActionFrames(frames: drawings)
    }

    private static let cache: NSCache<NSString, PawActionFrames> = {
        let cache = NSCache<NSString, PawActionFrames>()
        cache.countLimit = 4
        return cache
    }()
    private static var root: URL { PetRecord.library.appendingPathComponent("ActionFrames", isDirectory: true) }
    private static func file(_ id: UUID, owner: String) -> URL {
        let prefix = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent(prefix + "-" + id.uuidString + ".png")
    }

    static func available(_ id: UUID, owner: String) -> Bool {
        guard (try? root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false,
              let info = try? file(id, owner: owner).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        else { return false }
        return info.isRegularFile == true && info.isSymbolicLink == false && (44...8_388_608).contains(info.fileSize ?? 0)
    }

    static func load(_ id: UUID, owner: String) -> PawActionFrames? {
        let url = file(id, owner: owner)
        if let found = cache.object(forKey: url.path as NSString) { return found }
        guard available(id, owner: owner),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              props[kCGImagePropertyPixelWidth as String] as? Int == 1280,
              props[kCGImagePropertyPixelHeight as String] as? Int == 960,
              let sheet = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let frames = (0..<12).compactMap { sheet.cropping(to: CGRect(x: $0 % 4 * 320, y: $0 / 4 * 320, width: 320, height: 320)) }
        guard frames.count == 12 else { return nil }
        let found = PawActionFrames(id: id, frames: frames)
        cache.setObject(found, forKey: url.path as NSString)
        return found
    }

    private static func remove(_ id: UUID, owner: String) {
        let url = file(id, owner: owner)
        cache.removeObject(forKey: url.path as NSString)
        if available(id, owner: owner) { try? FileManager.default.removeItem(at: url) }
    }

    /// Always merge against the live library. An agent can add an action
    /// while an editor is open. Copies can keep sharing a sheet after a rename.
    @MainActor static func save(_ actions: [PawCustomAction], owner: String, new: PawActionFrames? = nil,
                                defaults: UserDefaults = prefs) throws {
        let before = Set(PawCustomAction.load(owner, from: defaults).compactMap(\.sheet))
        let after = Set(actions.compactMap(\.sheet))
        guard PawCustomAction.valid(actions, frameCount: 60),
              after.subtracting(before).allSatisfy({ $0 == new?.id }) else { throw PetFailure(PawL10n.tr("请检查动作名称、原画和时长。", "Check the action name, artwork and timing.")) }
        if let new, after.contains(new.id) {
            guard new.frames.count == 12 else { throw PetFailure(PawL10n.tr("动作图需要 12 帧。", "Provide 12 frames for this action.")) }
            let url = file(new.id, owner: owner)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            guard try root.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false else {
                throw PetFailure(PawL10n.tr("请检查本机动作目录。", "Check your local actions folder."))
            }
            try png(new.frames, columns: 4).write(to: url, options: .withoutOverwriting)
            cache.setObject(new, forKey: url.path as NSString)
        }
        guard PawCustomAction.save(actions, for: owner, to: defaults) else {
            if let new, !before.contains(new.id) { remove(new.id, owner: owner) }
            throw PetFailure(PawL10n.tr("动作保存失败。", "Could not save this action."))
        }
        for id in before.subtracting(after) { remove(id, owner: owner) }
        NotificationCenter.default.post(name: changed, object: owner)
    }

    static let changed = Notification.Name("PawActionsChanged")
}

extension PawCustomAction {
    func isPlayable(owner: String, expanded: Bool) -> Bool {
        guard expanded || !usesExtraFrames else { return false }
        return sheet.map { PawActionFrames.available($0, owner: owner) } ?? true
    }
}
