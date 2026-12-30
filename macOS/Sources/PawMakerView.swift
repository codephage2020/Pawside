import AppKit
import SwiftUI

struct PawMakerButton: View {
    @ObservedObject var state: AppState
    @ObservedObject var maker: PetMakerModel

    var body: some View {
        Button { state.chooseCreatorPhotos() } label: {
            Image(systemName: maker.job == nil ? "plus" : maker.installed ? "checkmark.circle.fill" : "clock.arrow.circlepath")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(maker.installed ? PawTheme.mint : PawTheme.accent)
                .frame(width: 36, height: 36)
        }
        .buttonStyle(PawToolStyle())
        .pawHint(maker.job == nil ? "选择照片创建桌宠" : "查看制作进度", shortcut: "⌘N")
        .accessibilityIdentifier("house.create")
    }
}

@MainActor private final class MakerForm: ObservableObject {
    @Published var configuration = PetMakerConfiguration.load() {
        didSet {
            if configuration.endpoint != oldValue.endpoint {
                key = ""
                saved = !PetMakerSecret.read(configuration).isEmpty
            }
            feedback = nil
        }
    }
    @Published var key = ""
    @Published var feedback: String?
    @Published var saved = !PetMakerSecret.read(.load()).isEmpty

    func save() throws -> PetMakerAPI {
        let api = try configuration.save(newKey: key)
        configuration = api.settings
        key = ""
        saved = !PetMakerSecret.read(configuration).isEmpty
        return api
    }
}

private struct MakerAPIFields: View {
    @ObservedObject var form: MakerForm
    @PawViewState private var confirmRemoval = false
    private var keyPrompt: String {
        if form.saved { return "已保存密钥，留空沿用" }
        let local = PetMakerConfiguration.isLocal(form.configuration.url?.host?.lowercased() ?? "")
        return local ? "API 密钥（可选）" : "请输入 API 密钥"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Label("生图 API", systemImage: "photo.on.rectangle.angled").font(.headline)
                Spacer()
                Button("APIMart") { form.configuration = .apiMart }
                    .buttonStyle(PawSoftButtonStyle(active: form.configuration == .apiMart, compact: true))
                Button("OpenAI") { form.configuration = .openAI }
                    .buttonStyle(PawSoftButtonStyle(active: form.configuration == .openAI, compact: true))
            }
            TextField("兼容接口完整地址", text: $form.configuration.endpoint)
                .accessibilityLabel("接口地址")
                .accessibilityIdentifier("maker.endpoint")
            HStack {
                TextField("模型", text: $form.configuration.model).accessibilityLabel("生图模型")
                TextField("宽x高", text: $form.configuration.size).frame(width: 108).accessibilityLabel("图片尺寸")
            }
            HStack {
                SecureField(keyPrompt, text: $form.key)
                    .accessibilityLabel("API 密钥")
                    .accessibilityIdentifier("maker.key")
                if form.saved {
                    Button { confirmRemoval = true } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).pawHint("删除此地址的本机密钥")
                }
            }
            if let feedback = form.feedback {
                Text(feedback).font(.callout).foregroundStyle(PawTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
        .alert("删除这个接口的已存密钥？", isPresented: $confirmRemoval) {
            Button("删除密钥", role: .destructive) {
                do {
                    try PetMakerSecret.save("", for: form.configuration)
                    form.saved = false
                    form.key = ""
                    form.feedback = "已删除这个地址的密钥。"
                } catch { form.feedback = error.localizedDescription }
            }
            Button("取消", role: .cancel) {}
        }
    }
}

struct PawMakerSettings: View {
    @ObservedObject var state: AppState
    @ObservedObject var maker: PetMakerModel
    @StateObject private var form = MakerForm()

    var body: some View {
        PawCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Label(maker.job.map { "\($0.record.name) · \(maker.frames.count)/4 组" } ?? "用照片创建桌宠",
                          systemImage: "pawprint.fill").font(.headline)
                    Spacer()
                    Button(maker.job == nil ? "选择照片…" : "查看制作进度") { state.chooseCreatorPhotos() }
                        .buttonStyle(PawPrimaryButtonStyle())
                }
                Text("选择 1–4 张猫狗照片后，可使用下方接口，或打开本机的 Codex、Claude Code 制作四组动作。")
                    .foregroundStyle(PawTheme.muted)
                Divider()
                MakerAPIFields(form: form)
                HStack(spacing: 16) {
                    Text("密钥按接口地址存放在当前账户的本机文件中。保存配置仅检查格式。")
                        .foregroundStyle(PawTheme.muted).font(.callout)
                    Spacer()
                    Button("保存配置") {
                        do {
                            _ = try form.save()
                            form.feedback = "已保存。开始制作时会使用这套配置。"
                        } catch { form.feedback = error.localizedDescription }
                    }
                    .buttonStyle(PawSoftButtonStyle())
                }
            }
            .foregroundStyle(PawTheme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: state.showMaker) { _, visible in
            if !visible {
                form.configuration = .load()
                form.saved = !PetMakerSecret.read(form.configuration).isEmpty
                form.key = ""
            }
        }
    }
}

