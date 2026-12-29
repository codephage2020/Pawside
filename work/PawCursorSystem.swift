import AppKit

// CoreCursor membership is fixed. Only these keys can be read back from
// the recovery journal and restored. The system's unresponsive-app spinner
// has 30 frames; the registration API cannot round-trip it (24 frame limit).
struct NativeCursorSlot {
    let id: Int32
    let role: PawCursorRole

    var key: String {
        if id > 1 { return "com.apple.cursor.\(id)" }
        let base = id == 0 ? "com.apple.coregraphics.Arrow" : "com.apple.coregraphics.IBeam"
        if #available(macOS 26, *) { return base + "S" }
        return base
    }

    static let all: [Self] = {
        // Keep the reserved slot at 6 empty. The positions follow CoreCursorType.
        let roles: [PawCursorRole?] = [
            .arrow, .iBeam, .alias, .notAllowed, .appStarting, .copy, nil,
            .captureArea, .captureAreaClip, .captureWindow, .captureWindowClip,
            .closedHand, .openHand, .pointingHand, .countUp, .countDown, .countBoth,
            .resizeLeft, .resizeRight, .column, .crosshair, .resizeUp, .resizeDown, .row,
            .context, .poof, .iBeamVertical, .resizeE, .resizeEW, .resizeNE, .resizeNESW,
            .resizeN, .resizeNS, .resizeNW, .resizeNWSE, .resizeSE, .resizeS, .resizeSW,
            .resizeW, .move, .help, .cell, .zoomIn, .zoomOut
        ]
        return roles.enumerated().compactMap { index, role in role.map { Self(id: Int32(index), role: $0) } }
    }()

    var frames: Int {
        switch role {
        case .appStarting: return 8
        case .countUp, .countDown: return 6
        case .countBoth: return 10
        default: return 1
        }
    }

    // Match the backing resolutions supplied by the OS for each family.
    // WindowServer owns animation timing. There is no app-side cursor timer.
    var scales: [Int] { id < 2 ? [1, 2, 5, 10] : [1, 2] }
    var interval: CGFloat { frames == 1 ? 0 : role == .appStarting ? 0.0625 : 0.5 }

    func render(_ paw: CGImage) -> NativeCursorImage? {
        var images = [CGImage]()
        var dimensions = CGSize.zero, hot = CGPoint.zero
        for scale in scales {
            var strip: CGContext?
            for frame in 0..<frames {
                guard let drawing = PawCursorArt.render(role, paw: paw, scale: scale, frame: frame) else { return nil }
                let image = drawing.image
                if frame == 0 && images.isEmpty {
                    dimensions = drawing.size
                    hot = drawing.hotSpot
                }
                guard drawing.size == dimensions, drawing.hotSpot == hot else { return nil }
                if frames == 1 {
                    images.append(image)
                } else {
                    if frame == 0 {
                        strip = CGContext(data: nil, width: image.width, height: image.height * frames,
                                          bitsPerComponent: 8, bytesPerRow: 4 * image.width,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    }
                    guard let strip else { return nil }
                    strip.setBlendMode(.copy)
                    strip.draw(image, in: CGRect(x: 0, y: image.height * (frames - frame - 1),
                                                 width: image.width, height: image.height))
                }
            }
            if frames > 1 {
                guard let image = strip?.makeImage() else { return nil }
                images.append(image)
            }
        }
        return NativeCursorImage(size: dimensions, hotSpot: hot, frames: frames, duration: interval, images: images)
    }
}

// Lossless premultiplied BGRA, including multiframe vertical strips.
struct NativeCursorImage: Codable, Equatable {
    struct Bitmap: Codable, Equatable {
        let width: Int
        let height: Int
        let pixels: Data
        private static let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

        init?(_ image: CGImage) {
            width = image.width
            height = image.height
            guard (1...1024).contains(width), (1...16384).contains(height), width * height <= 4_194_304,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: 4 * width, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: Self.format), let address = context.data else { return nil }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            pixels = Data(bytes: address, count: width * height * 4)
        }

        var image: CGImage? {
            guard (1...1024).contains(width), (1...16384).contains(height), width * height <= 4_194_304, pixels.count == width * height * 4,
                  let source = CGDataProvider(data: pixels as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4 * width,
                           space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: Self.format),
                           provider: source, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }

    let size: CGSize
    let hotSpot: CGPoint
    // A missing field decodes the one-arrow journal of the previous build.
    private let animationFrames: Int?
    var frames: Int { animationFrames ?? 1 }
    let duration: CGFloat
    let bitmaps: [Bitmap]

