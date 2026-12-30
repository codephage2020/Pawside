import AppKit
import UniformTypeIdentifiers

@MainActor
final class PawPhotoDrop {
    static var requirement: String {
        PawL10n.tr("需自备生图 API 或能画图的助手，可能收费。",
                   "Bring an image API or an agent that can draw. Charges may apply.")
    }
    private var slots: [URL?]
    private var remaining: Int
    private let finish: @MainActor ([URL]) -> Void

    private init(count: Int, finish: @escaping @MainActor ([URL]) -> Void) {
        slots = Array(repeating: nil, count: count)
        remaining = count
        self.finish = finish
    }

    static func choose() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = PhotoSource.types
        panel.allowsMultipleSelection = true
        panel.message = PhotoSource.selectionHint + "\n" + requirement
        panel.prompt = PawL10n.tr("选择照片", "Choose photos")
        guard panel.runModal() == .OK else { return [] }
        return panel.urls
    }

    static func read(_ providers: [NSItemProvider], finish: @escaping @MainActor ([URL]) -> Void) -> Bool {
        let type = UTType.fileURL.identifier
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(type) }
        guard !files.isEmpty else { return false }
        guard PhotoSource.photoCount.contains(files.count) else { finish([]); return false }
        let batch = PawPhotoDrop(count: files.count, finish: finish)
        for (index, provider) in files.enumerated() {
            provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                let url = data.flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
                DispatchQueue.main.async { batch.receive(url, at: index) }
            }
        }
        return true
    }

    private func receive(_ url: URL?, at index: Int) {
        if let url, url.isFileURL { slots[index] = url }
        remaining -= 1
        if remaining == 0 {
            let photos = slots.compactMap { $0 }
            finish(photos.count == slots.count ? photos : [])
        }
    }
}
