import AppKit

enum Pet { case bai, liu }
enum Portraits {
    static let outlined = false
    static func outlineImage(_ image: CGImage) -> CGImage { image }
}
@MainActor final class AppState {
    let maker = PetMakerModel()
    var showMaker = false
}
let prefs = UserDefaults(suiteName: "MakerCheck-" + UUID().uuidString)!

private func check(_ condition: Bool, _ message: String, line: UInt = #line) {
    guard condition else {
        fputs("PetMaker.swift:\(line) \(message)\n", stderr)
        exit(1)
    }
}

private final class ImageService: URLProtocol {
    enum Mode { case edits, interrupted, pending, denied, forbidden, missing, invalidHost, expired, drawing, drawingMart }
    private static let lock = NSLock()
    private static var mode = Mode.edits
    private static var sheets = [Data]()
    private static var sent = 0
    private static var polls = 0
    private static var downloads = 0
    static var counts: (Int, Int, Int) { lock.withLock { (sent, polls, downloads) } }

    static func configure(_ mode: Mode, _ sheets: [Data]) {
        lock.withLock {
            self.mode = mode
            self.sheets = sheets
            sent = 0
            polls = 0
            downloads = 0
        }
    }

    private func body() -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { return data }
            data.append(buffer, count: count)
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    private func send(_ bytes: Data, mime: String, status: Int = 200) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": mime, "Cache-Control": "no-store"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: bytes)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func reply(_ object: [String: Any], status: Int = 200) {
        send(try! JSONSerialization.data(withJSONObject: object), mime: "application/json", status: status)
    }

    override func startLoading() {
        let url = request.url!
        let key = request.value(forHTTPHeaderField: "Authorization")
        let mode = Self.lock.withLock { Self.mode }
        if url.host == "getapib.org" || url.host == "cdn.example.test" {
            check(key == nil, "credential passed to the download host")
            let index = Int(url.deletingPathExtension().lastPathComponent)!
            let data = Self.lock.withLock { Self.downloads += 1; return Self.sheets[index] }
            send(data, mime: "image/png")
            return
        }
        check(key == "Bearer local-test-key", "missing API key")
        if request.httpMethod == "POST" {
            let index = Self.lock.withLock { let count = Self.sent; Self.sent += 1; return count }
            if mode == .denied || mode == .forbidden {
                reply(["error": "sensitive body"], status: mode == .denied ? 401 : 403)
                return
            }
            if mode == .drawing {
                let multipart = String(decoding: body(), as: UTF8.self)
                check(multipart.contains("接住星星") && multipart.contains("FOUR equal columns"), "free drawing prompt")
                check(multipart.components(separatedBy: "name=\"image[]\"").count == 2 &&
                      !multipart.contains(".jpg") && !multipart.contains("reference-"), "only a rendered reference")
                reply(["data": [["b64_json": Self.sheets[0].base64EncodedString()]]])
                return
            }
            if mode == .edits {
                check(url.absoluteString == "https://images.example.test/v1/images/edits", "wrong edits URL")
                let multipart = String(decoding: body(), as: UTF8.self)
                for field in ["prompt", "model", "background", "output_format", "size", "image[]"] {
                    check(multipart.contains("name=\"\(field)\""), "missing multipart field \(field)")
                }
                check(multipart.contains("guide.png") && multipart.contains("reference-01.jpg"), "missing images")
                if index.isMultiple(of: 2) {
                    reply(["data": [["b64_json": Self.sheets[index].base64EncodedString()]]])
                } else {
                    reply(["images": [["url": "https://cdn.example.test/\(index).png"]]])
                }
                return
            }
            check(url.absoluteString == PetMakerConfiguration.apiMart.endpoint, "wrong APIMart endpoint")
            let json = try! JSONSerialization.jsonObject(with: body()) as! [String: Any]
            check(json["model"] as? String == "gpt-image-2.6-sunburst" && json["size"] as? String == "1536x1152" &&
                  json["quality"] as? String == "high" && json["background"] as? String == "transparent" &&
                  json["output_format"] as? String == "png" && json["n"] as? Int == 1, "APIMart format")
            let images = json["image_urls"] as! [String]
            if mode == .drawingMart {
                check(images.count == 1 && images[0].hasPrefix("data:image/png;base64,"), "one reference")
                check((json["prompt"] as? String)?.contains("接住星星") == true, "missing action")
                reply(["code": 0, "data": [["task_id": "task-\(index)"]]])
                return
            }
            check(images.count == 3 && images[0].hasPrefix("data:image/png;base64,") &&
                  images.dropFirst().allSatisfy { $0.hasPrefix("data:image/jpeg;base64,") }, "wrong input order")
            check((json["prompt"] as? String)?.contains("4 columns and 3 rows") == true, "missing grid prompt")
            reply(["code": 0, "data": [["task_id": "task-\(index)"]]])
        } else {
            check(url.host == "api.apimart.ai" && url.path.hasPrefix("/v1/tasks/task-") && url.query == "language=zh", "poll URL")
            let index = Int(url.lastPathComponent.split(separator: "-").last!)!
            let polls = Self.lock.withLock { Self.polls += 1; return Self.polls }
            if mode == .interrupted && polls == 2 {
                client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
                return
            }
            if mode == .missing { reply(["code": 404], status: 404); return }
            if mode == .pending || mode == .expired {
                reply(["data": ["status": mode == .pending ? "processing" : "expired"]])
                return
            }
            let host = mode == .invalidHost ? "apimart.ai.example.test" : "getapib.org"
            reply(["code": 0, "data": ["status": "completed",
                                       "result": ["images": [["url": ["https://\(host)/\(index).png"]]]]]])
        }
    }
}