    init?(size: CGSize, hotSpot: CGPoint, frames: Int = 1, duration: CGFloat = 0, images: [CGImage]) {
        self.size = size
        self.hotSpot = hotSpot
        animationFrames = frames > 1 ? frames : nil
        self.duration = duration
        bitmaps = images.compactMap(Bitmap.init)
        guard bitmaps.count == images.count, valid else { return nil }
    }

    init?(_ cursor: NSCursor) {
        let images = cursor.image.representations.compactMap {
            $0.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        self.init(size: cursor.image.size, hotSpot: cursor.hotSpot, images: images)
    }

    func contains(_ current: Self) -> Bool {
        frames == 1 && hotSpot == current.hotSpot && size == current.size
            && !current.bitmaps.isEmpty && current.bitmaps.allSatisfy(bitmaps.contains)
    }

    var valid: Bool {
        (1...512).contains(size.width) && (1...512).contains(size.height)
            && CGRect(origin: .zero, size: size).contains(hotSpot) && duration.isFinite && duration >= 0
            && (1...24).contains(frames) && (frames == 1 || duration > 0)
            && (1...8).contains(bitmaps.count)
            && bitmaps.allSatisfy { $0.height.isMultiple(of: frames) }
    }
}

extension PawCursorStyle {
    func images(arrow: NativeCursorImage, cancelled: () -> Bool = { false }) -> [String: NativeCursorImage]? {
        guard let paw = artwork else { return nil }
        var result = [String: NativeCursorImage]()
        for slot in NativeCursorSlot.all {
            if cancelled() { return nil }
            if slot.role == .arrow {
                result[slot.key] = arrow
            } else {
                guard let image = slot.render(paw) else { return nil }
                result[slot.key] = image
            }
        }
        return result
    }
}

private enum CursorRegistry {
    private typealias Connection = @convention(c) () -> Int32
    private typealias CopyImages = @convention(c) (Int32, UnsafePointer<CChar>, UnsafeMutablePointer<CGSize>,
        UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<UInt>, UnsafeMutablePointer<CGFloat>,
        UnsafeMutablePointer<Unmanaged<CFArray>?>) -> Int32
    private typealias Register = @convention(c) (Int32, UnsafePointer<CChar>, Bool, Bool, CGSize, CGPoint,
        UInt, CGFloat, CFArray, UnsafeMutablePointer<Int32>) -> Int32

    private static func symbol<T>(_ name: String, as: T.Type) -> T? {
        guard let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
        return unsafeBitCast(address, to: T.self)
    }
    private static let connection = symbol("CGSMainConnectionID", as: Connection.self)
    private static let copyImages = symbol("CGSCopyRegisteredCursorImages", as: CopyImages.self)
    private static let register = symbol("CGSRegisterCursorWithImages", as: Register.self)
    private typealias CopyCore = @convention(c) (Int32, Int32, UnsafeMutablePointer<Unmanaged<CFArray>?>,
        UnsafeMutablePointer<CGSize>, UnsafeMutablePointer<CGPoint>, UnsafeMutablePointer<UInt>,
        UnsafeMutablePointer<CGFloat>) -> Int32
    private static let coreImages = symbol("CoreCursorCopyImages", as: CopyCore.self)

    // HIServices creates uncommon roles lazily. Ask it for the role by ID
    // on first use, without selecting a cursor in the foreground application.
    static func original(_ slot: NativeCursorSlot) -> NativeCursorImage? {
        if let current = read(slot.key) { return current }
        guard let connection, let coreImages else { return nil }
        var size = CGSize.zero, hot = CGPoint.zero, frames: UInt = 0, duration: CGFloat = 0
        var result: Unmanaged<CFArray>?
        let status = coreImages(connection(), slot.id, &result, &size, &hot, &frames, &duration)
        _ = result?.takeRetainedValue()
        return status == 0 ? read(slot.key) : nil
    }

    static func read(_ key: String) -> NativeCursorImage? {
        guard let connection, let copyImages else { return nil }
        var size = CGSize.zero, hot = CGPoint.zero, frames: UInt = 0, duration: CGFloat = 0
        var result: Unmanaged<CFArray>?
        let status = key.withCString { copyImages(connection(), $0, &size, &hot, &frames, &duration, &result) }
        guard let array = result?.takeRetainedValue(), status == 0, (1...24).contains(frames),
              (1...8).contains(CFArrayGetCount(array)) else { return nil }
        var images = [CGImage]()
        for i in 0..<CFArrayGetCount(array) {
            guard let pointer = CFArrayGetValueAtIndex(array, i) else { return nil }
            let value = Unmanaged<CFTypeRef>.fromOpaque(pointer).takeUnretainedValue()
            guard CFGetTypeID(value) == CGImage.typeID else { return nil }
            images.append(value as! CGImage)
        }
        return NativeCursorImage(size: size, hotSpot: hot, frames: Int(frames), duration: duration, images: images)
    }

