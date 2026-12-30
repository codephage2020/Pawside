import AppKit
import WebKit

let prefs = UserDefaults(suiteName: "PortableCheck-" + UUID().uuidString)!

@main
@MainActor
final class PawPortableCheck: NSObject, WKNavigationDelegate {
    private let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
    private let files = FileManager.default
    private let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    private var output: URL!
    private var count = 48
    private let name = "跳跳</script>🐾"
    private typealias Action = PawCustomAction

    static func main() throws {
        _ = NSApplication.shared
        let check = PawPortableCheck()
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try check.files.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? check.files.removeItem(at: temp) }
        try check.checkCustomActions()
        try check.prepare(temp)
        let timeout = Date().addingTimeInterval(30)
        while check.count <= 60 && Date() < timeout {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        precondition(check.count > 60, "WebView timeout")
        print("Portable pet export + WebView OK")
    }

    private func checkCustomActions() throws {
        let suite = "PawMotionCheck-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = Action.highFive
        precondition(Action.poses.count == 60 && a.duration == 1100)
        precondition(a.beats[a.index(at: 0.45)].cell == 3 && a.index(at: 1) == 4)
        let extra = Action(name: "转圈", beats: [.init(frame: 49, ms: 250), .init(frame: 60, ms: 250, mirror: true)])
        precondition(extra.beats.map(\.cell) == [50,61])
        precondition(extra.issue(frameCount: 48) != nil && extra.issue(frameCount: 60) == nil)
        precondition(Action.save([a,extra], for: "custom-first", to: defaults))
        precondition(Action.load("custom-first", from: defaults) == [a,extra])
        precondition(Action.load("custom-other", from: defaults).isEmpty)
        precondition(!Action.save([a,a], for: "custom-first", to: defaults))
        precondition(!Action.valid((0...24).map { Action(name:"击掌\($0)", beats:a.beats) }, frameCount:48))
        precondition(Action.load("custom-first", from: defaults) == [a,extra])
        precondition(Action.save([], for: "custom-first", to: defaults))
        precondition(Action.load("custom-first", from: defaults).isEmpty)
        for name in ["", " ", "__proto__", "prototype", "Constructor", "JUMP", "打盹", "custom", "a\nb", "hi()", "</script>", String(repeating:"字", count:17)] {
            precondition(Action(name:name, beats:a.beats).issue(frameCount:60) != nil)
        }
        let data = try JSONEncoder().encode(extra)
        let parsed = try Action.parse("```json\n" + String(decoding: data, as: UTF8.self) + "\n```", frameCount: 60)
        precondition(parsed == extra)
        for value in [#"{"name":"吃饭","beats":[{"frame":0,"ms":500}]}"#,
                      #"{"name":"吃饭","beats":[{"frame":1,"ms":399}]}"#,
                      #"{"name":"吃饭","beats":[{"frame":61,"ms":500}]}"#,
                      #"{"name":"吃饭","beats":[{"frame":1,"ms":9223372036854775807},{"frame":1,"ms":50}]}"#,
                      #"{"name":"吃饭","beats":[{"frame":1,"ms":500,"html":"<b>"}]}"#,
                      #"{"name":"吃饭","beats":[{"frame":1,"ms":500}],"command":"run"}"#,
                      #"{"name":"吃饭","beats":[]}"#,String(repeating: "x", count:16385)] {
            precondition((try? Action.parse(value, frameCount: 60)) == nil)
        }
        print("Custom action storage, isolation, frame mapping, AI input and limits OK")
    }