@main @MainActor private enum MakerCheck {
    static let portraits = URL(fileURLWithPath: CommandLine.arguments.last!, isDirectory: true)
    static let edits = PetMakerConfiguration(endpoint: "https://images.example.test/v1/images/edits",
                                             model: "gpt-image-1", size: "1536x1024")

    static func sheet(_ group: Int) -> Data {
        let context = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for index in 0..<12 {
            context.setFillColor(red: CGFloat(group + 1) / 5, green: CGFloat(index + 1) / 13, blue: 0.5, alpha: 1)
            if group == 4 {
                context.fill(CGRect(x: index % 4 * 200 + 20, y: index / 4 * 200 + 16, width: 160, height: 55 + index * 6))
            } else {
                context.fillEllipse(in: CGRect(x: index % 4 * 200 + 34, y: index / 4 * 200 + 16, width: 130, height: 162))
            }
        }
        return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    }

    static func prepare(_ jpeg: Data, agent: Bool = false) async throws -> OpenPetMaker {
        let record = PetRecord(id: UUID().uuidString.lowercased(), name: "测试", dog: true)
        let job = PetMakerJob(record: record, photoCount: 2, agent: agent ? "Codex" : nil)
        let maker = OpenPetMaker(job: job, portraits: portraits)
        try await maker.prepare(photos: [jpeg, jpeg])
        try job.remember()
        return maker
    }

    static func api(_ settings: PetMakerConfiguration = .apiMart) throws -> PetMakerAPI {
        try PetMakerAPI(settings: settings, key: "local-test-key", protocols: [ImageService.self])
    }

    static func main() async throws {
        guard PetRecord.testing else { fatalError("use tests/pet-maker.sh") }
        defer { try? FileManager.default.removeItem(at: PetRecord.library) }
        let photo = try PhotoSource.Photo(portraits.appendingPathComponent("fan.png"))
        let source = CGImageSourceCreateWithData(photo.jpeg as CFData, nil)!
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [String: Any]
        check(properties[kCGImagePropertyGPSDictionary as String] == nil &&
              properties[kCGImagePropertyExifDictionary as String] == nil, "photo metadata")
        let sheets = (0..<4).map(sheet)
        try await checkReferencePhotos(sheets)
        try checkSettings()
        try await checkAPI(photo.jpeg, sheets)
        try await checkErrors(photo.jpeg, sheets)
        try await checkAgent(photo.jpeg, sheets)
        try await checkModel(photo.jpeg, sheets)
        try await checkPreview(sheets)
        try await checkRedraw(photo.jpeg, sheets)
        try await checkDrawings(sheets)
        print("Pet maker OK · API, recovery, cancellation, Agent, template rejection, 48 frames")
    }

