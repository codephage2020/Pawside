import SwiftUI
import AppKit

struct PawActionComposer: View {
    let petName: String
    let frames: [CGImage]
    let actions: [PawCustomAction]
    @Binding var prompt: String
    let close: () -> Void
    let ready: (PawCustomAction, PawActionFrames) -> Void
    @PawViewState private var name = ""
    @PawViewState private var agents = [PetAgentRuntime]()
    @PawViewState private var provider = "api"
    @PawViewState private var endpoint = PetMakerAPI.actionEndpoint
    @PawViewState private var settings = false
    @PawViewState private var failure = ""
    @PawViewState private var work: Task<Void, Never>?
    @FocusState private var writing: Bool

    private var suggestions: [(String, String)] {
        PawL10n.isEnglish ? [
            ("Heart", "Sit up, offer me a fluffy red heart with both front paws, blink happily and hug it again."),
            ("Butterfly", "Spot a blue butterfly, tilt your head and pounce gently. Let it land on your nose."),
            ("Drummer", "Tap a little red drum three times with alternating paws. Raise both paws to celebrate.")
        ] : [
            ("送你红心", "坐好，用两只前爪抱起一颗鲜红色的毛绒爱心，向前递给我，开心地眨眨眼，再抱回怀里。"),
            ("追蝴蝶", "抬头发现一只蓝蝴蝶，歪头盯着它，侧身轻轻扑过去，蝴蝶落在鼻尖上。"),
            ("小鼓手", "站在一面小红鼓后面，左右前爪交替敲三下，最后抬起双爪庆祝。")
        ]
    }

