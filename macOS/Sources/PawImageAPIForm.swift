import SwiftUI

@MainActor final class MakerForm: ObservableObject {
    @Published var configuration = PetImageEndpoint.load() {
        didSet {
            if configuration.endpoint != oldValue.endpoint {
                key = ""
                remember = false
                checkSavedKey()
            }
            feedback = nil
        }
    }
    @Published var key = ""
    @Published var feedback: String?
    @Published var saved = false
    @Published var remember = false

    var needsKey: Bool {
        guard let url = configuration.url else { return false }
        return !PetImageEndpoint.isLocal(url.host?.lowercased() ?? "") && !saved &&
            key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func checkSavedKey() {
        saved = !PetMakerSecret.read(configuration).isEmpty
    }

    func save() throws -> PetMakerAPI {
        let api = try configuration.save(newKey: key)
        configuration = api.settings
        key = ""
        checkSavedKey()
        return api
    }
}

struct MakerAPIFields: View {
    @ObservedObject var form: MakerForm
    var forJob = false
    var resuming = false
    var focus: FocusState<PetMakerModel.Requirement?>.Binding?
    @FocusState private var localFocus: PetMakerModel.Requirement?
    @PawViewState private var expanded = false
    @PawViewState private var confirmRemoval = false

    private var keyPrompt: String {
        if form.saved { return PawL10n.tr("留空使用已存密钥", "Leave blank to use the saved key") }
        let local = PetImageEndpoint.isLocal(form.configuration.url?.host?.lowercased() ?? "")
        if resuming && !local { return PawL10n.tr("继续前请重新输入密钥", "Re-enter your key to resume") }
        return local ? PawL10n.tr("可选", "Optional") : PawL10n.tr("粘贴服务商提供的密钥", "Paste your provider’s key")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Text(PawL10n.tr("服务商", "Provider")).font(.headline)
                Spacer()
                Button("APIMart") { form.configuration = .apiMart }
                    .buttonStyle(PawSoftButtonStyle(active: form.configuration == .apiMart, compact: true))
                Button("OpenAI") { form.configuration = .openAI }
                    .buttonStyle(PawSoftButtonStyle(active: form.configuration == .openAI, compact: true))
            }
            if forJob {
                DisclosureGroup(isExpanded: $expanded) {
                    advanced.padding(.top, 7)
                } label: {
                    Text(form.configuration.url?.host ?? PawL10n.tr("检查接口地址", "Check the endpoint"))
                        .font(.callout.weight(.medium)).lineLimit(2).textSelection(.enabled)
                    Text(form.configuration.model).font(.caption).foregroundStyle(PawTheme.muted).lineLimit(1)
                }
                .help(PawL10n.tr("编辑接口地址、模型和尺寸", "Edit endpoint, model and size"))
            } else { advanced }
            HStack {
                Text(PawL10n.tr("API 密钥", "API key"))
                SecureField(keyPrompt, text: $form.key)
                    .focused(focus ?? $localFocus, equals: .key)
                    .accessibilityLabel(PawL10n.tr("API 密钥", "API key"))
                    .accessibilityIdentifier("maker.key")
                if form.saved {
                    Button { confirmRemoval = true } label: { Image(systemName: "trash") }
                        .buttonStyle(.plain).pawHint(PawL10n.tr("删除此地址的本机密钥", "Remove the saved key for this endpoint"))
                }
            }
            if forJob {
                Toggle(PawL10n.tr("在本机文件中记住配置和密钥", "Save settings and key in a local file"), isOn: $form.remember)
                    .toggleStyle(.checkbox).font(.callout)
                    .help(PawL10n.tr("密钥以明文保存在仅当前账户可读写的文件中。", "The plain-text key file is readable and writable only by your account."))
            }
            if let feedback = form.feedback {
                Text(feedback).font(.callout).foregroundStyle(PawTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .textFieldStyle(.roundedBorder)
        .onAppear {
            form.checkSavedKey()
            if (try? form.configuration.validated()) == nil { expanded = true }
        }
        .alert(PawL10n.tr("删除这个接口的已存密钥？", "Remove the saved key for this endpoint?"), isPresented: $confirmRemoval) {
            Button(PawL10n.tr("删除密钥", "Remove key"), role: .destructive) {
                do {
                    try PetMakerSecret.save("", for: form.configuration)
                    form.saved = false
                    form.key = ""
                    form.feedback = PawL10n.tr("已删除这个地址的密钥。", "Saved key removed.")
                } catch { form.feedback = error.localizedDescription }
            }
            Button(PawL10n.tr("取消", "Cancel"), role: .cancel) {}
        }
    }

    private var advanced: some View {
        VStack(spacing: 8) {
            LabeledContent(PawL10n.tr("接口地址", "Endpoint")) {
                TextField("https://…/v1/images/edits", text: $form.configuration.endpoint)
                    .accessibilityLabel(PawL10n.tr("接口地址", "API endpoint"))
                    .accessibilityIdentifier("maker.endpoint")
            }
            HStack {
                Text(PawL10n.tr("模型", "Model"))
                TextField("gpt-image-1", text: $form.configuration.model)
                    .accessibilityLabel(PawL10n.tr("生图模型", "Image model"))
                Text(PawL10n.tr("尺寸", "Size"))
                TextField("1536x1024", text: $form.configuration.size).frame(width: 104)
                    .accessibilityLabel(PawL10n.tr("图片尺寸", "Image size"))
            }
        }
    }
}

struct PawActionAPIForm: View {
    let reason: String
    @StateObject private var form = MakerForm()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MakerAPIFields(form: form)
            HStack {
                Text(PawL10n.tr("与桌宠制作共用配置。密钥以明文保存在本机。", "Shared with the pet creator. Keys are saved as plain text on this Mac."))
                    .font(.callout).foregroundStyle(PawTheme.muted)
                Spacer()
                Button(PawL10n.tr("取消", "Cancel")) { dismiss() }.buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
                Button(PawL10n.tr("保存设置", "Save settings")) {
                    do { _ = try form.save(); dismiss() }
                    catch { form.feedback = error.localizedDescription }
                }.buttonStyle(PawPrimaryButtonStyle())
            }
        }
        .padding(24).frame(width: 570)
        .background(PawAtmosphericCanvas())
        .onAppear { if !reason.isEmpty { form.feedback = reason } }
    }
}