    private func prepare(_ temp: URL) throws {
        let frames = ["", "-motion", "-hunt", "-flow", "-between"].flatMap { suffix -> [CGImage] in
            let url = root.appendingPathComponent("work/Portraits/bai\(suffix).png")
            let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
            let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            return (0..<12).map { i in
                sheet.cropping(to: CGRect(x: i % 4 * 320, y: i / 4 * 320, width: 320, height: 320))!
            }
        }
        let pawURL = root.appendingPathComponent("work/Portraits/bai-paw.png")
        let paw = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(pawURL as CFURL, nil)!, 0, nil)!
        let localID = UUID()
        let painted = Action(name: "送花", beats: [.init(frame:61, ms:200), .init(frame:72, ms:400, mirror:true),
                                                  .init(frame:1, ms:150)], sheet:localID)
        func export(_ n: Int, missing: Bool = false, actions: [Action] = [], includeArt: Bool = true) throws -> URL {
            try PawPortablePet.export(name: name, frames: Array(frames.prefix(n)), actions: actions,
                drawings: includeArt ? [localID:Array(frames.suffix(12))] : [:], paw: paw, into: temp,
                templates: root.appendingPathComponent("integrations/portable"),
                meadow: missing ? nil : root.appendingPathComponent("work/Meadow/Day.png"))
        }
        do { _ = try export(47); fatalError("invalid frame count") }
        catch PawPortablePet.Failure.frames {}
        do { _ = try export(48, actions: [painted], includeArt: false); fatalError("missing generated art") }
        catch PawPortablePet.Failure.actions {}
        do { _ = try export(48, actions: [.init(name: "转圈", beats: [.init(frame: 49, ms: 400)])]); fatalError("missing art") }
        catch PawPortablePet.Failure.actions {}
        do { _ = try export(48, missing: true); fatalError("missing resource") }
        catch PawPortablePet.Failure.resources {}
        let partial = try files.contentsOfDirectory(atPath: temp.path)
        precondition(partial.isEmpty)
        for n in [48, 60] {
            let url = try export(n, actions: [.highFive, .init(name: "左右看", beats: [
                .init(frame:n, ms:150), .init(frame:n, ms:450, mirror:true), .init(frame:1, ms:200)
            ]), painted])
            precondition(url.lastPathComponent == (n == 48 ? "PawPet" : "PawPet 2"))
            let contents = try files.contentsOfDirectory(atPath: url.path)
            precondition(Set(contents) == ["paw.js","index.html","pet.html","meadow.png","README.md"])
            let js = try String(contentsOf: url.appendingPathComponent("paw.js"), encoding: .utf8)
            precondition(!js.contains("</script>") && !js.contains(root.path) && !js.contains("/*PAW_ASSET*/") &&
                         !js.contains(localID.uuidString))
        }
        output = temp
        web.navigationDelegate = self
        load()
    }

    private func load() {
        let dir = output.appendingPathComponent(count == 48 ? "PawPet" : "PawPet 2")
        web.loadFileURL(dir.appendingPathComponent(count == 48 ? "pet.html" : "index.html"), allowingReadAccessTo: dir)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do {
                // Detached WebViews can suspend animation frames. Drive one frame at a time.
                let result = try await webView.callAsyncJavaScript(#"""
                const pet = window.PawPet;
                await pet.ready;
                pet.stop();
                if (pet.frameCount !== count+12 || pet.name !== name || pet.actions.length !== 17) return "metadata";
                if (pet.customActions.join(",") !== "击掌,左右看,送花" || pet.labels["击掌"] !== "击掌" ||
                    !pet.tool.inputSchema.properties.steps.items.properties.action.enum.includes("左右看")) return "custom tool";
                const host = document.querySelector("#pet > div");
                const bubble = host.shadowRoot.querySelector("[role=status]");
                const canvas = host.shadowRoot.querySelector("canvas");
                const mark = () => document.querySelector("[data-paw-pointer]");
                const old = pet.pointAt({x:32,y:41});
                const next = pet.pointAt({x:120,y:120},"paw");
                if (await old || !await next || mark()?.dataset.pawPointer !== "paw") return "pointer superseded";
                const overlay = mark();
                if (getComputedStyle(overlay).pointerEvents !== "none" || !overlay.inert ||
                    overlay.getBoundingClientRect().x !== 46 || overlay.getBoundingClientRect().y !== 46 ||
                    overlay.getContext("2d").getImageData(148,148,1,1).data[3] === 0) return "paw placement";
                for (const bad of [null,"#send",{x:NaN,y:22},{x:-1,y:0},{x:innerWidth,y:0},{x:3,y:4,click:true}]) {
                  try { await pet.pointAt(bad); return "invalid target accepted"; } catch {}
                }
                if (mark() !== overlay || pet.pointerTool.name !== "point_pet") return "invalid interrupted pointer";
                document.dispatchEvent(new Event("scroll"));
                if (mark() !== overlay) return "late scroll notification";
                await pet.pointAt({x:0,y:0});
                if (overlay.isConnected || mark()?.dataset.pawPointer !== "pet") return "replace pointer";
                pet.stop();
                if (mark()) return "clear pointer";
                if (!document.modelContext) {
                  const tools = new Map();
                  let fail = false;
                  Object.defineProperty(document,"modelContext",{configurable:true, value:{
                    registerTool(tool, {signal}) {
                      if (fail && tool.name === "point_pet") throw new Error("fixture");
                      tools.set(tool.name,tool);
                      signal.addEventListener("abort", () => tools.delete(tool.name), {once:true});
                    }
                  }});
                  const pending = pet.connectAI({pointer:"paw"});
                  pet.disconnectAI();
                  if (await pending || tools.size) return "cancel during registration";
                  if (!await pet.connectAI() || tools.has("point_pet")) return "pointer opt-in";
                  const target = document.createElement("button");
                  target.style.cssText = "position:fixed;top:50px;left:50px;width:60px;height:60px";
                  document.body.append(target);
                  let clicks = 0;
                  target.onclick = () => clicks++;
                  const opts = {pointer:"pet",targets:{"完成":target}};
                  if (!await pet.connectAI(opts) || tools.size !== 2) return "register pointer";
                  const point = tools.get("point_pet");
                  if (await point.execute({target:"完成"}) !== "已标出位置" || clicks ||
                      mark().getBoundingClientRect().left !== 6) return "named target";
                  try { await point.execute({target:"body"}); return "unknown target accepted"; } catch {}
                  pet.disconnectAI();
                  if (mark() || tools.size || await point.execute({x:1,y:1}) !== "已取消") return "disconnect pointer";
                  fail = true;
                  if (await pet.connectAI(opts) || tools.size) return "partial registration";
                  target.remove();
                  delete document.modelContext;
                }
                let frame;
                window.requestAnimationFrame = f => { frame = f; return 1; };
                window.cancelAnimationFrame = () => { frame = null; };
                const first = pet.act("greet", "<b>hello</b>");
                await Promise.resolve();
                frame(0);
                if (bubble.textContent !== "<b>hello</b>" || bubble.childElementCount) return "bubble";
                for (const bad of [null, {}, {steps:[]}, {steps:Array(13).fill({action:"jump"})},
                  ...[{action:"__proto__"}, {action:"jump", duration:1}, {action:"type",text:"x".repeat(81)},
                  {action:"idle",html:"x"}, {action:"walk",to:"outside"}].map(step=>({steps:[{action:"nap"},step]}))]) {
                  try { pet.play(bad); return "invalid command accepted"; } catch {}
                }
                if (host.dataset.action !== "greet") return "invalid command interrupted playback";
                const sequence = pet.play(JSON.stringify({steps}));
                if (await first !== false) return "interrupt";
                frame(0);
                if (host.dataset.action !== "jump") return "start";
                frame(401);
                if (host.dataset.action !== "nap") return "next";
                frame(802);
                if (!await sequence || host.dataset.action !== "idle" || !bubble.hidden) return "end";
                const movement = pet.moveTo("right");
                await Promise.resolve();
                frame(0);
                frame(3000);
                if (!await movement || host.style.left !== "100%") return "destination";
                const ctx = canvas.getContext("2d");
                const draw = ctx.drawImage.bind(ctx);
                let cell;
                ctx.drawImage = (...args) => {
                  cell = args[1] / args[3] + 8 * args[2] / args[4];
                  draw(...args);
                };
                const custom = pet.play({steps:[{action:"左右看",duration:1600,text:"好呀"}]});
                await Promise.resolve();
                frame(0);
                if (host.dataset.action !== "左右看" || bubble.textContent !== "好呀") return "custom name";
                const reduced = matchMedia("(prefers-reduced-motion: reduce)").matches;
                frame(299);
                if (cell !== count-1 || (!reduced && canvas.style.transform.includes("scaleX(-1)"))) return "custom first";
                frame(300);
                if (cell !== count-1 || !canvas.style.transform.includes("scaleX(-1)")) return "custom flip";
                frame(1200);
                if (!reduced && (cell !== 0 || canvas.style.transform.includes("scaleX(-1)"))) return "custom timing";
                frame(1600);
                if (!await custom || host.dataset.action !== "idle") return "custom end";
                const fresh = pet.act("送花");
                await Promise.resolve();
                frame(0);
                if (!reduced && cell !== count) return "sheet offset";
                frame(200);
                if (cell !== count+11 || !canvas.style.transform.includes("scaleX(-1)")) return "generated frame";
                frame(600);
                if (!reduced && cell !== 0) return "mixed timeline";
                frame(750);
                if (!await fresh) return "generated end";
                if (count === 60) {
                  const firstButton = document.querySelector("#actions button");
                  if (firstButton.textContent !== "击掌" || !document.querySelector("#code").textContent.includes("击掌")) return "custom preview";
                }
                for (const action of pet.actions) {
                  const playing = pet.act(action);
                  await Promise.resolve();
                  frame(0);
                  frame(700);
                  const pixels = canvas.getContext("2d").getImageData(0,0,canvas.width,canvas.height).data;
                  if (!pixels.some((v,i) => i%4 === 3 && v > 128)) return "empty " + action;
                  pet.stop();
                  if (await playing) return "stop";
                }
                if (count === 48 && pet.editor) return "unexpected editor in app";
                if (count === 60) {
                  const edit = pet.editor;
                  if (!edit || edit.poses.length !== count+12 || edit.groups.at(-1) !== "送花") return "editor missing";
                  for (const invalid of [
                    {name:"jump",beats:[{frame:1,ms:400}]},
                    {name:"击掌",beats:[{frame:1,ms:400}]},
                    {name:"新动作",beats:[{frame:count+13,ms:400}]},
                    {name:"新动作",beats:[{frame:1,ms:400,code:"run"}]},
                    {name:"新动作",beats:[{frame:1,ms:400,mirror:"yes"}]}
                  ]) {
                    try { await edit.replace([invalid, ...edit.list]); return "bad action saved"; } catch {}
                    if (window.PawPet !== pet || !host.isConnected) return "bad action replaced the player";
                  }
                  const click = id => document.getElementById(id).click();
                  click("edit");
                  click("newMotion");
                  document.getElementById("motionName").value = "你好呀";
                  document.querySelector("#frames button").click();
                  click("mirror");
                  click("repeat");
                  click("apply");
                  await window.PawPet.ready;
                  const saved = window.PawPet.editor.list[0];
                  if (host.isConnected || saved.name !== "你好呀" || saved.beats.length !== 2 ||
                      !saved.beats[0].mirror || !saved.beats[1].mirror) return "editor apply";
                  const source = await window.PawPet.editor.file().text();
                  if (!source.includes("你好呀") || source.includes("</script>") ||
                      !source.includes("mountPawPet(")) return "editor file";
                  window.PawPet.destroy();
                }
                pet.destroy();
                return host.isConnected ? "destroy" : "ok";
                """#, arguments: ["count": count, "name": name,
                                 "steps": [["action":"jump", "duration":400], ["action":"nap", "duration":400]]],
                    in: nil, contentWorld: .page)
                precondition(result as? String == "ok", "WebView check failed: \(String(describing: result))")
                print("\(count) + 12 generated frames: 14 built-ins + 3 custom actions, pointer targeting, timing, mirror, AI schema, sequence, interruption, teardown OK")
                count += 12
                if count <= 60 { load() }
            } catch { fatalError(error.localizedDescription + " \(error)") }
        }
    }
}