    private var agent: PetAgentRuntime? { agents.first { $0.id == provider } }
    private var needsSetup: Bool { agent == nil && (try? endpoint.validated()) == nil }
    private var busy: Bool { work != nil }
    private var empty: Bool { prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var issue: String? {
        do { _ = try PawActionBrief(name: name, prompt: prompt, actions: actions); return nil }
        catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(PawL10n.tr("AI 画动作", "Draw with AI"), systemImage: "sparkles").font(.system(size: 19, weight: .bold))
                Spacer()
                Text(PawL10n.tr("12 帧新原画 · 生成后试播", "Preview 12 new frames")).font(.callout).foregroundStyle(PawTheme.muted)
            }
            HStack(spacing: 16) {
                portrait
                VStack(alignment: .leading, spacing: 12) {
                    Text(PawL10n.tr("想让\(petName)做什么？", "What should \(petName) do?")).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    TextField(PawL10n.tr("例如，抱起一颗红心，向我递过来……", "Pick up a red heart and offer it to me…"), text: $prompt, axis: .vertical)
                        .focused($writing).lineLimit(3...4).font(.system(size: 14))
                        .textFieldStyle(.plain).padding(12)
                        .background(NeuInsetSurface(radius: 13, depth: 2))
                        .accessibilityLabel(PawL10n.tr("动作描述", "Action description")).accessibilityIdentifier("motion.prompt")
                    HStack(spacing: 6) {
                        ForEach(suggestions, id: \.0) { pair in
                            Button(pair.0) {
                                name = PawActionBrief.suggestedName(pair.0, actions: actions)
                                prompt = pair.1
                                writing = true
                            }.buttonStyle(PawSoftButtonStyle(compact: true))
                        }
                        Spacer()
                        Text("\(prompt.count)/400").monospacedDigit().font(.caption)
                            .foregroundStyle(prompt.count > 400 ? PawTheme.danger : PawTheme.muted)
                    }
                    TextField(PawL10n.tr("动作名（可选，试播时还能改）", "Action name (optional)"), text: $name)
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 34)
                        .background(NeuInsetSurface(radius: 12, depth: 2)).accessibilityLabel(PawL10n.tr("新动作名", "New action name"))
                }
                .disabled(busy)
            }
            PawCard(padding: 14, radius: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker(PawL10n.tr("交给", "Draw with"), selection: $provider) {
                            ForEach(agents) { runtime in Text(runtime.name).tag(runtime.id) }
                            Text(PawL10n.tr("生图 API", "Image API")).tag("api")
                        }
                        .pickerStyle(.menu).fixedSize()
                        if agent == nil {
                            Text(needsSetup ? PawL10n.tr("请先设置生图接口", "Set up an image API") : endpoint.url?.host ?? "")
                                .foregroundStyle(PawTheme.muted).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            if !needsSetup {
                                Button(PawL10n.tr("接口设置…", "API settings…")) {
                                    failure = ""
                                    settings = true
                                }.buttonStyle(PawSoftButtonStyle(compact: true))
                            }
                        } else {
                            Spacer()
                            Text(PawL10n.tr("使用本机助手的生图工具", "Use your agent’s image tool")).foregroundStyle(PawTheme.muted)
                        }
                    }
                    Text(PawL10n.tr("将四张宠物原画和动作描述交给\(agent?.name ?? "所选接口")。服务可能在云端处理并计费。",
                                     "\(agent?.name ?? "The service") may process four frames and your prompt in the cloud. Charges may apply."))
                        .font(.callout).foregroundStyle(PawTheme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }.disabled(busy)
            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(PawL10n.tr("正在画新动作…", "Drawing the new action…")).font(.system(size: 13, weight: .medium))
                        Text(PawL10n.tr("请保持窗口打开。停止后，已提交的任务仍可能计费。", "Keep this window open. Charges may apply even if you stop."))
                            .font(.caption).foregroundStyle(PawTheme.muted)
                    }
                    Spacer()
                    Button(PawL10n.tr("停止生成", "Stop drawing"), action: cancel).buttonStyle(PawSoftButtonStyle())
                } else {
                    Text(!failure.isEmpty ? failure : (empty ? PawL10n.tr("描述一个动作，或点上面的例子试试。", "Describe an action or try an example.") : issue ?? PawL10n.tr("可以在试播时调整每一帧。", "Adjust each frame in the preview.")))
                        .font(.system(size: 12)).lineLimit(3)
                        .foregroundStyle(!failure.isEmpty || (!empty && issue != nil) ? PawTheme.danger : PawTheme.muted)
                    Spacer()
                    Button(PawL10n.tr("取消", "Cancel"), action: close).buttonStyle(PawSoftButtonStyle())
                    Button(needsSetup ? PawL10n.tr("设置接口…", "Set up API…") : PawL10n.tr("生成动作", "Draw action")) {
                        if needsSetup {
                            failure = ""
                            settings = true
                        } else { generate() }
                    }
                        .buttonStyle(PawPrimaryButtonStyle()).disabled(!needsSetup && issue != nil)
                        .keyboardShortcut(.return, modifiers: .command)
                        .accessibilityIdentifier("motion.generate")
                }
            }.frame(minHeight: 42)
        }
        .padding(4)
        .sheet(isPresented: $settings, onDismiss: {
            endpoint = PetMakerAPI.actionEndpoint
            failure = ""
        }) { PawActionAPIForm(reason: failure) }
        .onAppear {
            agents = PetAgentRuntime.discover()
            let local = PetImageEndpoint.isLocal(endpoint.url?.host?.lowercased() ?? "")
            if !local && !PetMakerAPI.prefersActionAPI { provider = agents.first?.id ?? "api" }
            writing = true
        }
        .onDisappear(perform: cancel)
        .onChange(of: prompt) { _, _ in failure = "" }
        .onChange(of: name) { _, _ in failure = "" }
        .onChange(of: provider) { _, _ in failure = "" }
        .onExitCommand { busy ? cancel() : close() }
    }

    private var portrait: some View {
        ZStack {
            if let day = NSImage(named: "Day") {
                Image(nsImage: day).resizable().scaledToFill().frame(width: 204, height: 208)
            }
            if let image = frames.first {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                    .frame(width: 155, height: 155).shadow(color: .black.opacity(0.13), radius: 4, y: 4)
            }
        }
        .frame(width: 204, height: 208)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func cancel() {
        work?.cancel()
        work = nil
    }

    private func generate() {
        guard work == nil else { return }
        failure = ""
        writing = false
        work = Task { @MainActor in
            do {
                let brief = try PawActionBrief(name: name, prompt: prompt, actions: actions)
                let sheet: PawActionFrames
                if let agent {
                    let workspace = try PawActionWorkspace(poses: frames)
                    defer { workspace.remove() }
                    sheet = try await workspace.run(agent, brief: brief, poses: frames)
                } else {
                    let api: PetMakerAPI
                    do { api = try PetMakerAPI.forActions(endpoint) }
                    catch {
                        work = nil
                        failure = error.localizedDescription
                        settings = true
                        return
                    }
                    sheet = try await brief.generate(api: api, poses: frames)
                }
                try Task.checkCancellation()
                work = nil
                ready(brief.timeline(sheet), sheet)
            } catch {
                guard !Task.isCancelled else { return }
                work = nil
                failure = (error as? PetFailure)?.message ?? PawL10n.tr("生成失败，请检查网络、助手和接口设置后重试。", "Check your network, agent and API settings and try again.")
            }
        }
    }
}
