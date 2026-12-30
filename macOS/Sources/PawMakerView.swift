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
        .pawHint(maker.job == nil ? PawL10n.tr("用照片制作桌宠", "Create a pet from photos")
                                 : PawL10n.tr("查看制作进度", "View progress"), shortcut: "⌘N")
        .accessibilityIdentifier("house.create")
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
                    Label(maker.job.map { "\($0.record.name) · \(maker.frames.count)/4" }
                          ?? PawL10n.tr("用照片制作桌宠", "Create a pet from photos"), systemImage: "pawprint.fill").font(.headline)
                    Spacer()
                    Button(maker.job == nil ? PawL10n.tr("选择照片…", "Choose photos…") : PawL10n.tr("查看制作进度", "View progress")) {
                        state.chooseCreatorPhotos()
                    }.buttonStyle(PawPrimaryButtonStyle())
                }
                Text(PawL10n.tr("选好自家猫咪或狗狗的照片，用下方接口或本机的 Codex、Claude Code 制作四组动作。",
                                "Choose photos of your cat or dog. Use the image API below, Codex or Claude Code to draw four groups of poses."))
                    .foregroundStyle(PawTheme.muted)
                Divider()
                Label(PawL10n.tr("生图 API（可选）", "Image API (optional)"), systemImage: "photo.on.rectangle.angled").font(.headline)
                MakerAPIFields(form: form)
                HStack(spacing: 16) {
                    Text(PawL10n.tr("密钥按接口地址以明文保存在仅当前账户可读写的文件中。保存时只检查格式。",
                                    "Each endpoint’s key is saved in a plain-text file restricted to your account. Saving checks the format only."))
                        .foregroundStyle(PawTheme.muted).font(.callout)
                    Spacer()
                    Button(PawL10n.tr("保存配置", "Save settings")) {
                        do {
                            _ = try form.save()
                            form.feedback = PawL10n.tr("已保存，下次制作时可直接使用。", "Saved for your next project.")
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
                form.checkSavedKey()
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
    @PawViewState private var previewFirst = false
    @PawViewState private var confirmStop = false
    @PawViewState private var confirmStopRedraw = false
    @PawViewState private var confirmEndpoint = false
    @PawViewState private var selected: Int?
    @PawViewState private var preparingRedraw: Int?
    @PawViewState private var copied = false
    @FocusState private var focus: PetMakerModel.Requirement?
    @PawViewState private var agentFirst = false
    private var active: Int? {
        maker.job?.redraw?.index ?? preparingRedraw ??
            selected.flatMap { maker.frames[$0] == nil ? nil : $0 } ?? maker.frames.keys.max()
    }

    private var previewReady: Bool {
        maker.job?.previewFirst == true && maker.frames[0] != nil && maker.frames.count == 1 &&
            !maker.running && !maker.installed && maker.problem == nil
    }
    private var missing: PetMakerModel.Requirement? {
        maker.requirement(name: name, authorized: authorized)
    }
    private var ready: Bool { !maker.running && !maker.stopping && missing == nil }

    private func scanAgents() {
        runtimes = PetAgentRuntime.discover()
        agentFirst = !runtimes.isEmpty && form.needsKey
    }

    private func choosePhotos() {
        let urls = PawPhotoDrop.choose()
        if !urls.isEmpty { authorized = false; maker.choose(urls) }
    }

    private func prompt(_ field: PetMakerModel.Requirement) -> some View {
        Button {
            if field == .photos { choosePhotos() }
            else { focus = field }
        } label: {
            Label(field.prompt, systemImage: "arrow.turn.down.left")
        }
        .buttonStyle(.plain).foregroundStyle(PawTheme.accent).font(.callout.weight(.medium))
        .accessibilityIdentifier("maker.nextStep")
    }

    var body: some View {
        ZStack {
            PawAtmosphericCanvas()
            VStack(alignment: .leading, spacing: 14) {
                header
                if let job = maker.job { progress(job) }
                else { setup }
                if let problem = maker.problem {
                    Label(problem, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(PawTheme.danger).font(.callout)
                        .lineLimit(3).textSelection(.enabled).help(problem)
                }
                if let job = maker.job { jobActions(job) }
                else { setupActions }
            }
            .foregroundStyle(PawTheme.ink)
            .padding(22)
        }
        .frame(width: 772, height: 538)
        .onAppear {
            if let settings = maker.job?.apiSettings { form.configuration = settings }
            if maker.job == nil {
                form.checkSavedKey()
                scanAgents()
                focus = .name
            }
        }
        .alert(PawL10n.tr("改用新的生图服务？", "Switch image services?"), isPresented: $confirmEndpoint) {
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
            Button(PawL10n.tr("确认并继续", "Switch and resume")) { useAPI(confirmed: true) }
        } message: {
            let host = form.configuration.url?.host ?? ""
            Text(PawL10n.tr("接下来会把工作区中的参考照片发给 \(host)，新请求可能收费。",
                            "The reference photos in this project will be sent to \(host). New requests may incur charges."))
        }
        .alert(PawL10n.tr("取消制作？", "Cancel this project?"), isPresented: $confirmStop) {
            Button(PawL10n.tr("取消制作", "Cancel project"), role: .destructive) { close() }
            Button(PawL10n.tr("继续制作", "Keep project"), role: .cancel) {}
        } message: {
            Text(PawL10n.tr("爪爪将停止处理并保留文稿中的工作区。已提交的远程任务可能仍会完成并计费。",
                            "Pawside will stop and keep the workspace in Documents. Requests already submitted may still finish and incur charges."))
        }
        .alert(PawL10n.tr("停止重画并保留原组？", "Stop redrawing and keep the original?"), isPresented: $confirmStopRedraw) {
            Button(PawL10n.tr("停止重画", "Stop redraw"), role: .destructive) {
                Task { await maker.cancelRedraw() }
            }
            Button(PawL10n.tr("继续重画", "Continue redraw"), role: .cancel) {}
        } message: {
            Text(PawL10n.tr("爪爪会放弃取回这次重画的结果。服务商可能仍会完成任务并计费。",
                            "Pawside will stop retrieving this result. The provider may still finish the request and charge for it."))
        }
    }

    private var header: some View {
        HStack {
            if let job = maker.job {
                Text(PawL10n.tr("本机创作 · \(job.record.name)", "Project · \(job.record.name)")).font(.system(size: 21, weight: .bold)).lineLimit(1)
                Spacer()
                Text(maker.installed ? PawL10n.tr("已安装 48 帧", "48 poses installed")
                     : PawL10n.tr("已完成 \(maker.frames.count) / 4 组", "\(maker.frames.count) of 4 groups ready"))
                    .foregroundStyle(PawTheme.mint).font(.headline)
            } else {
                Text(PawL10n.tr("把你的毛孩子带回桌面", "Bring your pet to your desktop"))
                    .font(.system(size: 21, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !maker.running, let missing { prompt(missing) }
            }
        }
    }

    private var setup: some View {
        HStack(alignment: .top, spacing: 16) {
            PawCard(padding: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(PawL10n.tr("参考照片 · \(maker.photos.count)", "Photos · \(maker.photos.count)")).font(.headline)
                        Spacer()
                        Button(PawL10n.tr("重新选择", "Change…"), action: choosePhotos)
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                        .accessibilityIdentifier("maker.choose")
                        .disabled(maker.running || maker.stopping)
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
                    TextField(PawL10n.tr("它的名字（1–16 个字）", "Name (1–16 characters)"), text: $name)
                        .textFieldStyle(.roundedBorder).controlSize(.large).accessibilityIdentifier("maker.name")
                        .focused($focus, equals: .name)
                    Picker(PawL10n.tr("种类", "Species"), selection: $maker.dog) {
                        if maker.dog == nil { Text(PawL10n.tr("请选择", "Choose")).tag(nil as Bool?) }
                        Text(PawL10n.tr("狗狗", "Dog")).tag(true as Bool?)
                        Text(PawL10n.tr("猫咪", "Cat")).tag(false as Bool?)
                    }.pickerStyle(.segmented).disabled(maker.running)
                        .focused($focus, equals: .species).accessibilityIdentifier("maker.species")
                    Toggle(isOn: $authorized) {
                        Text(PawL10n.tr("我有权使用这些照片", "I have permission to use these photos"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .toggleStyle(.checkbox).accessibilityIdentifier("maker.consent")
                    .focused($focus, equals: .consent)
                }
            }
            .frame(width: 252)
            ScrollView {
                VStack(spacing: 12) {
                    if agentFirst { agentSetup }
                    PawCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            MakerAPIFields(form: form, forJob: true, focus: $focus)
                            Toggle(PawL10n.tr("先画 1 组，预览 12 个姿态后再决定", "Preview 12 poses before generating the rest"), isOn: $previewFirst)
                                .toggleStyle(.checkbox).accessibilityIdentifier("maker.previewFirst")
                            if ready && form.needsKey { prompt(.key) }
                            Button(previewFirst ? PawL10n.tr("生成 12 帧预览", "Generate 12 poses")
                                   : PawL10n.tr("生成四组动作", "Generate all 4 groups")) { useAPI() }
                                .buttonStyle(PawPrimaryButtonStyle(fullWidth: true)).disabled(!ready || form.needsKey)
                                .accessibilityIdentifier("maker.generate")
                        }
                    }
                    if !agentFirst { agentSetup }
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxHeight: .infinity)
    }

    private var agentSetup: some View {
        PawCard(padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(PawL10n.tr("本机 Agent", "Local agent"), systemImage: "terminal").font(.headline)
                    Spacer()
                    Button(PawL10n.tr("重新检测", "Scan again")) { scanAgents() }
                        .buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                }
                if runtimes.isEmpty {
                    Text(PawL10n.tr("未检测到 Codex 或 Claude Code。可把工作区交给其他生图 Agent。", "Use the workspace with any image-capable agent, or install Codex or Claude Code."))
                        .font(.callout).foregroundStyle(PawTheme.muted)
                }
                HStack(spacing: 8) {
                    ForEach(runtimes) { runtime in
                        Button(PawL10n.tr("打开 ", "Open ") + runtime.name) {
                            maker.start(name: name, dog: maker.dog, runtime: runtime)
                        }
                        .buttonStyle(PawSoftButtonStyle(active: true, compact: true))
                        .help(runtime.executable.path)
                    }
                    Button(PawL10n.tr("创建工作区", "Create workspace")) { maker.start(name: name, dog: maker.dog) }
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                }
                .disabled(!ready)
                Text(PawL10n.tr("自动创建工作区，将提示词传给终端中的 Agent 并复制到剪贴板。", "Pawside creates a workspace, sends a prompt to your terminal agent and copies it to the clipboard."))
                    .font(.caption).foregroundStyle(PawTheme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var photoPreview: some View {
        if let image = maker.photos.first?.thumbnail {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .accessibilityLabel(PawL10n.tr("已选宠物的参考照片", "Reference photo"))
        } else if maker.running {
            ProgressView(PawL10n.tr("正在读取照片…", "Reading photos…"))
        } else {
            Image(systemName: "photo").font(.largeTitle).foregroundStyle(PawTheme.muted)
        }
    }

    private var setupActions: some View {
        HStack(spacing: 10) {
            Text(PawL10n.tr("参考照片副本保存在「文稿」。所选服务或 Agent 可能将照片上传云端，预览和生成都可能计费。",
                            "Reference copies are saved in Documents. Your provider or agent may upload the photos and charge for previews and generation."))
                .foregroundStyle(PawTheme.muted).font(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if maker.running { ProgressView().controlSize(.small) }
            Button(PawL10n.tr("取消", "Cancel")) { close() }
                .buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
        }
        .disabled(maker.stopping)
    }

    private func progress(_ job: PetMakerJob) -> some View {
        HStack(spacing: 16) {
            PawCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    if let active, let frames = maker.frames[active], !frames.isEmpty {
                        MakerComparison(group: active, original: frames, candidate: maker.candidate?.frames,
                                        photos: maker.photos).id(active)
                    } else {
                        Label(PawL10n.tr("参考照片", "Reference photo"), systemImage: "photo").font(.headline)
                        photoPreview.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .frame(width: 276)
            if let index = job.redraw?.index ?? preparingRedraw {
                redrawPanel(job, index: index)
            } else {
                groupList(job)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func groupList(_ job: PetMakerJob) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                progressNote(job)
                ForEach(PetMakerJob.titles.indices, id: \.self) { index in
                    group(index, active: active)
                }
                if !maker.installed && !maker.running && !job.isAgent {
                    PawCard(padding: 12) {
                        MakerAPIFields(form: form, forJob: true, resuming: true, focus: $focus)
                    }
                }
            }
            .foregroundStyle(PawTheme.muted).padding(6)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func redrawPanel(_ job: PetMakerJob, index: Int) -> some View {
        ScrollView {
            PawCard(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(PawL10n.tr("重画「\(PetMakerJob.titles[index])」", "Redraw \(PetMakerJob.titles[index])"))
                        .font(.headline)
                    if maker.running {
                        ProgressView(PawL10n.tr("正在处理这一组，原组已保留。", "Working on this group. The original is safe."))
                    } else if maker.candidate != nil {
                        Text(PawL10n.tr("新组已通过检查。切换原组和新组，对照照片看看脸型、花纹和体型。「使用新组」只替换这 12 帧。",
                                        "The new group passed the checks. Compare both versions with your photos. Choose “Use new group” to replace only these 12 poses."))
                    } else if job.isAgent {
                        if let edit = job.redraw {
                            Text(PawL10n.tr("把本组提示词交给助手。新图保存到工作区后，点「检查新图」。",
                                            "Give your agent the prompt. When it saves the new image in the project folder, check the result."))
                            Text(edit.filename).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                            Button(copied ? PawL10n.tr("已复制", "Copied") : PawL10n.tr("复制本组提示词", "Copy group prompt")) {
                                maker.copyPrompt()
                                copied = true
                            }.buttonStyle(PawSoftButtonStyle(compact: true))
                        } else {
                            Text(PawL10n.tr("为助手准备一组 12 帧的提示词。助手可能上传照片并计费。确认使用新组之前，原组保持原样。",
                                            "Prepare a prompt for one group of 12 poses. Your agent may upload photos and charge for generation. Keep the original until you approve the new group."))
                        }
                    } else {
                        Text(job.hasPendingTask ?
                            PawL10n.tr("已有 1 组待取回。请用原接口继续查询这次任务。确认使用新组后才替换原组。",
                                       "One group is pending. Resume with the same service to retrieve it. You decide whether to replace the original.") :
                            PawL10n.tr("将参考照片和本组模板发给下方服务，生成 1 组 12 帧，可能收费。确认使用新组后才替换原组。",
                                       "Send your photos and this template to the service below for 1 group of 12 poses. Charges may apply. You decide whether to replace the original."))
                            .fixedSize(horizontal: false, vertical: true)
                        MakerAPIFields(form: form, forJob: true, resuming: true, focus: $focus)
                        if form.needsKey { prompt(.key) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(5)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private func progressNote(_ job: PetMakerJob) -> some View {
        if maker.installed {
            Text(PawL10n.tr("点任一组预览，再点「接回家」让它出现在桌面上。", "Select a group to preview it, then bring your pet home."))
        } else if job.isAgent {
            Text(PawL10n.tr("用 \(job.agent ?? "Agent") 画好四组动作。爪爪会自动检查工作区里的 output 文件夹。",
                            "Use \(job.agent ?? "your agent") to draw four groups. Pawside watches the output folder."))
            Button(copied ? PawL10n.tr("已复制", "Copied") : PawL10n.tr("复制提示词", "Copy prompt")) {
                maker.copyPrompt()
                copied = true
            }.buttonStyle(PawSoftButtonStyle(compact: true))
        } else if maker.running {
            Text(PawL10n.tr("每组 12 个姿态，收起窗口后会继续处理。", "Each group has 12 poses. Processing continues while this window is hidden."))
        } else if previewReady {
            Text(PawL10n.tr("第一组已完成。满意后再生成剩下的三组，服务商可能继续计费。",
                            "Review the first group before generating the other three. Additional charges may apply."))
        } else {
            Text(PawL10n.tr("核对下方接口再继续。会保留已完成的动作，新请求可能计费。",
                            "Check the endpoint below before resuming. Completed groups are kept. New requests may incur charges."))
        }
    }

    private func group(_ index: Int, active: Int?) -> some View {
        let complete = maker.frames[index] != nil
        let current = maker.drawing == index
        let status = complete ? PawL10n.tr("12 帧 · 预览", "12 poses · Preview")
            : current ? PawL10n.tr("正在生成", "Generating") : PawL10n.tr("等待处理", "Pending")
        return Button { selected = index } label: {
            HStack(spacing: 10) {
                if current { ProgressView().controlSize(.small) }
                else {
                    Image(systemName: complete ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(complete ? PawTheme.mint : PawTheme.muted)
                }
                Text(PetMakerJob.titles[index]).font(.headline).foregroundStyle(PawTheme.ink).fixedSize()
                Spacer()
                Text(maker.issues[index] ?? status)
                    .foregroundStyle(maker.issues[index] == nil ? PawTheme.muted : PawTheme.danger)
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .padding(12).frame(maxWidth: .infinity)
            .background(LiquidGlassSurface(radius: 16, tint: active == index ? PawTheme.accentSoft : nil))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!complete)
    }

    private func resumeTitle(_ job: PetMakerJob) -> String {
        if job.isAgent { return PawL10n.tr("重新检查工作区", "Check workspace") }
        if job.previewFirst == true && maker.frames[0] == nil {
            return PawL10n.tr("继续生成预览", "Resume preview")
        }
        return PawL10n.tr("继续生成 \(4 - maker.frames.count) 组", "Generate \(4 - maker.frames.count) more")
    }

    @ViewBuilder private func jobActions(_ job: PetMakerJob) -> some View {
        if let index = job.redraw?.index ?? preparingRedraw {
            redrawActions(job, index: index)
        } else {
            projectActions(job)
        }
    }

    private func redrawActions(_ job: PetMakerJob, index: Int) -> some View {
        HStack(spacing: 10) {
            Button(PawL10n.tr("打开工作区", "Open folder")) { NSWorkspace.shared.open(job.folder) }
                .buttonStyle(PawSoftButtonStyle())
            Spacer()
            if job.redraw != nil {
                Button(PawL10n.tr("收起窗口", "Hide")) { state.showMaker = false }
                    .buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
                if !maker.running || maker.drawing != nil {
                    Button(maker.running ? PawL10n.tr("停止重画", "Stop redraw") : PawL10n.tr("保留原组", "Keep original")) {
                        if maker.running || job.hasPendingTask { confirmStopRedraw = true }
                        else { maker.finishRedraw(accept: false) }
                    }.buttonStyle(PawSoftButtonStyle()).accessibilityIdentifier("maker.keepOriginal")
                }
            } else {
                Button(PawL10n.tr("取消", "Cancel")) {
                    preparingRedraw = nil
                }.buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
            }
            if !maker.running {
                if maker.candidate != nil {
                    Button(PawL10n.tr("使用新组", "Use new group")) { maker.finishRedraw(accept: true) }
                        .buttonStyle(PawPrimaryButtonStyle()).accessibilityIdentifier("maker.acceptRedraw")
                } else if job.isAgent {
                    Button(job.redraw == nil ? PawL10n.tr("准备提示词", "Prepare prompt") : PawL10n.tr("检查新图", "Check new image")) {
                        maker.redraw(index)
                        preparingRedraw = nil
                    }.buttonStyle(PawPrimaryButtonStyle())
                } else {
                    Button(job.hasPendingTask ? PawL10n.tr("继续查询本组", "Check pending group") : PawL10n.tr("确认重画 1 组", "Redraw 1 group")) {
                        useAPI()
                    }.buttonStyle(PawPrimaryButtonStyle()).disabled(form.needsKey)
                        .accessibilityIdentifier("maker.confirmRedraw")
                }
            }
        }.disabled(maker.stopping)
    }

    private func projectActions(_ job: PetMakerJob) -> some View {
        HStack(spacing: 10) {
            if !maker.installed {
                Button(PawL10n.tr("取消制作", "Cancel project")) { confirmStop = true }
                    .buttonStyle(PawSoftButtonStyle(tint: PawTheme.danger))
                    .accessibilityIdentifier("maker.cancel")
            }
            Button(PawL10n.tr("打开工作区", "Open folder")) { NSWorkspace.shared.open(job.folder) }
                .buttonStyle(PawSoftButtonStyle())
            if !maker.running, let active, !job.hasPendingTask, !job.isAgent || maker.installed {
                Button(PawL10n.tr("重画本组…", "Redraw group…")) {
                    selected = active
                    copied = false
                    preparingRedraw = active
                }.buttonStyle(PawSoftButtonStyle()).accessibilityIdentifier("maker.redraw")
            }
            Spacer()
            Button(maker.installed ? PawL10n.tr("完成", "Done") : PawL10n.tr("收起窗口", "Hide")) {
                if maker.installed { close() } else { state.showMaker = false }
            }
            .buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
            if maker.installed {
                Button(PawL10n.tr("接回家", "Bring home")) { close(adopt: job.record) }
                    .buttonStyle(PawPrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("maker.adopt")
            } else if !maker.running {
                if !job.isAgent && form.needsKey {
                    Button(PawL10n.tr("填写密钥", "Enter key")) { focus = .key }
                        .buttonStyle(.plain).foregroundStyle(PawTheme.accent)
                }
                Button(resumeTitle(job)) {
                    if job.isAgent { maker.resume() } else { useAPI() }
                }.buttonStyle(PawPrimaryButtonStyle()).disabled(!job.isAgent && form.needsKey)
                    .accessibilityIdentifier("maker.resume")
            }
        }
        .disabled(maker.stopping)
    }

    private func useAPI(confirmed: Bool = false) {
        do {
            let destination = try form.configuration.validated()
            if let job = maker.job {
                if job.redraw != nil || preparingRedraw != nil { try job.checkRedrawEndpoint(destination.endpoint) }
                else { try job.checkTaskEndpoint(destination.endpoint) }
                if !confirmed && job.apiSettings?.endpoint != destination.endpoint {
                    confirmEndpoint = true
                    return
                }
            }
            let api = try form.remember ? form.save() : form.configuration.client(newKey: form.key)
            if let index = maker.job?.redraw?.index ?? preparingRedraw {
                maker.redraw(index, api: api)
                if maker.job?.redraw != nil { preparingRedraw = nil }
            } else if maker.job == nil {
                guard ready else { return }
                maker.start(name: name, dog: maker.dog, api: api, previewFirst: previewFirst)
            } else { maker.resume(api: api) }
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

private struct MakerComparison: View {
    let group: Int
    let original: [CGImage]
    let candidate: [CGImage]?
    let photos: [PhotoSource.Photo]
    @PawViewState private var useNew = true
    @PawViewState private var frame = 0
    @PawViewState private var photo = 0
    @PawViewState private var playing = false
    @PawViewState private var enlarged = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var frames: [CGImage] { useNew ? candidate ?? original : original }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(PetMakerJob.titles[group]).font(.headline).lineLimit(1)
                Spacer()
                if !photos.isEmpty {
                    Button { enlarged = true } label: {
                        Label(PawL10n.tr("对照", "Compare"), systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(PawSoftButtonStyle(compact: true))
                    .accessibilityIdentifier("maker.compare")
                }
            }
            preview
            controls
            if !photos.isEmpty { references }
        }
        .onAppear { playing = !reduceMotion }
        .onChange(of: reduceMotion) { _, reduced in if reduced { playing = false } }
        .onChange(of: candidate != nil) { _, _ in useNew = true }
        .task(id: playing) {
            while playing && !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
                frame = (frame + 1) % frames.count
            }
        }
        .sheet(isPresented: $enlarged) {
            VStack(spacing: 12) {
                HStack {
                    Text(PetMakerJob.titles[group]).font(.headline)
                    Spacer()
                    Button(PawL10n.tr("完成", "Done")) { enlarged = false }.keyboardShortcut(.cancelAction)
                }
                HStack(spacing: 20) {
                    VStack {
                        if photos.indices.contains(photo) {
                            Image(decorative: photos[photo].thumbnail, scale: 1).resizable().scaledToFit()
                                .accessibilityLabel(PawL10n.tr("参考照片", "Reference photo"))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        references
                    }.frame(width: 316)
                    VStack(spacing: 12) { preview; controls }.frame(width: 316)
                }
            }
            .padding(20).frame(width: 700, height: 452)
        }
    }

    private var preview: some View {
        Image(decorative: frames[frame], scale: 1).resizable().scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(PawL10n.tr("第 \(frame + 1) 个姿态", "Pose \(frame + 1)"))
    }

    private var references: some View {
        HStack(spacing: 6) {
            ForEach(photos.indices, id: \.self) { index in
                Button { photo = index; enlarged = true } label: {
                    Image(decorative: photos[index].thumbnail, scale: 1)
                        .resizable().scaledToFill().frame(width: 48, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(index == photo ? PawTheme.accent : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(PawL10n.tr("对照第 \(index + 1) 张照片", "Compare with photo \(index + 1)"))
            }
            if photos.count < 3 {
                Text(PawL10n.tr("参考照片", "Reference")).font(.callout).foregroundStyle(PawTheme.muted)
            }
        }
    }

    private func step(_ delta: Int) {
        playing = false
        frame = (frame + delta + frames.count) % frames.count
    }

    @ViewBuilder private var controls: some View {
        if candidate != nil {
            Picker(PawL10n.tr("对照版本", "Compare versions"), selection: $useNew) {
                Text(PawL10n.tr("原组", "Original")).tag(false)
                Text(PawL10n.tr("新组", "New")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
        }
        HStack(spacing: 8) {
            Button { step(-1) } label: { Image(systemName: "backward.frame.fill") }
                .accessibilityLabel(PawL10n.tr("上一帧", "Previous pose"))
            Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }
                .accessibilityLabel(playing ? PawL10n.tr("暂停", "Pause") : PawL10n.tr("播放", "Play"))
            Button { step(1) } label: { Image(systemName: "forward.frame.fill") }
                .accessibilityLabel(PawL10n.tr("下一帧", "Next pose"))
            Text("\(frame + 1) / \(frames.count)").monospacedDigit().font(.callout)
        }.buttonStyle(PawSoftButtonStyle(compact: true))
    }
}