    static func checkReferencePhotos(_ sheets: [Data]) async throws {
        let files = FileManager.default
        let model = PetMakerModel()
        check(PetMakerModel.agreedSpecies([nil, false]) == false &&
              PetMakerModel.agreedSpecies([false, nil]) == false &&
              PetMakerModel.agreedSpecies([true, nil, true]) == true, "species depends on order")
        check(PetMakerModel.agreedSpecies([nil, nil]) == nil &&
              PetMakerModel.agreedSpecies([true, false]) == nil, "ambiguous species preselected")
        check(model.dog == nil && model.requirement(name: "", authorized: false) == .photos, "fresh project defaults")
        model.choose([portraits.appendingPathComponent("fan.png")])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        guard let first = model.photos.first else { fatalError("missing reference photo") }
        check(model.requirement(name: "  ", authorized: false) == .name, "missing name hint")
        model.dog = nil
        check(model.requirement(name: "饭团", authorized: true) == .species, "missing species hint")
        model.start(name: "饭团", dog: model.dog, api: try api(edits))
        check(!model.running && model.job == nil && model.problem != nil, "started without species")
        model.dog = false
        check(model.requirement(name: "饭团", authorized: false) == .consent &&
              model.requirement(name: "饭团", authorized: true) == nil, "manual choice or permission")
        let square = CGContext(data: nil, width: 320, height: 320, bitsPerComponent: 8, bytesPerRow: 1280,
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let blank = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        defer { try? files.removeItem(at: blank) }
        try NSBitmapImageRep(cgImage: square.makeImage()!).representation(using: .png, properties: [:])!.write(to: blank)
        check((try? PhotoSource.Photo(blank)) == nil, "transparent reference accepted")
        model.choose([portraits.appendingPathComponent("missing.jpg")])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.photos.first?.id == first.id && model.problem != nil, "invalid replacement discarded previous photo")
        check(model.dog == false, "failed selection changed the manual choice")
        square.setFillColor(gray: 0.5, alpha: 1)
        square.fill(CGRect(x: 0, y: 0, width: 320, height: 320))
        try NSBitmapImageRep(cgImage: square.makeImage()!).representation(using: .png, properties: [:])!.write(to: blank)
        model.choose([blank])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.photos.first?.id != first.id && model.dog == nil, "unknown photo used previous species")
        let sample = portraits.appendingPathComponent("fan.png")
        model.choose([blank, sample])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        model.dog = true
        model.choose([sample, blank])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.dog == true, "reordering the same photos lost the manual choice")
        check(await model.close() && model.photos.isEmpty, "reference cleanup")
        let record = PetRecord(id: UUID().uuidString.lowercased(), name: "团子", dog: false)
        check((try? record.install([first.jpeg])) == nil && PetRecord.list().isEmpty, "single image installed as a pet")
        try record.install(sheets)
        let renamed = try record.renamed("团团")
        check(PetRecord.list() == [renamed], "profile rename")
        check((try? record.checkedFolder()) == nil && (try? record.renamed("stale")) == nil, "stale profile changed")
        check(try renamed.checkedFolder() == renamed.folder, "current profile was rejected")
        let pet = try PhotoPet(renamed, sheets: renamed.sheets())
        check(try renamed.thumbnail()?.width == 320 && !pet.hasInbetweens, "gallery thumbnail")
        check(pet.frames.count == 48 && pet.frames.allSatisfy { $0.width == 320 && $0.height == 320 }, "48 artwork frames")
        check(try !PawActionFrames.reference(pet.frames).isEmpty, "drawing reference")
        let held = PetRecord.library.appendingPathComponent("held")
        try files.moveItem(at: renamed.checkedFolder(), to: held)
        try files.createSymbolicLink(at: renamed.folder, withDestinationURL: held)
        check((try? renamed.checkedFolder()) == nil && PetRecord.list().isEmpty, "linked profile allowed")
        try files.removeItem(at: renamed.folder)
        try files.removeItem(at: held)
        print("Reference selection, four-sheet install and profile rename OK")
    }

    static func checkPreview(_ sheets: [Data]) async throws {
        ImageService.configure(.edits, sheets)
        let model = PetMakerModel()
        let client = try api(edits)
        model.choose([portraits.appendingPathComponent("liu.png")])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        model.start(name: "小六", dog: false, api: client, previewFirst: true)
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.problem == nil && !model.installed && model.frames[0]?.count == 12, model.problem ?? "first preview")
        check(ImageService.counts.0 == 1 && model.frames.count == 1, "preview submitted more than one group")
        let pending = PetMakerJob.load()!
        check(pending.previewFirst == true && pending.apiSettings == edits, "lost original endpoint or preview choice")
        let saved = try String(contentsOf: PetMakerJob.current, encoding: .utf8)
        check(!saved.contains("local-test-key"), "credential in job")
        let restored = PetMakerModel()
        restored.restore()
        while restored.running { try await Task.sleep(for: .milliseconds(25)) }
        check(ImageService.counts.0 == 1 && restored.frames[0]?.count == 12 && !restored.installed, "automatic charge on reopen")
        let first = pending.output.appendingPathComponent(PetMakerJob.outputNames[0])
        let data = try Data(contentsOf: first)
        try FileManager.default.removeItem(at: first)
        restored.resume(api: client)
        while restored.running { try await Task.sleep(for: .milliseconds(25)) }
        check(ImageService.counts.0 == 1 && restored.frames.isEmpty && restored.problem != nil, "silent preview regeneration")
        try data.write(to: first)
        restored.resume()
        while restored.running { try await Task.sleep(for: .milliseconds(25)) }
        check(restored.frames[0]?.count == 12 && ImageService.counts.0 == 1, "recovered preview")
        restored.resume(api: client)
        while restored.running { try await Task.sleep(for: .milliseconds(25)) }
        check(restored.installed && restored.frames.count == 4 && ImageService.counts.0 == 4, "paid twice for the first group")
        check(await restored.close() && PetMakerJob.load() == nil, "preview completion")
        print("Preview-first OK · one request, offline restore, missing file blocked, three more only after confirmation")
    }

    static func checkRedraw(_ jpeg: Data, _ sheets: [Data]) async throws {
        func wait(_ model: PetMakerModel) async throws {
            while model.running { try await Task.sleep(for: .milliseconds(20)) }
        }
        let client = try api(edits), replacement = sheet(4)
        let model = PetMakerModel()
        model.choose([portraits.appendingPathComponent("fan.png")])
        try await wait(model)
        ImageService.configure(.edits, sheets)
        model.start(name: "团子", dog: false, api: client, previewFirst: true)
        try await wait(model)
        let job = model.job!
        let files = PetMakerJob.outputNames.map { job.output.appendingPathComponent($0) }
        ImageService.configure(.edits, [replacement])
        model.redraw(0, api: client)
        try await wait(model)
        check(model.candidate?.frames.count == 12 && model.frames.count == 1, model.problem ?? "no candidate")
        check(try PetRecord.readFile(files[0]) == sheets[0] && ImageService.counts.0 == 1, "premature replacement")
        model.resume(api: client)
        check(!model.running, "submitted more while candidate open")
        let recovered = PetMakerModel()
        recovered.restore()
        try await wait(recovered)
        check(recovered.candidate != nil && ImageService.counts.0 == 1, "lost candidate or resubmitted on restart")
        recovered.finishRedraw(accept: false)
        check(try PetRecord.readFile(files[0]) == sheets[0] && recovered.job?.redraw == nil, "discard changed original")
        ImageService.configure(.edits, Array(sheets.dropFirst()))
        recovered.resume(api: client)
        try await wait(recovered)
        check(try job.record.sheets() == sheets && ImageService.counts.0 == 3, "did not preserve first preview")
        for bad in [sheets[3], try Data(contentsOf: portraits.appendingPathComponent("fan.png")), Data("invalid".utf8)] {
            ImageService.configure(.edits, [bad])
            recovered.redraw(1, api: client)
            try await wait(recovered)
            check(recovered.problem != nil && recovered.candidate == nil, "invalid replacement accepted")
            check(try job.record.sheets() == sheets && ImageService.counts.0 == 1, "bad candidate changed installed pet")
        }
        ImageService.configure(.edits, [replacement])
        recovered.redraw(1, api: client)
        try await wait(recovered)
        let installed = PetMakerModel()
        installed.restore()
        try await wait(installed)
        check(installed.installed && installed.candidate != nil && ImageService.counts.0 == 1, "installed candidate recovery")
        try sheets[3].write(to: files[1], options: .atomic)
        installed.finishRedraw(accept: true)
        check(try installed.problem != nil && job.record.sheets() == sheets, "overwrote a changed file")
        try sheets[1].write(to: files[1], options: .atomic)
        installed.finishRedraw(accept: true)
        var expected = sheets
        expected[1] = replacement
        check(try job.record.sheets() == expected && files.map { try PetRecord.readFile($0) } == expected, "wrong group replaced")
        check(await installed.close() && PetMakerJob.load() == nil, "redraw cleanup")

        let pending = try await prepare(jpeg)
        try sheets[0].write(to: pending.job.output.appendingPathComponent(PetMakerJob.outputNames[0]))
        let first = PetMakerModel()
        first.restore()
        try await wait(first)
        let mart = try api()
        try pending.job.saveTask("task-1", index: 1, endpoint: mart.settings.endpoint)
        ImageService.configure(.interrupted, [sheets[0], replacement])
        first.redraw(0, api: mart)
        check(first.problem != nil && first.job?.redraw == nil && ImageService.counts.0 == 0, "stole pending ticket")
        try pending.job.clearTask()
        first.redraw(0, api: mart)
        try await wait(first)
        check(first.problem != nil && first.candidate == nil, "accepted exact duplicate")
        first.redraw(0, api: mart)
        try await wait(first)
        check(ImageService.counts == (2, 2, 1) && first.problem != nil, "missing interruption")
        let retry = PetMakerModel()
        retry.restore()
        try await wait(retry)
        retry.redraw(0, api: client)
        check(retry.problem != nil && ImageService.counts.0 == 2, "switched endpoint while polling")
        retry.redraw(0, api: mart)
        try await wait(retry)
        check(retry.candidate != nil && ImageService.counts == (2, 3, 2), "repaid on interrupted redraw")
        retry.finishRedraw(accept: true)
        check(try PetRecord.readFile(pending.job.output.appendingPathComponent("companion.png")) == replacement, "preview not replaced")
        check(await retry.close(), "could not close redraw")

        let stopped = try await prepare(jpeg)
        let original = stopped.job.output.appendingPathComponent(PetMakerJob.outputNames[0])
        try sheets[0].write(to: original)
        let cancelling = PetMakerModel()
        cancelling.restore()
        try await wait(cancelling)
        ImageService.configure(.pending, [replacement])
        cancelling.redraw(0, api: mart)
        for _ in 0..<500 where ImageService.counts.1 == 0 && cancelling.running {
            try await Task.sleep(for: .milliseconds(20))
        }
        check(ImageService.counts.1 > 0 && cancelling.running, "redraw never started")
        await cancelling.cancelRedraw()
        check(!cancelling.running && !cancelling.stopping && cancelling.job?.redraw == nil, "cancel did not return to preview")
        check(try PetRecord.readFile(original) == sheets[0] && cancelling.frames[0]?.count == 12, "cancel changed original")
        check(try stopped.job.checkTaskEndpoint(mart.settings.endpoint) == nil && PetMakerJob.load()?.redraw == nil, "stale redraw ticket")
        check(await cancelling.close(), "cancel cleanup")

        let agent = try await prepare(jpeg, agent: true)
        let outputs = PetMakerJob.outputNames.map { agent.job.output.appendingPathComponent($0) }
        for (file, bytes) in zip(outputs, sheets) { try bytes.write(to: file) }
        let manual = PetMakerModel()
        manual.restore()
        try await wait(manual)
        check(manual.installed, "agent project did not load")
        let requests = ImageService.counts
        manual.redraw(3)
        try await wait(manual)
        let edit = manual.job!.redraw!
        check(edit.index == 3 && manual.problem == nil && manual.candidate == nil, "failed to prepare single-group prompt")
        manual.redraw(3)
        try await wait(manual)
        check(manual.problem != nil && manual.candidate == nil, "missing agent result silently ignored")
        let draft = agent.job.folder.appendingPathComponent(edit.filename)
        try replacement.write(to: draft)
        manual.redraw(3)
        try await wait(manual)
        check(try manual.candidate != nil && agent.job.record.sheets() == sheets, "premature agent replacement")
        manual.finishRedraw(accept: true)
        expected = sheets
        expected[3] = replacement
        check(try agent.job.record.sheets() == expected && outputs.map { try PetRecord.readFile($0) } == expected, "agent overwrote another group")
        check(ImageService.counts == requests && !FileManager.default.fileExists(atPath: draft.path), "agent made API calls or kept accepted draft")
        check(await manual.close(), "agent redraw cleanup")
        print("Stop pending redraw, keep originals and replace a single Agent group offline OK")
        print("Single-group redraw, preview, discard, installed replacement, invalid files and interrupted polling OK")
    }

    static func checkDrawings(_ sheets: [Data]) async throws {
        let owner = "builtin-0"
        let frames = try sheets.flatMap(Atlas.decode)
        let output = sheet(4)
        let brief = try PawActionBrief(name: "星星", prompt: "接住星星", actions: [])
        let used = ["送你红心", "送你红心2", "送你红心4"].map { PawCustomAction(name: $0, beats: PawCustomAction.highFive.beats) }
        check(PawActionBrief.suggestedName("送你红心", actions: used) == "送你红心3", "repeated suggestion")
        let auto = try PawActionBrief(name: nil, prompt: "送你红心，眨眼", actions: used)
        check(auto.name == "送你红心3", "untitled drawing")
        check((try? PawActionBrief(name: "送你红心", prompt: "眨眼", actions: used)) == nil, "explicit name collision")
        let mock: [(ImageService.Mode, PetMakerConfiguration)] = [(.drawing, edits), (.drawingMart, .apiMart)]
        for (mode, endpoint) in mock {
            ImageService.configure(mode, [output])
            let generated = try await brief.generate(api: api(endpoint), poses: frames)
            check(ImageService.counts.0 == 1 && generated.frames.count == 12, "one drawing per request")
            let action = brief.timeline(generated)
            check(action.issue(frameCount: 48) == nil && !action.usesExtraFrames &&
                  action.beats.compactMap(\.paintedIndex) == Array(0..<12), "sheet-local frame mapping")
        }
        for bad in [Data("not an image".utf8), sheets[0], try PawActionFrames.reference(frames)] {
            check((try? PawActionFrames.decode(bad, originals: frames)) == nil, "accepted old or invalid art")
        }
        try await checkDrawingTools(frames, output)
        let agent = PawDrawingInbox(lookup: { pet in
            pet == "bai" ? .init(owner: owner, displayName: "小白", poses: frames) : nil
        }, installed: { pet, stored, name in pet == "bai" && stored == owner && name == "星星" })
        let request = PawDrawingRequest(pet: "bai", name: "星星", prompt: brief.description)
        check(agent.handle(.init(pet:"小白", prompt:"画画")).status == "failed", "requires exact id")
        let first = agent.handle(request)
        check(first.status == "drawing" && first.ticket?.count == 64 &&
              first.imagePrompt?.contains("接住星星") == true, "agent handoff")
        check(agent.handle(request).status == "failed", "concurrent drawing")
        let link = URL(fileURLWithPath: first.output!)
        let input = URL(fileURLWithPath: first.reference!)
        let reference = try Data(contentsOf: input)
        check(reference.starts(with:[137,80,78,71]) && reference != sheets[0], "identity only")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: input)
        func poll(_ ticket: String?) async throws -> PawDrawingReceipt {
            for _ in 0..<60 {
                let result = agent.handle(.init(ticket:ticket))
                if result.status != "drawing" { return result }
                try await Task.sleep(for: .milliseconds(80))
            }
            fatalError("drawing timeout")
        }
        let bad = try await poll(first.ticket)
        check(bad.status == "failed" && PawCustomAction.load(owner, from:prefs).isEmpty, "link rejected")
        let cancelled = agent.handle(request)
        let stopped = agent.handle(.init(ticket: cancelled.ticket, cancel: true))
        check(stopped.status == "cancelled" && !FileManager.default.fileExists(atPath: cancelled.reference!), "cleanup")
        let job = agent.handle(request)
        try output.write(to: URL(fileURLWithPath: job.output!), options: .atomic)
        try PawActionFrames.save([.highFive], owner: owner)
        let done = try await poll(job.ticket)
        check(done.status == "saved" && done.played == true && done.output == nil, "saved and played")
        let actions = PawCustomAction.load(owner, from: prefs)
        check(actions.map(\.name) == ["星星","击掌"], "agent lost an editor change")
        check(agent.handle(request).status == "failed", "overwrote existing name")
        let id = actions[0].sheet!
        check(PawActionFrames.load(id, owner: owner)?.frames.count == 12 &&
              PawActionFrames.load(id, owner: "builtin-1") == nil, "wrong pet drawing")
        var copy = actions[0]
        copy.name = "小星星"
        try PawActionFrames.save([copy], owner: owner)
        check(PawActionFrames.available(id, owner: owner), "copy lost source art")
        try PawActionFrames.save([], owner: owner)
        check(PawActionFrames.load(id, owner: owner) == nil, "removed sheet still available")
        let reset = agent.handle(request)
        agent.reset()
        check(agent.handle(.init(ticket:reset.ticket)).status == "expired" &&
              !FileManager.default.fileExists(atPath:reset.reference!), "reset left a drawing alive")
        print("AI actions OK · Edits + APIMart, Codex + Claude CLI fixtures, original rejection, agent handoff, cancellation, save + playback, isolation")
    }

    private static func checkDrawingTools(_ frames: [CGImage], _ result: Data) async throws {
        let brief = try PawActionBrief(name: "星星", prompt: "接住星星，眨眼。'$(touch injected)'", actions: [])
        for host in [PawAgentSetup.Host.codex, .claude] {
            let workspace = try PawActionWorkspace(poses: frames)
            defer { workspace.remove() }
            let fixture = workspace.folder.appendingPathComponent("fixture.png")
            try result.write(to: fixture)
            let executable = workspace.folder.appendingPathComponent(host == .codex ? "codex" : "claude")
            let script = """
            #!/bin/sh
            set -eu
            test -s reference.png
            case "$0" in
              */codex) test "$1" = exec && test "$4" = --image && test -s "$5" && test "$6" = --sandbox && test "$7" = workspace-write && test "$8" = - || exit 2 ;;
              */claude) test "$1" = -p && test "$2" = --no-session-persistence || exit 3 ;;
            esac
            grep -q '接住星星' || exit 4
            cp fixture.png action.png
            """
            try Data(script.utf8).write(to: executable)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
            let runtime = PetAgentRuntime(host: host, executable: executable)
            let image = try await workspace.run(runtime, brief: brief, poses: frames)
            check(image.frames.count == 12, "drawing CLI failed")
            check(!FileManager.default.fileExists(atPath: workspace.folder.appendingPathComponent("injected").path),
                  "drawing prompt executed")
            try FileManager.default.removeItem(at: workspace.output)
            try Data("#!/bin/sh\nexit 1\n".utf8).write(to: executable)
            do {
                _ = try await workspace.run(runtime, brief: brief, poses: frames)
                check(false, "empty CLI output accepted")
            } catch is PetFailure {}
        }
    }

    static func checkSettings() throws {
        for address in ["http://example.test/images/edits", "https://user:pass@example.test/images/edits",
                        "https://example.test/api?secret=oops", "https://example.test/#key"] {
            var form = edits
            form.endpoint = address
            check(form.url == nil, "unsafe API endpoint accepted")
        }
        check((try? edits.save(newKey: "")) == nil, "missing key accepted for remote host")
        _ = try edits.client(newKey: "temporary")
        check(PetMakerSecret.read(edits).isEmpty && PetMakerConfiguration.load() == .apiMart, "temporary key or settings saved")
        var local = edits
        local.endpoint = "http://127.0.0.1:8080/v1/images/edits"
        _ = try local.save(newKey: "")
        _ = try PetMakerConfiguration.apiMart.save(newKey: "  local-test-key\n")
        check(PetMakerConfiguration.load() == .apiMart && PetMakerSecret.read(.apiMart) == "local-test-key", "key round trip")
        check(PetMakerSecret.read(edits).isEmpty, "key reused on another endpoint")
        check((try? edits.save(newKey: "invalid\nheader")) == nil, "header injection")
        let key = PetMakerSecret.directory.appendingPathComponent("image-api-key")
        let files = FileManager.default
        for (url, expected) in [(key, 0o600), (PetMakerSecret.directory, 0o700)] {
            let mode = try files.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber
            check(mode?.intValue == expected, "wrong file mode")
        }
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: key.path)
        check(PetMakerSecret.read(.apiMart).isEmpty, "insecure key file accepted")
        try PetMakerSecret.save("", for: .apiMart)
        check(!files.fileExists(atPath: key.path), "key not removed")
        print("Photo cleanup, endpoint checks and key isolation OK")
    }

    static func checkAPI(_ jpeg: Data, _ sheets: [Data]) async throws {
        for mode in [ImageService.Mode.edits, .interrupted] {
            ImageService.configure(mode, sheets)
            let maker = try await prepare(jpeg)
            let client = try api(mode == .edits ? edits : .apiMart)
            if mode == .interrupted {
                do {
                    _ = try await maker.render(api: client) { _ in }
                    check(false, "interruption expected")
                } catch is URLError {}
                check(ImageService.counts == (2, 2, 1), "unexpected retry")
                check(try maker.job.taskID(index: 1, endpoint: client.settings.endpoint) == "task-1", "lost poll token")
                check(try maker.job.taskID(index: 1, endpoint: edits.endpoint) == nil, "task ID on different endpoint")
                do {
                    _ = try await maker.render(api: api(edits)) { _ in }
                    check(false, "overwrote a pending task at another endpoint")
                } catch is PetFailure {}
                check(ImageService.counts == (2, 2, 1), "changed endpoints with an outstanding request")
                check(PetMakerJob.load()?.record == maker.job.record, "lost pending job")
                check(try await !maker.render(api: nil) { _ in }, "partial installation")
                check(ImageService.counts == (2, 2, 1), "restore made a billable request")
            }
            let resumed = OpenPetMaker(job: PetMakerJob.load()!, portraits: portraits)
            check(try await resumed.render(api: client) { _ in }, "install failed")
            check(ImageService.counts == (mode == .edits ? (4, 0, 2) : (4, 5, 4)), "resubmitted a paid task")
            let record = maker.job.record
            check(PetRecord.list().contains(record), "missing companion")
            let pet = try PhotoPet(record, sheets: record.sheets())
            check(try record.sheets() == sheets && pet.frames.count == 48 && !pet.hasInbetweens, "wrong frames")
            PhotoPet.slots = [.bai: pet]
            check(PhotoPet.custom(for: .bai) === pet && PhotoPet.custom(for: .liu) == nil, "wrong roster identity")
            PhotoPet.slots = [:]
            try maker.job.forget()
        }
        print("Images Edits and APIMart OK · 4 submissions, 5 polls across restart, 4 unsigned downloads")
    }

    static func checkErrors(_ jpeg: Data, _ sheets: [Data]) async throws {
        let maker = try await prepare(jpeg)
        let client = try api()
        for (mode, message) in [(ImageService.Mode.denied, "401"), (.forbidden, "403"), (.expired, PawL10n.tr("失败", "failed")),
                                (.missing, PawL10n.tr("找不到", "not found")), (.invalidHost, PawL10n.tr("域名", "domain"))] {
            ImageService.configure(mode, sheets)
            do {
                _ = try await maker.render(api: client) { _ in }
                check(false, "expected failure")
            } catch let error as PetFailure {
                check(error.message.contains(message) && !error.message.contains("sensitive"), "wrong failure mapping")
            }
            check(ImageService.counts.0 == 1 && ImageService.counts.2 == 0, "provider error did not stop work")
        }
        try maker.job.forget()
        let pending = try await prepare(jpeg)
        ImageService.configure(.pending, sheets)
        let task = Task { try await pending.render(api: client) { _ in } }
        for _ in 0..<200 where ImageService.counts.1 == 0 { try await Task.sleep(for: .milliseconds(50)) }
        task.cancel()
        do { _ = try await task.value; check(false, "cancellation ignored") }
        catch is CancellationError {}
        check(ImageService.counts == (1, 1, 0) && !PetRecord.list().contains(pending.job.record), "late installation")
        try pending.job.forget()
        print("Authentication, permissions, rejected downloads, expired tasks and polling cancellation OK")
    }

    static func checkAgent(_ jpeg: Data, _ sheets: [Data]) async throws {
        let maker = try await prepare(jpeg, agent: true)
        let job = maker.job
        for filename in ["brief.json", "prompt.md", "README.md"] + job.references + job.templates {
            let data = try Data(contentsOf: job.folder.appendingPathComponent(filename))
            check(!data.isEmpty && data.range(of: Data("local-test-key".utf8)) == nil, "workspace leaked key or file missing")
        }
        let executable = job.folder.appendingPathComponent("Agent's tool")
        let script = """
        #!/bin/zsh -f
        [[ "$PWD" == "$PAW_JOB_DIR" && "$#" == 1 && -f "$PAW_BRIEF" ]] || exit 1
        printf '%s' "$1" > "$PAW_JOB_DIR/received"
        """
        try Data(script.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let runtime = PetAgentRuntime(host: .codex, executable: executable)
        let prompt = PetAgentLauncher.message(job: job.folder, prompts: job.instructions) + "\n'$(touch injection)'"
        let command = try PetAgentLauncher.writeCommand(runtime, job: job.folder, prompt: prompt)
        let process = Process()
        process.executableURL = command
        try process.run()
        process.waitUntilExit()
        check(process.terminationStatus == 0, "Agent launch")
        check(try Data(contentsOf: job.folder.appendingPathComponent("received")) == Data(prompt.utf8), "prompt changed")
        check(!FileManager.default.fileExists(atPath: job.folder.appendingPathComponent("injection").path), "shell injection")
        let runner = """
        #!/bin/zsh -f
        touch "$PAW_JOB_DIR/started"
        exec /bin/sleep 30
        """
        try Data(runner.utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let live = Process()
        live.executableURL = command
        try live.run()
        let started = job.folder.appendingPathComponent("started")
        for _ in 0..<60 where !FileManager.default.fileExists(atPath: started.path) {
            try await Task.sleep(for: .milliseconds(50))
        }
        check(live.isRunning && FileManager.default.fileExists(atPath: started.path), "Agent did not start")
        try job.stopAgent()
        for _ in 0..<60 where live.isRunning { try await Task.sleep(for: .milliseconds(50)) }
        if live.isRunning { live.terminate(); check(false, "Agent ignored cancellation") }
        check(live.terminationStatus == SIGTERM, "wrong Agent stop signal")
        try job.forget()
        let monitor = try await prepare(jpeg, agent: true)
        let files = PetMakerJob.outputNames.map { monitor.job.output.appendingPathComponent($0) }
        let template = try Data(contentsOf: portraits.appendingPathComponent("bai.png"))
        try template.write(to: files[0])
        try sheets[1].write(to: files[1])
        try sheets[1].write(to: files[2])
        try FileManager.default.createSymbolicLink(at: files[3], withDestinationURL: files[1])
        var rejected = Set<Int>()
        let task = Task {
            try await monitor.render(api: nil) { update in
                if case .invalid(let index, _) = update { rejected.insert(index) }
            }
        }
        for _ in 0..<200 where rejected.count < 3 { try await Task.sleep(for: .milliseconds(50)) }
        check(rejected == [0, 2, 3] && !PetRecord.list().contains(monitor.job.record), "accepted template, duplicate or symlink")
        for (file, data) in zip(files, sheets) {
            try FileManager.default.removeItem(at: file)
            try data.write(to: file, options: .atomic)
        }
        check(try await task.value && PetRecord.list().contains(monitor.job.record), "failed to install Agent results")
        try monitor.job.forget()
        print("Agent workspace, CLI arguments, live cancellation, template and duplicate rejection OK")
    }

    static func checkModel(_ jpeg: Data, _ sheets: [Data]) async throws {
        let maker = try await prepare(jpeg, agent: true)
        let model = PetMakerModel()
        model.restore()
        check(model.running && model.job?.record == maker.job.record, "job recovery")
        check(await model.close(), "cancel failed")
        check(!model.running && model.job == nil && PetMakerJob.load() == nil, "cancelled job resurrected")
        check(FileManager.default.fileExists(atPath: maker.job.folder.appendingPathComponent(".paw-cancel").path), "Agent stop flag")
        let selected = portraits.appendingPathComponent("liu.png")
        model.choose(Array(repeating: selected, count: 5))
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.photos.isEmpty && model.problem == PhotoSource.selectionHint, "too many photos")
        model.choose(Array(repeating: selected, count: 4))
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.photos.count == 4 && model.problem == nil, "maximum photo count")
        model.choose([selected])
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.photos.count == 1 && model.job == nil, "photo selection")
        ImageService.configure(.edits, sheets)
        model.start(name: "桌宠", dog: false, api: try api(edits))
        while model.running { try await Task.sleep(for: .milliseconds(25)) }
        check(model.problem == nil && model.installed && model.frames.count == 4, model.problem ?? "missing installed state")
        check(await model.close() && PetMakerJob.load() == nil, "finish workflow")
        print("Photo selection, progress model, recovery and Agent cancellation OK")
    }
}
