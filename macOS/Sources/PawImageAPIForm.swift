import SwiftUI

@MainActor final class MakerForm: ObservableObject {
    @Published var configuration = PetImageEndpoint.load() {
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

struct MakerAPIFields: View {
    @ObservedObject var form: MakerForm
    @SwiftUI.State private var confirmRemoval = false
    private var keyPrompt: String {
        if form.saved { return "已保存密钥，留空沿用" }
        let local = PetImageEndpoint.isLocal(form.configuration.url?.host?.lowercased() ?? "")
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

struct PawActionAPIForm: View {
    let reason: String
    @StateObject private var form = MakerForm()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MakerAPIFields(form: form)
            HStack {
                Text("与桌宠制作共用本机设置。密钥保存在本机。")
                    .font(.callout).foregroundStyle(PawTheme.muted)
                Spacer()
                Button("取消") { dismiss() }.buttonStyle(PawSoftButtonStyle()).keyboardShortcut(.cancelAction)
                Button("保存设置") {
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