struct PawMakerView: View {
    @ObservedObject var state: AppState
    @ObservedObject var maker: PetMakerModel
    @StateObject private var form = MakerForm()
    @PawViewState private var name = ""
    @PawViewState private var authorized = false
    @PawViewState private var runtimes = [PetAgentRuntime]()
    @PawViewState private var confirmStop = false
    @PawViewState private var selected: Int?
    @PawViewState private var copied = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var ready: Bool {
        !maker.running && !maker.photos.isEmpty && authorized &&
            PetRecord.validName(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        ZStack {
            PawAtmosphericCanvas()
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(maker.job.map { "本机创作 · \($0.record.name)" } ?? "选择制作方式")
                        .font(.system(size: 21, weight: .bold)).lineLimit(1)
                    Spacer()
                    if maker.job != nil {
                        Text(maker.installed ? "已安装 48 帧" : "已完成 \(maker.frames.count) / 4 组")
                            .foregroundStyle(PawTheme.mint).font(.headline)
                    }
                }
                if let job = maker.job { progress(job) }
                else { setup }
                if let problem = maker.problem {
                    Label(problem, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(PawTheme.danger).font(.callout)
                        .lineLimit(3).textSelection(.enabled)
                }
                footer
            }
            .foregroundStyle(PawTheme.ink)
            .padding(22)
        }
        .frame(width: 772, height: 538)
        .onAppear { runtimes = PetAgentRuntime.discover() }
        .alert("取消制作？", isPresented: $confirmStop) {
            Button("取消制作", role: .destructive) { close() }
            Button("继续制作", role: .cancel) {}
        } message: {
            Text("爪爪将停止处理并保留本机工作区。已提交的远程任务可能仍会完成并计费。")
        }
    }