    static func replace(_ key: String, _ old: NativeCursorImage, with cursor: NativeCursorImage) -> Bool {
        guard cursor.valid, let connection, let register else { return false }
        let images = cursor.bitmaps.compactMap(\.image)
        guard images.count == cursor.bitmaps.count, read(key) == old else { return false }
        var output: Int32 = 0
        let status = key.withCString {
            register(connection(), $0, true, true, cursor.size, cursor.hotSpot, UInt(cursor.frames),
                     cursor.duration, images as CFArray, &output)
        }
        return status == 0 && read(key) == cursor
    }

    private typealias Select = @convention(c) (Int32, UnsafePointer<CChar>, UnsafeMutablePointer<Int32>) -> Int32
    private typealias Get = @convention(c) (Int32, Int32, CFString, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> Int32
    private typealias Set = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
    private static let select = symbol("CGSSetRegisteredCursor", as: Select.self)
    private static let seed = symbol("CGSCurrentCursorSeed", as: Connection.self)
    private static let visible = symbol("CGCursorIsVisible", as: Connection.self)
    private static let get = symbol("CGSCopyConnectionProperty", as: Get.self)
    private static let set = symbol("CGSSetConnectionProperty", as: Set.self)

    // A foreground window can replay its cached cursor as it finishes taking
    // focus. Let WindowServer finish that transition before restoring the
    // property on our own connection. A burst of switches shares one restore.
    private static var restoreProperty: (() -> Void)?
    private static var selectionID: UInt = 0

    static func refresh(_ records: [String: CursorBackup], restoring: Bool = false) {
        guard let connection, let select, let get, let set, let seed,
              NSEvent.pressedMouseButtons == 0, visible?() != 0 else { return }
        let before = seed()
        guard let cursor = NSCursor.currentSystem, let current = NativeCursorImage(cursor) else { return }
        // An old bitmap is evidence only if it identifies one unique role.
        // Several screenshot cursors share a default image. Never guess.
        var match: (String, NativeCursorImage)?
        for (key, entry) in records {
            let source = restoring ? entry.next : entry.original
            guard source.contains(current) || entry.last?.contains(current) == true else { continue }
            guard match == nil else { return }
            match = (key, restoring ? entry.original : entry.next)
        }
        guard let (key, desired) = match, !desired.contains(current), read(key) == desired,
              before == seed(), NSEvent.pressedMouseButtons == 0 else { return }
        let id = connection()
        if restoreProperty == nil {
            let key = "SetsCursorInBackground" as CFString
            var saved: Unmanaged<CFTypeRef>?
            guard get(id, id, key, &saved) == 0 else { return }
            let value = saved?.takeRetainedValue() ?? kCFBooleanFalse!
            guard set(id, id, key, kCFBooleanTrue) == 0 else { return }
            restoreProperty = { _ = set(id, id, key, value) }
        }
        selectionID &+= 1
        let serial = selectionID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            guard serial == selectionID else { return }
            restoreProperty?()
            restoreProperty = nil
        }
        guard before == seed() else { return }
        var output: Int32 = 0
        _ = key.withCString { select(id, $0, &output) }
    }
}

private struct CursorBackup: Codable {
    let original: NativeCursorImage
    let last: NativeCursorImage?
    let next: NativeCursorImage

    func owns(_ cursor: NativeCursorImage) -> Bool { cursor == last || cursor == next }
}

// All roles share one lock, one atomic write-ahead journal, and one sleeping
// guardian. A failure midway through a pet change may leave either generation
// in each slot. Restore only slots still owned by those two generations.
private final class CursorLease {
    private static let directory = PetRecord.library.appendingPathComponent("NativeArrow", isDirectory: true)
    private static let backupURL = directory.appendingPathComponent("restore.plist")
    private static let watchdogFlag = "--paw-arrow-guard"
    private let lock: Int32
    private let watchdog = Process()
    private let pipe = Pipe()
    private let worker = OperationQueue()
    // Only the serial worker changes active and writes the journal. The main
    // thread uses a read-only snapshot for the one-shot focus check.
    private var active = [String: CursorBackup]()
    private var failed = false
    private var displayed = [String: CursorBackup]()
    private var request: BlockOperation?
    private var focusCheck: DispatchWorkItem?
    var guardExited: (() -> Void)?

