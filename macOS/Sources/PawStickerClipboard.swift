import AppKit
import ImageIO

enum PawStickerClipboard {
    // A Finder-style file copy keeps clients that prefer TIFF from flattening the animation.
    static func stageGIF(_ data: Data, title: String, directory: URL? = nil) throws -> URL {
        guard let decoder = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetType(decoder) as String? == PawStickerFormat.gif.type.identifier,
            CGImageSourceGetCount(decoder) > 1
        else {
            throw PetFailure(PawL10n.tr("这张动图缺少动画帧，请重新生成。", "This GIF is missing frames. Create it again."))
        }
        let fm = FileManager.default
        let root =
            directory
            ?? fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Pawside/StickerCopies", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let name = String(title.filter { $0 != "/" && $0 != ":" && !$0.isNewline && $0 != "\0" }.prefix(12))
        let file = root.appendingPathComponent("爪爪-\(name.utf8.count > 120 ? "表情" : name)-\(UUID().uuidString.prefix(8)).gif")
        try data.write(to: file, options: .atomic)
        // Keep unique paths for delayed pastes, drags and clipboard history.
        let cutoff = Date().addingTimeInterval(-7 * 24 * 3600)
        let copies = try? fm.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey])
        for old in copies ?? [] where old.pathExtension == "gif" && old.lastPathComponent.hasPrefix("爪爪-") {
            if let values = try? old.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                values.isRegularFile == true, let time = values.contentModificationDate, time < cutoff
            {
                try? fm.removeItem(at: old)
            }
        }
        return file.absoluteURL
    }

    @MainActor static func copy(
        _ data: Data, format: PawStickerFormat, title: String,
        to board: NSPasteboard = .general, directory: URL? = nil
    ) throws -> URL? {
        let item: NSPasteboardWriting
        let file: URL?
        if format == .gif {
            let url = try stageGIF(data, title: title, directory: directory)
            item = url as NSURL
            file = url
        } else {
            let image = NSPasteboardItem()
            guard image.setData(data, forType: .init(format.type.identifier)) else { throw PetFailure(PawL10n.tr("无法复制图片。", "Could not copy the image.")) }
            if let tiff = NSImage(data: data)?.tiffRepresentation { image.setData(tiff, forType: .tiff) }
            item = image
            file = nil
        }
        board.clearContents()
        guard board.writeObjects([item]) else { throw PetFailure(PawL10n.tr("复制失败，请重试。", "Could not copy the sticker. Try again.")) }
        return file
    }
}