    private var setup: some View {
        HStack(alignment: .top, spacing: 16) {
            PawCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("参考照片 · \(maker.photos.count)").font(.headline)
                        Spacer()
                        Button("重新选择") {
                            let urls = PawPhotoDrop.choose()
                            if !urls.isEmpty { authorized = false; maker.choose(urls) }
                        }
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                        .disabled(maker.running)
                    }
                    photoPreview.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if maker.photos.count > 1 {
                        HStack {
                            ForEach(maker.photos.indices, id: \.self) { index in
                                Image(decorative: maker.photos[index].thumbnail, scale: 1)
                                    .resizable().scaledToFill().frame(width: 40, height: 38)
                                    .clipShape(RoundedRectangle(cornerRadius: 7))
                            }
                        }
                    }
                    TextField("给毛孩子起个名字（1–16 个字）", text: $name)
                        .textFieldStyle(.roundedBorder).controlSize(.large).accessibilityIdentifier("maker.name")
                    Picker("种类", selection: $maker.dog) {
                        Text("狗狗").tag(true)
                        Text("猫咪").tag(false)
                    }.pickerStyle(.segmented).disabled(maker.running)
                    Toggle("我有权使用这些照片", isOn: $authorized)
                        .toggleStyle(.checkbox).accessibilityIdentifier("maker.consent")
                }
            }
            .frame(width: 252)
            ScrollView {
                VStack(spacing: 12) {
                    PawCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            MakerAPIFields(form: form)
                            Button("保存并生成四组动作") { useAPI() }
                                .buttonStyle(PawPrimaryButtonStyle(fullWidth: true)).disabled(!ready)
                                .accessibilityIdentifier("maker.generate")
                        }
                    }
                    PawCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("本机 Agent", systemImage: "terminal").font(.headline)
                                Spacer()
                                Button("重新检测") { runtimes = PetAgentRuntime.discover() }
                                    .buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                            }
                            if runtimes.isEmpty {
                                Text("未检测到 Codex 或 Claude Code。可把工作区交给其他生图 Agent。")
                                    .font(.callout).foregroundStyle(PawTheme.muted)
                            }
                            HStack {
                                ForEach(runtimes) { runtime in
                                    Button("打开 " + runtime.name) {
                                        maker.start(name: name, dog: maker.dog, runtime: runtime)
                                    }
                                    .buttonStyle(PawSoftButtonStyle(active: true))
                                    .help(runtime.executable.path)
                                }
                                Button("创建工作区") { maker.start(name: name, dog: maker.dog) }
                                    .buttonStyle(PawSoftButtonStyle())
                            }
                            .disabled(!ready)
                            Text("自动创建工作区，将提示词传给终端中的 Agent 并复制到剪贴板。")
                                .font(.caption).foregroundStyle(PawTheme.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder private var photoPreview: some View {
        if let image = maker.photos.first?.thumbnail {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel("已选宠物的参考照片")
        } else if maker.running {
            ProgressView("正在读取照片…")
        } else {
            Image(systemName: "photo").font(.largeTitle).foregroundStyle(PawTheme.muted)
        }
    }

    @ViewBuilder private func progress(_ job: PetMakerJob) -> some View {
        let active = selected.flatMap { maker.frames[$0] == nil ? nil : $0 } ?? maker.frames.keys.max()
        HStack(spacing: 16) {
            PawCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    if let active, let frames = maker.frames[active], !frames.isEmpty {
                        Label(PetMakerJob.titles[active], systemImage: "play.circle").font(.headline)
                        TimelineView(.periodic(from: .now, by: reduceMotion ? 3600 : 0.32)) { time in
                            let index = reduceMotion ? 0 : Int(time.date.timeIntervalSince1970 / 0.32) % frames.count
                            Image(decorative: frames[index], scale: 1).resizable().scaledToFit()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Label("参考照片", systemImage: "photo").font(.headline)
                        photoPreview.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(width: 276)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if !maker.installed && !maker.running && !job.isAgent {
                        MakerAPIFields(form: form)
                        Text("核对配置后继续。已完成的动作会保留。").font(.callout)
                    }
                    ForEach(PetMakerJob.titles.indices, id: \.self) { index in
                        group(index, active: active)
                    }
                    if maker.installed {
                        Text("四组动作已安装，点击已完成的组可预览。")
                    } else if job.isAgent {
                        Text("在 \(job.agent ?? "Agent") 中完成动作图后，爪爪会自动检查 output 文件夹。")
                        Button(copied ? "已复制" : "复制提示词") { maker.copyPrompt(); copied = true }
                            .buttonStyle(PawSoftButtonStyle(compact: true))
                    } else if maker.running {
                        Text("每组包含 12 个姿态。收起后，爪爪会在后台继续制作。")
                    }
                }
                .foregroundStyle(PawTheme.muted)
                .padding(6)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity)
    }

    private func group(_ index: Int, active: Int?) -> some View {
        let complete = maker.frames[index] != nil
        let current = maker.drawing == index
        return Button { selected = index } label: {
            HStack(spacing: 10) {
                if current { ProgressView().controlSize(.small) }
                else {
                    Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(complete ? PawTheme.mint : PawTheme.muted)
                }
                Text(PetMakerJob.titles[index]).font(.headline).foregroundStyle(PawTheme.ink)
                Spacer()
                Text(maker.issues[index] ?? (complete ? "12 帧 · 预览" : current ? "正在生成" : "等待处理"))
                    .foregroundStyle(maker.issues[index] == nil ? PawTheme.muted : PawTheme.danger)
                    .font(.callout)
            }
            .padding(14).frame(maxWidth: .infinity)
            .background(LiquidGlassSurface(radius: 16, tint: active == index ? PawTheme.accentSoft : nil))
        }
        .buttonStyle(.plain).disabled(!complete)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let job = maker.job {
                if !maker.installed {
                    Button("取消制作") { confirmStop = true }
                        .buttonStyle(PawSoftButtonStyle(tint: PawTheme.danger))
                        .accessibilityIdentifier("maker.cancel")
                }
                Button("打开工作区") { NSWorkspace.shared.open(job.folder) }
                    .buttonStyle(PawSoftButtonStyle())
                Spacer()
                Button(maker.installed ? "完成" : "收起窗口") {
                    if maker.installed { close() } else { state.showMaker = false }
                }
                .buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
                if maker.installed {
                    Button("接回家") { close(adopt: job.record) }
                        .buttonStyle(PawPrimaryButtonStyle())
                        .accessibilityIdentifier("maker.adopt")
                } else if !maker.running {
                    Button(job.isAgent ? "重新检查工作区" : "继续未完成动作") {
                        if job.isAgent { maker.resume() } else { useAPI() }
                    }
                    .buttonStyle(PawPrimaryButtonStyle())
                }
            } else {
                Text("照片将交给所选服务或 Agent 处理，可能上传云端并产生费用。")
                    .foregroundStyle(PawTheme.muted).font(.callout)
                Spacer()
                if maker.running { ProgressView().controlSize(.small) }
                Button("取消") { close() }.buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
            }
        }
        .disabled(maker.stopping)
    }

    private func useAPI() {
        do {
            let api = try form.save()
            if maker.job == nil { maker.start(name: name, dog: maker.dog, api: api) }
            else { maker.resume(api: api) }
        } catch { maker.problem = error.localizedDescription }
    }

    private func close(adopt record: PetRecord? = nil) {
        Task {
            guard await maker.close() else { return }
            state.showMaker = false
            if let record {
                state.refreshRecords()
                if state.desktopHidden { state.onToggleHidden?() }
                state.shiftTo(.custom(id: record.id))
                state.selectTab(.home)
            }
        }
    }
}
