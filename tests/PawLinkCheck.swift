import AppKit
import WebKit

let prefs = UserDefaults(suiteName: "LinkCheck-" + UUID().uuidString)!

@main
@MainActor
final class PawLinkCheck: NSObject, WKNavigationDelegate {
    private let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
    private let fm = FileManager.default
    private let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    private let site = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
    private let host = URL(string: CommandLine.arguments[2])!
    private var loaded = false
    private var finished = false

    static func main() {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        let check = PawLinkCheck()
        Task {
            do { try await check.run() }
            catch { fatalError("Pet link check failed: \(error)") }
            check.finished = true
        }
        let deadline = Date().addingTimeInterval(80)
        while !check.finished && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.04))
        }
        precondition(check.finished, "Link test timeout")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }

    private func open(_ url: URL) async throws {
        web.navigationDelegate = self
        loaded = false
        if url.isFileURL { web.loadFileURL(url, allowingReadAccessTo: site) }
        else { web.load(URLRequest(url: url)) }
        for _ in 0..<200 where !loaded { try await Task.sleep(for: .milliseconds(50)) }
        precondition(loaded, "WebView load failed")
    }

    private func expect(_ code: String) async throws {
        let result = try await web.callAsyncJavaScript(code, arguments: [:], in: nil, contentWorld: .page)
        precondition(result as? String == "ok", "WebView: \(String(describing: result))")
    }

    private func run() async throws {
        let templates = root.appendingPathComponent("integrations/portable")
        let frames = ["", "-motion", "-hunt", "-flow", "-between"].flatMap { suffix -> [CGImage] in
            let url = root.appendingPathComponent("work/Portraits/liu\(suffix).png")
            let sheet = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
            return (0..<12).map { i in
                sheet.cropping(to: CGRect(x: i % 4 * 320, y: i / 4 * 320, width: 320, height: 320))!
            }
        }
        let folder = try PawLinkRecord.project(site.path)
        let link = PawLinkRecord(memberID: "builtin-1", destination: folder)
        let restored = try JSONDecoder().decode(PawLinkRecord.self, from: JSONEncoder().encode(link))
        precondition(restored == link && restored.base == "/\(link.id)/" && restored.webView == "/\(link.id)/pet.html")
        let localID = UUID()
        let painted = PawCustomAction(name: "送花", beats: [.init(frame:61, ms:200), .init(frame:72, ms:400)], sheet: localID)
        let original = try PawPortablePet.artworkJSON(name: "66", frames: frames, actions: [], drawings: [:], paw: nil)
        let modified = try PawPortablePet.artworkJSON(name: "66</script>", frames: frames,
            actions: [painted, .highFive], drawings: [localID: Array(frames.suffix(12))], paw: nil)
        let first = try PawLinkPackage.make(id: link.id, artwork: original, templates: templates)
        let again = try PawLinkPackage.make(id: link.id, artwork: original, templates: templates)
        let next = try PawLinkPackage.make(id: link.id, artwork: modified, templates: templates)
        precondition(first.revision == again.revision && next.revision != first.revision)
        let body = String(decoding: next.files["paw.js"]!, as: UTF8.self)
        precondition(!body.contains(localID.uuidString) && !body.contains(link.memberID) && !body.contains("</script>"))
        precondition(!body.contains("/*PAW_DATA*/") && !body.contains(site.path))
        try link.install(first)
        let dir = link.folder!
        let contents = try fm.contentsOfDirectory(atPath: dir.path)
        precondition(Set(contents) == Set(PawLinkPackage.paths))
        let page = site.appendingPathComponent("demo.html")
        try "<!doctype html><meta charset=utf-8><body><h1>Demo</h1></body>".write(to: page, atomically: true, encoding: .utf8)
        let pending = try link.prepareEmbed(in: page)
        try "<body>Updated</body>".write(to: page, atomically: true, encoding: .utf8)
        do { try pending.apply(); fatalError("clobbered an edit") } catch PawLinkError.html {}
        try pending.original.write(to: page, options: .atomic)
        try link.prepareEmbed(in: page).apply()
        try link.prepareEmbed(in: page).apply()
        let html = try String(contentsOf: page, encoding: .utf8)
        precondition(html.components(separatedBy: "/paw.js").count == 2 && html.contains("<h1>Demo</h1>"))
        let extra = dir.appendingPathComponent("keep.txt")
        try "keep".write(to: extra, atomically: true, encoding: .utf8)
        try restored.install(again)
        let other = PawLinkRecord(memberID: "builtin-0", destination: folder)
        precondition(other.id != link.id)
        do { _ = try other.prepareEmbed(in: page); fatalError("replaced a live pet") } catch PawLinkError.html {}
        do { try other.install(first); fatalError("mixed two pets") } catch PawLinkError.directory {}
        try fm.createSymbolicLink(at: other.folder!, withDestinationURL: dir)
        let second = try PawLinkPackage.make(id: other.id, artwork: modified, templates: templates)
        do { try other.install(second); fatalError("followed a symbolic link") } catch {}
        try fm.removeItem(at: other.folder!)
        try fm.createDirectory(at: other.folder!, withIntermediateDirectories: false)
        do { try other.install(second); fatalError("overwrote another directory") } catch PawLinkError.changed {}
        print("Stable ID, private data boundary, HTML insertion and owned-folder checks OK")
        try testPages(artwork: original, templates: templates)

        try await open(dir.appendingPathComponent("pet.html"))
        try await expect("""
            await PawPet.ready;
            if (PawPet.name !== '66' || PawPet.frameCount !== 60 || await PawPet.sync()) return 'offline';
            if (!document.querySelector('#pet > div')?.shadowRoot?.querySelector('canvas')) return 'canvas';
            return 'ok';
            """)
        try await open(host.appendingPathComponent("demo.html"))
        print("Loaded the linked HTML page in WebKit")
        try await expect("""
            await PawPet.ready;
            await PawPet.sync();
            window.handle = PawPet;
            const script = document.createElement('script');
            script.src = document.querySelector('script[src]').src;
            await new Promise((resolve,reject) => {
                script.onload = resolve; script.onerror = reject; document.body.append(script);
            });
            await PawPet.sync();
            if (window.handle !== PawPet || !PawPet.mounted) return 'duplicate script';
            window.events = 0;
            window.addEventListener('pawpet:sync', () => events++);
            if (PawPet.revision !== '\(first.revision)' || PawPet.customActions.length) return 'initial';
            Object.defineProperty(document, 'modelContext', {configurable:true, value:{
              registerTool(tool,{signal}) { window.registered = tool; signal.addEventListener('abort', () => window.registered = null); }
            }});
            if (!await PawPet.connectAI()) return 'AI';
            return 'ok';
            """)
        // A deployment in progress, or untrusted HTML instead of the new payload.
        try next.files["version.json"]!.write(to: dir.appendingPathComponent("version.json"), options: .atomic)
        try "window.injected = true;".write(to: dir.appendingPathComponent("paw.js"), atomically: true, encoding: .utf8)
        try await expect("""
            if (await handle.sync() || window.injected || handle.name !== '66' || events) return 'bad deploy';
            return 'ok';
            """)
        try restored.install(next)
        try await expect("""
            await Promise.all([handle.sync(),handle.sync(),handle.sync()]);
            if (handle !== PawPet || handle.name !== '66</script>' || handle.frameCount !== 72) return 'stale';
            if (events !== 1 || handle.revision !== '\(next.revision)' || await handle.sync()) return 'revision';
            if (!registered?.description.includes('送花')) return 'AI lost';
            if (document.querySelectorAll('body > div').length !== 1) return 'duplicate';
            const played = handle.act('送花'); handle.stop();
            if (await played) return 'cancel';
            return 'ok';
            """)
        try link.install(first)
        print("Updated the existing WebKit handle, simulating return to the foreground")
        try await expect("""
            Object.defineProperty(document, "hidden", {configurable:true, value:false});
            return await new Promise(resolve => {
                window.addEventListener('pawpet:sync', () => {
                    resolve(events === 2 && handle.name === '66' ? 'ok' : 'automatic update');
                }, {once:true});
                document.dispatchEvent(new Event('visibilitychange'));
                setTimeout(() => resolve('sync timed out'), 8000);
            });
            """)
        try link.install(.withdrawn(id: link.id))
        try await expect("""
            await handle.sync();
            if (document.querySelector('body > div') || registered || await handle.sync()) return 'withdraw';
            return 'ok';
            """)
        let saved = try String(contentsOf: extra, encoding: .utf8)
        precondition(saved == "keep" && fm.fileExists(atPath: page.path))
        let replacement = try other.prepareEmbed(in: page)
        precondition(String(decoding: replacement.result, as: UTF8.self).contains(other.id + "/paw.js"))
        print("66 · offline WebView, loopback HTTP, live updates, AI, failure recovery and withdrawal OK")
    }

    private func testPages(artwork: String, templates: URL) throws {
        typealias Object = PawPages.Object
        var record = PawLinkRecord(memberID: "builtin-1", destination: .pages("owner"))
        let id = record.id
        let root = "repos/owner/\(id)"
        let url = "https://owner.github.io/\(id)/"
        var account = "owner", repoID = 42, enabled = false, creates = 0, pushes = 0
        var latest = "previous", status = "built"
        var address = url, omitHosting = false, rebuilds = 0
        var uploaded = [String: String]()
        let pages = PawPages { method, path, body in
            switch (method, path) {
            case ("GET", "user"): return ["login": account]
            case ("POST", "user/repos"):
                precondition(body?["name"] as? String == id && body?["private"] as? Bool == false)
                creates += 1
                return ["id": repoID, "full_name": "owner/\(id)"]
            case ("GET", root):
                var repo: Object = ["id": repoID, "full_name": "owner/\(id)", "private": false, "default_branch": "main"]
                if !omitHosting { repo["has_pages"] = enabled }
                return repo
            case ("GET", root + "/git/ref/heads/main"): return ["object": ["sha": "abc"]]
            case ("GET", root + "/git/commits/abc"): return ["tree": ["sha": "initial"]]
            case ("GET", root + "/git/trees/initial"): return ["tree": [["type": "blob", "path": "README.md"]], "truncated": false]
            case ("POST", root + "/git/trees"):
                precondition(body?["base_tree"] as? String == "initial")
                let entries = body?["tree"] as! [Object]
                let files = Dictionary(uniqueKeysWithValues: entries.map { ($0["path"] as! String, $0["content"] as! String) })
                precondition(Set(files.keys) == Set(PawLinkPackage.paths + [".nojekyll"]))
                let unchanged = files == uploaded
                uploaded = files
                return ["sha": unchanged ? "initial" : "next"]
            case ("POST", root + "/git/commits"):
                precondition(body?["parents"] as? [String] == ["abc"])
                return ["sha": "new"]
            case ("PATCH", root + "/git/refs/heads/main"):
                precondition(body?["force"] as? Bool == false)
                pushes += 1
                return [:]
            case ("POST", root + "/pages"):
                precondition(!enabled && body?["source"] as? [String: String] == ["branch": "main", "path": "/"])
                enabled = true
                return ["html_url": url]
            case ("GET", root + "/pages"):
                return ["html_url": address, "source": ["branch": "main", "path": "/"], "build_type": "legacy", "status": status]
            case ("POST", root + "/pages/builds"):
                rebuilds += 1
                return [:]
            case ("GET", root + "/pages/builds/latest"):
                return ["commit": latest, "status": status]
            default: fatalError("Unexpected request \(method) \(path)")
            }
        }
        let package = try PawLinkPackage.make(id: id, artwork: artwork, templates: templates)
        record.repositoryID = try pages.provision(record)
        let submission = try pages.publish(package, for: record)
        record.pagesURL = submission.url
        record.pagesCommit = submission.commit
        let oldBuild = try pages.build(record)
        latest = submission.commit
        let deployed = try pages.build(record)
        status = "errored"
        let failed = try pages.build(record)
        precondition(oldBuild == .pending && deployed == .built && failed == .failed)
        let retry = try pages.publish(package, for: record)
        precondition(record.pagesURL == url && retry.url == url && pushes == 1 && creates == 1)
        precondition(uploaded["paw.js"]!.contains("base64") && record.webView == url + "pet.html")
        account = "another"
        do { _ = try pages.publish(package, for: record); fatalError("wrong account") } catch PawLinkError.account {}
        account = "owner"
        repoID += 1
        do { _ = try pages.publish(package, for: record); fatalError("changed repository") } catch PawLinkError.changed {}
        repoID -= 1
        let blank = PawLinkPackage.withdrawn(id: id)
        omitHosting = true
        do { _ = try pages.publish(blank, for: record); fatalError("unknown hosting") } catch PawLinkError.remote {}
        omitHosting = false
        enabled = false
        do { _ = try pages.publish(blank, for: record); fatalError("missing site") } catch PawLinkError.changed {}
        enabled = true
        address = "https://other.github.io/\(id)/"
        do { _ = try pages.publish(blank, for: record); fatalError("changed site") } catch PawLinkError.changed {}
        precondition(pushes == 1 && uploaded["paw.js"]!.contains("base64"))
        address = url
        let withdrawn = try pages.publish(blank, for: record)
        precondition(withdrawn.url == url && withdrawn.commit == "new")
        let beforeRetry = rebuilds
        _ = try pages.publish(blank, for: record)
        precondition(rebuilds == beforeRetry + 1)
        precondition(pushes == 2 && !uploaded["paw.js"]!.contains("base64") && uploaded["version.json"]!.contains("revoked"))
        print("Offline Pages API fixture · provision, publish, retry, identity checks and withdrawal OK")
    }
}
