import AudioToolbox
import AVFAudio
import Foundation

struct VoiceTake {
    let data: Data
    let start: Double
    var duration: Double { Self.duration(of: data) }

    // Stock variants keep their own playback rate in the WAV header.
    static func duration(of data: Data) -> Double {
        guard data.count > 44 else { return 0 }
        let rate = data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: 24, as: UInt32.self)) }
        return rate > 0 ? Double(data.count - 44) / (2 * Double(rate)) : 0
    }

    static func isValid(_ data: Data) -> Bool {
        guard data.count <= PAW_VOICE_MAX_BYTES else { return false }
        return data.withUnsafeBytes {
            pawVoiceValid($0.bindMemory(to: UInt8.self).baseAddress, Int32(data.count)) != 0
        }
    }
}

enum VoiceImport: LocalizedError {
    case format, tooLong, silence, storage

    var errorDescription: String? {
        switch self {
        case .format: return "音频读取失败，请换用 WAV、MP3 或 M4A 文件。"
        case .tooLong: return "录音超过 2 分钟，请先截取包含叫声的部分。"
        case .silence: return "声音太短或太轻，请换一段叫声清楚的录音。"
        case .storage: return "保存失败，请检查本机可用空间和文件权限。"
        }
    }

    // Decode in bounded blocks. The system converter handles compressed
    // audio, sample-rate conversion and mono/stereo sample layouts.
    static func read(_ url: URL) throws -> [VoiceTake] {
        guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        else { throw format }
        var handle: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &handle) == noErr, let file = handle else { throw format }
        defer { ExtAudioFileDispose(file) }
        var source = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: source))
        guard ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &source) == noErr,
              source.mChannelsPerFrame > 0 else { throw format }
        let channels = min(source.mChannelsPerFrame, 2)
        let stride = UInt32(MemoryLayout<Float>.size) * channels
        var target = AudioStreamBasicDescription(mSampleRate: Double(PAW_VOICE_RATE),
            mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagsNativeFloatPacked,
            mBytesPerPacket: stride, mFramesPerPacket: 1, mBytesPerFrame: stride,
            mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
        guard ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &target) == noErr
        else { throw format }

        var pcm = [Float]()
        var block = [Float](repeating: 0, count: 4096 * Int(channels))
        while true {
            var frames: UInt32 = 4096
            let status = block.withUnsafeMutableBytes { buffer in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: channels, mDataByteSize: UInt32(buffer.count), mData: buffer.baseAddress))
                return ExtAudioFileRead(file, &frames, &list)
            }
            guard status == noErr else { throw format }
            if frames == 0 { break }
            let count = Int(frames * channels)
            guard pcm.count + count <= Int(PAW_VOICE_MAX_FRAMES) * Int(channels) else { throw tooLong }
            pcm.append(contentsOf: block.prefix(count))
        }
        let limit = Int(PAW_VOICE_MAX_BYTES)
        var output = [UInt8](repeating: 0, count: limit * Int(PAW_VOICE_CHOICES))
        var lengths = [Int32](repeating: 0, count: Int(PAW_VOICE_CHOICES))
        var offsets = lengths
        let count = pawVoicePrepare(pcm, Int32(pcm.count / Int(channels)), Int32(channels),
                                    &output, Int32(output.count), &lengths, &offsets)
        guard count > 0 else { throw silence }
        return (0..<Int(count)).map { i in
            let begin = i * limit
            return VoiceTake(data: Data(output[begin..<(begin+Int(lengths[i]))]),
                             start: Double(offsets[i]) / Double(PAW_VOICE_RATE))
        }
    }
}

struct VoicePet: Equatable {
    let id: String
    let name: String
    let preset: String
    let rate: Double

    static let trio = [
        VoicePet(id: "bai", name: "小白", preset: "bai", rate: 1),
        VoicePet(id: "liu", name: "66", preset: "liu", rate: 1),
        VoicePet(id: "fan", name: "饭团", preset: "fan", rate: 1)
    ]

    // The pet's permanent ID survives renames and reordering. Vary pitch
    // only for synthesized defaults, never for the user's own recording.
    static func personal(id: String, name: String, dog: Bool) -> VoicePet {
        if id == "gecko" { return VoicePet(id: "pet-" + id, name: name, preset: "gecko", rate: 1) }
        let seed = id.utf8.reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 }
        let preset = (dog ? ["woof","dog"] : ["cat","mew"])[Int(seed % 2)]
        let rate = 0.91 + Double(seed >> 1) / Double(UInt32.max >> 1) * 0.18
        return VoicePet(id: "pet-" + id, name: name, preset: preset, rate: rate)
    }
}

