import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The exporter receives only the name, display pixels and motion instructions. Keep the user's original files,
/// identifiers, voice, preferences and local bridge completely outside this format.
enum PawPortablePet {
    enum Failure: LocalizedError {
        case frames, actions, resources, encode, destination
        var errorDescription: String? {
            switch self {
            case .frames: return PawL10n.tr("需要完整的 48 帧或 60 帧动作。请重新打开档案再试。", "Reopen the profile to load all 48 or 60 frames.")
            case .actions: return PawL10n.tr("请检查自定义动作的名字、原画和时长。", "Check the names, frames and timing of your custom actions.")
            case .resources: return PawL10n.tr("缺少嵌入组件，请重新构建或安装爪爪。", "Rebuild or reinstall Pawside to restore the web player.")
            case .encode: return PawL10n.tr("动作打包失败，请重新导出。", "Could not package the frames. Try exporting again.")
            case .destination: return PawL10n.tr("无法保存，请检查文件夹权限和磁盘空间。", "Check the folder permissions and available space.")
            }
        }
    }

    private struct Artwork: Encodable {
        let name: String
        let count: Int
        let baseCount: Int
        let pawCell: Int?
        let columns: Int
        let side = 192
        let png: Data
        let customActions: [PawCustomAction]
        let poses: [String]
        let groups: [String]

        init(name: String, frames: [CGImage], actions: [PawCustomAction], drawings: [UUID: [CGImage]],
             paw: CGImage?) throws {
            self.name = name
            baseCount = frames.count
            guard baseCount == 48 || baseCount == 60 else { throw Failure.frames }
            guard PawCustomAction.valid(actions, frameCount: baseCount) else { throw Failure.actions }
            // Flatten local sheet references to contiguous web frame numbers.
            // Never serialize a disk ID, generation prompt or agent workspace.
            var pictures = frames
            var labels = Array(PawCustomAction.poses.prefix(baseCount))
            var titles = Array(PawCustomAction.groups.prefix(baseCount / 12))
            var offsets: [UUID: Int] = [:]
            var exported = actions
            for i in exported.indices {
                guard let id = exported[i].sheet else { continue }
                exported[i].sheet = nil
                guard exported[i].usesSheet else { continue }
                if offsets[id] == nil {
                    guard let sheet = drawings[id], sheet.count == 12 else { throw Failure.actions }
                    offsets[id] = pictures.count
                    pictures += sheet
                    titles.append(exported[i].name)
                    labels += (1...12).map { "\(exported[i].name) · \($0)" }
                }
                guard let offset = offsets[id] else { throw Failure.actions }
                for j in exported[i].beats.indices {
                    if let local = exported[i].beats[j].paintedIndex { exported[i].beats[j].frame = offset + local + 1 }
                }
            }
            customActions = exported
            poses = labels
            groups = titles
            count = pictures.count
            // The optional pointer shares the atlas, outside the editable frames.
            pawCell = paw == nil ? nil : count
            if let paw { pictures.append(paw) }
            columns = count > 160 ? 16 : 8
            let rows = (pictures.count + columns - 1) / columns
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: columns * side, height: rows * side,
                    bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw Failure.encode }
            context.interpolationQuality = .high
            for (index, frame) in pictures.enumerated() {
                context.draw(frame, in: CGRect(x: index % columns * side,
                    y: (rows - 1 - index / columns) * side, width: side, height: side))
            }
            let data = NSMutableData()
            guard let image = context.makeImage(),
                  let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
            else { throw Failure.encode }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw Failure.encode }
            png = data as Data
        }
    }

    static func artworkJSON(name: String, frames: [CGImage], actions: [PawCustomAction],
                            drawings: [UUID: [CGImage]], paw: CGImage?) throws -> String {
        let artwork = try Artwork(name: name, frames: frames, actions: actions, drawings: drawings, paw: paw)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        return String(decoding: try encoder.encode(artwork), as: UTF8.self)
            .replacingOccurrences(of: "<", with: "\\u003c")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    static func export(name: String, frames: [CGImage], actions: [PawCustomAction] = [],
                       drawings: [UUID: [CGImage]] = [:], paw: CGImage? = nil, into parent: URL,
                       templates: URL? = Bundle.main.resourceURL?.appendingPathComponent("Integrations/portable"),
                       meadow: URL? = Bundle.main.url(forResource: "Day", withExtension: "png")) throws -> URL {
        let marker = "/*PAW_ASSET*/"
        guard let templates,
              var runtime = try? String(contentsOf: templates.appendingPathComponent("paw.js"), encoding: .utf8),
              let range = runtime.range(of: marker) else { throw Failure.resources }
        let json = try artworkJSON(name: name, frames: frames, actions: actions, drawings: drawings, paw: paw)
        runtime.replaceSubrange(range, with: json)

        let files = FileManager.default
        let stage = parent.appendingPathComponent(".paw-export-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: stage) }
        try runtime.write(to: stage.appendingPathComponent("paw.js"), atomically: false, encoding: .utf8)
        for file in ["index.html", "pet.html", "README.md"] {
            guard let content = try? Data(contentsOf: templates.appendingPathComponent(file)), !content.isEmpty
            else { throw Failure.resources }
            try content.write(to: stage.appendingPathComponent(file))
        }

        // The preview uses the same meadow as the house. Websites only need paw.js.
        guard let meadow else { throw Failure.resources }
        try files.copyItem(at: meadow, to: stage.appendingPathComponent("meadow.png"))

        // Publish the complete directory at once. A pet name is never a path.
        for index in 1...999 {
            let folder = parent.appendingPathComponent(index == 1 ? "PawPet" : "PawPet \(index)", isDirectory: true)
            if renamex_np(stage.path, folder.path, UInt32(RENAME_EXCL)) == 0 { return folder }
            if errno != EEXIST { throw Failure.destination }
        }
        throw Failure.destination
    }
}
