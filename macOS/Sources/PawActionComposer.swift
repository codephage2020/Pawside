import SwiftUI
import AppKit

struct PawActionComposer: View {
    let petName: String
    let frames: [CGImage]
    let actions: [PawCustomAction]
    @Binding var prompt: String
    let close: () -> Void
    let ready: (PawCustomAction, PawActionFrames) -> Void
    @SwiftUI.State private var name = ""
    @SwiftUI.State private var agents = [PetAgentRuntime]()
    @SwiftUI.State private var provider = "api"
    @SwiftUI.State private var endpoint = PetMakerAPI.actionEndpoint
    @SwiftUI.State private var settings = false
    @SwiftUI.State private var failure = ""
    @SwiftUI.State private var work: Task<Void, Never>?
    @FocusState private var writing: Bool

    private static let suggestions = [
        ("送你红心", "坐好，用两只前爪抱起一颗鲜红色的毛绒爱心，向前递给我，开心地眨眨眼，再抱回怀里。"),
        ("追蝴蝶", "抬头发现一只蓝蝴蝶，歪头盯着它，侧身轻轻扑过去，蝴蝶落在鼻尖上。"),
        ("小鼓手", "站在一面小红鼓后面，左右前爪交替敲三下，最后抬起双爪庆祝。")
    ]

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
                Label("AI 画动作", systemImage: "sparkles").font(.system(size: 19, weight: .bold))
                Spacer()
                Text("12 帧新原画 · 生成后试播").font(.callout).foregroundStyle(PawTheme.muted)
            }
            HStack(spacing: 16) {
                portrait
                VStack(alignment: .leading, spacing: 12) {
                    Text("想让\(petName)做什么？").font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    TextField("例如，抱起一颗红心，向我递过来……", text: $prompt, axis: .vertical)
                        .focused($writing).lineLimit(3...4).font(.system(size: 14))
                        .textFieldStyle(.plain).padding(12)
                        .background(NeuInsetSurface(radius: 13, depth: 2))
                        .accessibilityLabel("动作描述").accessibilityIdentifier("motion.prompt")
                    HStack(spacing: 6) {
                        ForEach(Self.suggestions.indices, id: \.self) { index in
                            let pair = Self.suggestions[index]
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
                    TextField("动作名（可选，试播时还能改）", text: $name)
                        .textFieldStyle(.plain).padding(.horizontal, 12).frame(height: 34)
                        .background(NeuInsetSurface(radius: 12, depth: 2)).accessibilityLabel("新动作名")
                }
                .disabled(busy)
            }
            PawCard(padding: 14, radius: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("交给", selection: $provider) {
                            ForEach(agents) { runtime in Text(runtime.name).tag(runtime.id) }
                            Text("生图 API").tag("api")
                        }
                        .pickerStyle(.menu).fixedSize()
                        if agent == nil {
                            Text(needsSetup ? "请先设置生图接口" : endpoint.url?.host ?? "")
                                .foregroundStyle(PawTheme.muted).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                            if !needsSetup {
                                Button("接口设置…") {
                                    failure = ""
                                    settings = true
                                }.buttonStyle(PawSoftButtonStyle(compact: true))
                            }
                        } else {
                            Spacer()
                            Text("使用本机助手的生图工具").foregroundStyle(PawTheme.muted)
                        }
                    }
                    Text("将四张宠物原画和动作描述交给\(agent?.name ?? "所选接口")。服务可能在云端处理并计费。")
                        .font(.callout).foregroundStyle(PawTheme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }.disabled(busy)
            HStack {
                if busy {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("正在画新动作…").font(.system(size: 13, weight: .medium))
                        Text("请保持窗口打开。停止后，已提交的任务仍可能计费。")
                            .font(.caption).foregroundStyle(PawTheme.muted)
                    }
                    Spacer()
                    Button("停止生成", action: cancel).buttonStyle(PawSoftButtonStyle())
                } else {
                    Text(!failure.isEmpty ? failure : (empty ? "描述一个动作，或点上面的例子试试。" : issue ?? "可以在试播时调整每一帧。"))
                        .font(.system(size: 12)).lineLimit(3)
                        .foregroundStyle(!failure.isEmpty || (!empty && issue != nil) ? PawTheme.danger : PawTheme.muted)
                    Spacer()
                    Button("取消", action: close).buttonStyle(PawSoftButtonStyle())
                    Button(needsSetup ? "设置接口…" : "生成动作") {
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
                failure = (error as? PetFailure)?.message ?? "生成失败，请检查网络、助手和接口设置后重试。"
            }
        }
    }
}