// AVAudioPlayer.play() starts the output device synchronously. Keep device
// startup off the main thread even when Core Audio takes seconds to respond.
final class VoicePlayback {
    private static let queue = DispatchQueue(label: "paw.voice.output", qos: .userInitiated)
    private var startup: DispatchWorkItem?
    private var audio: AVAudioPlayer?
    let duration: Double
    var isPlaying: Bool { startup != nil || audio?.isPlaying == true }
    var progress: Double { (audio?.currentTime ?? 0) / duration }

    init?(data: Data, failed: (() -> Void)?) {
        duration = VoiceTake.duration(of: data)
        guard duration > 0 else { return nil }
        let work = DispatchWorkItem { [weak self] in
            let output = try? AVAudioPlayer(data: data)
            let started = output?.play() == true
            DispatchQueue.main.async { [weak self] in
                guard let self, self.startup != nil else {
                    if started { Self.queue.async { output?.stop() } }
                    return
                }
                self.startup = nil
                if started { self.audio = output }
                else { failed?() }
            }
        }
        startup = work
        Self.queue.async(execute: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.startup != nil else { return }
            self.stop()
            failed?()
        }
    }

    func stop() {
        startup?.cancel()
        startup = nil
        if let output = audio {
            audio = nil
            Self.queue.async { output.stop() }
        }
    }
}

final class VoiceLibrary {
    private let root: URL
    private let stock: URL
    private var cache = [String: Data]()
    private(set) var player: VoicePlayback?

    init(root: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("爪爪/Voices", isDirectory: true),
         stock: URL = Bundle.main.resourceURL!.appendingPathComponent("Voices", isDirectory: true)) {
        self.root = root
        self.stock = stock
    }

    private func file(_ pet: VoicePet) -> URL {
        root.appendingPathComponent(pet.id.replacingOccurrences(of: "/", with: "_") + ".wav")
    }

    private func read(_ url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Int(PAW_VOICE_MAX_BYTES)+1),
              VoiceTake.isValid(data) else { return nil }
        return data
    }

    func recording(_ pet: VoicePet) -> Data? {
        if let data = cache[pet.id] { return data }
        guard let data = read(file(pet)) else { return nil }
        cache[pet.id] = data
        return data
    }

    func original(_ pet: VoicePet) -> Data? {
        if let data = cache["default-" + pet.id] { return data }
        guard var data = read(stock.appendingPathComponent(pet.preset + ".wav")) else { return nil }
        if pet.rate != 1 {
            // A WAV's sample rate changes both pitch and duration. Keep
            // every sample, and leave user recordings at their native pitch.
            let rate = UInt32((pet.rate * Double(PAW_VOICE_RATE)).rounded())
            for (offset, value) in [(24, rate), (28, rate * 2)] {
                withUnsafeBytes(of: value.littleEndian) { data.replaceSubrange(offset..<offset+4, with: $0) }
            }
        }
        cache["default-" + pet.id] = data
        return data
    }

    func invalidate(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        stop()
        for id in ids {
            cache.removeValue(forKey: "pet-" + id)
            cache.removeValue(forKey: "default-pet-" + id)
        }
    }

    func sound(_ pet: VoicePet) -> Data? { recording(pet) ?? original(pet) }

    func save(_ data: Data, for pet: VoicePet) throws {
        guard VoiceTake.isValid(data) else { throw VoiceImport.format }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try data.write(to: file(pet), options: .atomic)
            cache[pet.id] = data
        } catch { throw VoiceImport.storage }
    }

    func restore(_ pet: VoicePet) throws {
        let path = file(pet)
        if FileManager.default.fileExists(atPath: path.path) {
            do { try FileManager.default.removeItem(at: path) }
            catch { throw VoiceImport.storage }
        }
        cache.removeValue(forKey: pet.id)
        cache.removeValue(forKey: "default-" + pet.id)
    }

    func stop() {
        player?.stop()
        player = nil
    }

    @discardableResult
    func play(_ data: Data?, failed: (() -> Void)? = nil) -> Bool {
        stop()
        guard let data else { return false }
        player = VoicePlayback(data: data, failed: failed)
        return player != nil
    }
}