    private static func acquire() -> Int32? {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        let path = directory.appendingPathComponent("owner.lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return nil }
        return fd
    }

    private static func restoreLocked() -> Bool {
        guard FileManager.default.fileExists(atPath: backupURL.path) else { return true }
        guard let data = try? Data(contentsOf: backupURL) else { return false }
        let decoder = PropertyListDecoder()
        let saved: [String: CursorBackup]
        if let all = try? decoder.decode([String: CursorBackup].self, from: data) {
            saved = all
        } else if let legacy = try? decoder.decode(CursorBackup.self, from: data) {
            saved = [NativeCursorSlot.all[0].key: legacy]
        } else { return false }
        guard !saved.isEmpty, Set(saved.keys).isSubset(of: Set(NativeCursorSlot.all.map(\.key))) else { return false }
        var ok = true
        for (key, record) in saved {
            guard let current = CursorRegistry.read(key) else { ok = false; continue }
            if record.owns(current), current != record.original,
               !CursorRegistry.replace(key, current, with: record.original) { ok = false }
        }
        CursorRegistry.refresh(saved, restoring: true)
        guard ok else { return false }
        do { try FileManager.default.removeItem(at: backupURL); return true }
        catch { return false }
    }

    static func recover() {
        guard FileManager.default.fileExists(atPath: backupURL.path), let fd = acquire() else { return }
        defer { close(fd) }
        _ = restoreLocked()
    }

    // This child has no application, event loop, timer or login item. EOF
    // also arrives if the parent is force-quit. The lease lock prevents a
    // late child from changing a new instance's active arrow.
    static func runGuardIfNeeded() {
        guard CommandLine.arguments.count == 2, CommandLine.arguments[1] == watchdogFlag else { return }
        _ = FileHandle.standardInput.readData(ofLength: 1)
        recover()
        exit(0)
    }

    init?() {
        guard let executable = Bundle.main.executableURL, let fd = Self.acquire() else { return nil }
        guard Self.restoreLocked() else { close(fd); return nil }
        lock = fd
        worker.maxConcurrentOperationCount = 1
        worker.qualityOfService = .userInitiated
        watchdog.executableURL = executable
        watchdog.arguments = [Self.watchdogFlag]
        watchdog.standardInput = pipe
        watchdog.standardOutput = FileHandle.nullDevice
        watchdog.standardError = FileHandle.nullDevice
        watchdog.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { [weak self] in self?.guardExited?() }
        }
        do { try watchdog.run() } catch { return nil }
    }

    func apply(_ style: PawCursorStyle, completion: @escaping (Bool) -> Void) {
        guard let arrow = style.cursor.flatMap(NativeCursorImage.init) else { completion(false); return }
        request?.cancel()
        focusCheck?.cancel()
        let task = BlockOperation()
        request = task
        task.addExecutionBlock { [weak self, weak task] in
            guard let self, let task, !task.isCancelled else { return }
            let images = style.images(arrow: arrow, cancelled: { task.isCancelled })
            guard !task.isCancelled else { return }
            // Once committing, finish this generation before accepting the next.
            // A partial write must be rolled back before another journal can replace it.
            if !self.failed { self.failed = images.map(self.install) != true }
            let ok = !self.failed, snapshot = self.active
            DispatchQueue.main.async { [weak self, weak task] in
                guard let self, let task, self.request === task, !task.isCancelled else { return }
                self.request = nil
                if ok {
                    self.displayed = snapshot
                    CursorRegistry.refresh(snapshot)
                    self.checkFocus(after: 0.12)
                }
                completion(ok)
            }
        }
        worker.addOperation(task)
    }

    private func install(_ images: [String: NativeCursorImage]) -> Bool {
        guard watchdog.isRunning else { return false }
        var pending = [String: CursorBackup]()
        var changes = [(String, NativeCursorImage, NativeCursorImage)]()
        for slot in NativeCursorSlot.all {
            let key = slot.key
            let existing = active[key]
            guard let image = images[key] else { return false }
            guard let current = CursorRegistry.original(slot) else {
                // An older OS can lack a newer role. A role that has already
                // been installed must stay recoverable throughout the lease.
                if existing != nil || slot.id < 2 { return false }
                continue
            }
            if let existing, current != existing.next, current != existing.original { return false }
            pending[key] = CursorBackup(original: existing?.original ?? current, last: existing?.next, next: image)
            if current != image { changes.append((key, current, image)) }
        }
        if !changes.isEmpty {
            do {
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                try encoder.encode(pending).write(to: Self.backupURL, options: .atomic)
            } catch { return false }
            for (key, current, image) in changes {
                guard watchdog.isRunning, CursorRegistry.replace(key, current, with: image) else { return false }
            }
            active = pending
        }
        return true
    }

    func checkFocus(after delay: TimeInterval) {
        focusCheck?.cancel()
        let check = DispatchWorkItem { [weak self] in
            guard let self else { return }
            CursorRegistry.refresh(self.displayed)
        }
        focusCheck = check
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
    }

    func finish() {
        guardExited = nil
        focusCheck?.cancel()
        request?.cancel()
        request = nil
        worker.waitUntilAllOperationsAreFinished()
    }

    deinit {
        _ = Self.restoreLocked()
        close(lock)
        try? pipe.fileHandleForWriting.close()
    }
}

final class PawCursor {
    static let preferenceKey = "pawCursorEnabled"
    private var lease: CursorLease?
    private var requested: PawCursorStyle?
    var onAvailabilityChanged: ((Bool) -> Void)?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    // Shared by the public Mac build and the glass build. Check the complete
    // in-memory theme without opening a lease or changing the user's cursor.
    static func testImages() {
        let all = NativeCursorSlot.all
        precondition(all.count == 43 && Set(all.map(\.key)).count == all.count)
        precondition(Set(all.map(\.role)).count == all.count)
        for style in PawCursorStyle.allCases {
            guard let arrow = style.cursor.flatMap(NativeCursorImage.init),
                  let theme = style.images(arrow: arrow) else { preconditionFailure("Missing cursor artwork for \(style)") }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let data = try! encoder.encode(theme)
            let check = try! PropertyListDecoder().decode([String: NativeCursorImage].self, from: data)
            precondition(check == theme)
            for slot in all {
                guard let item = check[slot.key] else { preconditionFailure("Missing \(slot.role)") }
                precondition(item.valid && slot.frames == item.frames && slot.interval == item.duration)
                precondition(item.bitmaps.count == slot.scales.count)
                if slot.role == .arrow {
                    precondition(item.size == style.pointSize && item.hotSpot == style.hotSpot)
                }
                for (bitmap, scale) in zip(item.bitmaps, slot.scales) {
                    let stride = Int(item.size.height) * scale
                    precondition(bitmap.width == Int(item.size.width) * scale && bitmap.height == stride * item.frames)
                    precondition(bitmap.image.flatMap(NativeCursorImage.Bitmap.init) == bitmap)
                    let x = Int(item.hotSpot.x * CGFloat(scale)), y = Int(item.hotSpot.y * CGFloat(scale))
                    for i in 0..<item.frames {
                        precondition(bitmap.pixels[4 * ((i * stride + y) * bitmap.width + x) + 3] > 0)
                    }
                }
            }
        }
    }

    static func runGuardIfNeeded() { CursorLease.runGuardIfNeeded() }
    static func recoverAtLaunch() { CursorLease.recover() }

    func update(_ style: PawCursorStyle?) {
        guard style != requested else { return }
        requested = style
        guard let style else {
            stop()
            onAvailabilityChanged?(true)
            return
        }
        if lease == nil {
            guard let owner = CursorLease() else { fail(); return }
            lease = owner
            owner.guardExited = { [weak self] in self?.fail() }
            let workspace = NSWorkspace.shared.notificationCenter
            observe(workspace, NSWorkspace.didWakeNotification)
            observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification)
            observe(.default, NSApplication.didChangeScreenParametersNotification)
            for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
                let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak owner] _ in
                    owner?.checkFocus(after: NSEvent.pressedMouseButtons == 0 ? 0.035 : 0.15)
                }
                observers.append((workspace, token))
            }
        }
        apply(style)
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self, let style = self.requested { self.apply(style) }
        }
        observers.append((center, token))
    }

    private func apply(_ style: PawCursorStyle) {
        lease?.apply(style) { [weak self] ok in
            if ok { self?.onAvailabilityChanged?(true) }
            else { self?.fail() }
        }
    }

    private func fail() {
        stop()
        onAvailabilityChanged?(false)
    }

    private func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        requested = nil
        lease?.finish()
        lease = nil
    }

    deinit { stop() }
}
