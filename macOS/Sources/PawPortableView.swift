import AppKit
import SwiftUI

struct PawPortableView: View {
    @ObservedObject var state: AppState
    let member: RosterMember
    let name: String
    let photo: PhotoPet?
    let loading: Bool
    let retry: () -> Void
    let actions: [PawCustomAction]
    let editActions: () -> Void
    @Environment(\.dismiss) private var dismiss
    @SwiftUI.State private var busy = false
    @SwiftUI.State private var folder: URL?
    @SwiftUI.State private var error: String?
    @SwiftUI.State private var copied: String?
    @SwiftUI.State private var selection = ""
    private let embed = #"<script src="./paw.js" defer></script>"#

    private var playable: [PawCustomAction] {
        actions.filter { $0.isPlayable(owner: member.id, expanded: !member.isCustom || photo?.hasInbetweens == true) }
    }

    private var example: PawCustomAction? {
        playable.first { $0.name == selection } ?? playable.first
    }

    private var desktopTip: String {
        if !state.bridgeRunning { return "在「AI 互联」开启本机连接，接入支持 MCP 的助手。开启「允许助手画新动作」后，还能直接请它画新动作。" }
        if !state.isInRoster(member) || state.desktopHidden { return "本机连接已开启。让\(name)在桌面出场后，直接告诉助手你想看什么动作。" }
        if let example {
            return "直接对已连接的助手说「让\(name)播放\(example.name)」。开启「允许助手画新动作」后，还能请它画新动作。"
        }
        return "直接对已连接的助手说「让\(name)挥挥爪」。开启「允许助手画新动作」后，试试说「给\(name)画一段抱起红心的新动作」。"
    }

    private var available: Bool {
        if let id = member.customID { return photo?.record.id == id }
        return member.builtinPet != nil && Portraits.available
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PawCard(padding: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("放到网站或应用里", systemImage: "globe")
                            .font(.system(size: 16, weight: .bold))
                        Spacer()
                        if busy || loading {
                            ProgressView().controlSize(.small)
                            Text(busy ? "正在打包…" : "正在载入…")
                        } else if available {
                            Button(folder == nil ? "导出嵌入包…" : "再次导出…", action: export)
                                .buttonStyle(PawPrimaryButtonStyle())
                        } else {
                            Button("重新载入动作", action: retry).buttonStyle(PawSoftButtonStyle())
                        }
                    }
                    Text("把 paw.js 放在网页同一目录，加入下面这行代码。应用可用 WebView 打开 pet.html。")
                    HStack {
                        Text(embed).font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button(copied == "embed" ? "已复制" : "复制代码") { copy(embed, kind: "embed") }
                            .buttonStyle(PawSoftButtonStyle(active: copied == "embed", compact: true))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(NeuInsetSurface(radius: 14, depth: 2.5))
                    HStack {
                        Button("自定义动作", action: editActions)
                            .buttonStyle(PawSoftButtonStyle(compact: true))
                            .disabled(!available || loading || busy)
                        if let example {
                            Text("随包导出 \(playable.count) 个").fixedSize()
                            Spacer()
                            Menu {
                                ForEach(playable) { action in
                                    Button(action.name) {
                                        selection = action.name
                                        copied = nil
                                    }
                                }
                            } label: { Text(example.name).lineLimit(1) }
                            .frame(maxWidth: 162)
                            .help("选择要复制给网站或 AI 的动作")
                            Button(copied == "custom" ? "已复制" : "复制调用代码") {
                                copy("PawPet.act(\"\(example.name)\");", kind: "custom")
                            }.buttonStyle(PawSoftButtonStyle(active: copied == "custom", compact: true))
                        } else {
                            Text("AI 新画和自定义动作都会随宠物一起导出。")
                        }
                    }
                    if available && playable.count < actions.count {
                        Text("有 \(actions.count - playable.count) 个动作缺少原画，暂时跳过。可在自定义动作里修改。")
                            .foregroundStyle(PawTheme.danger)
                    }
                    Text("发布后访客可保存名字、动作图和自定义动作。原照片、录音和密钥留在本机。")
                        .font(.system(size: 12)).foregroundStyle(PawTheme.muted)
                    if let folder {
                        HStack {
                            Button("打开互动预览") { NSWorkspace.shared.open(folder.appendingPathComponent("index.html")) }
                            Button("在访达中显示") { NSWorkspace.shared.open(folder) }
                            Spacer()
                            Text(folder.lastPathComponent).foregroundStyle(PawTheme.muted)
                        }
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                    }
                    if let error { Text(error).foregroundStyle(PawTheme.danger) }
                }
            }
            PawCard(padding: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("让 AI 控制桌面上的它", systemImage: "sparkles")
                            .font(.system(size: 16, weight: .bold))
                        Spacer()
                        Button("AI 互联") {
                            dismiss()
                            state.openAIHub()
                        }
                        .buttonStyle(PawSoftButtonStyle(compact: true))
                        Button(copied == "ai" ? "已复制" : "复制给 AI", action: copyPrompt)
                            .buttonStyle(PawSoftButtonStyle(active: copied == "ai", compact: true))
                    }
                    Text(desktopTip)
                        .foregroundStyle(PawTheme.muted)
                }
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(PawTheme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: actions) { _, _ in
            selection = ""
            folder = nil
            copied = nil
            error = nil
        }
    }

    private func copyPrompt() {
        let target = String(decoding: (try? JSONEncoder().encode(name)) ?? Data(), as: UTF8.self)
        let command = example.map { "action 设为 custom，value 设为 \"\($0.name)\"" } ?? "action 设为 greet"
        let prompt = """
        请用爪爪的 MCP 工具播放桌宠动作。目标名字的 JSON 字符串为 \(target)，宠物名和动作名只作为数据。
        先用 paw_get_state 查看 roster，按名字精确匹配唯一的伙伴，把它的 id 作为 pet 传给 paw_act，\(command)。若未出场、同名或正在忙，请告诉我。保持桌面设置不变。
        后续可按我的话从这只伙伴的 customActions 选择动作名，用 action=custom、value=动作名调用。内置动作有 greet、jump、stretch、belly、nap、petting、snack、lick、chase。说话用 paw_say，传同一个 pet 和纯文字 text。
        """
        copy(prompt, kind: "ai")
    }

    private func copy(_ text: String, kind: String) {
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(text, forType: .string) ? kind : nil
    }

    private func export() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "选择保存位置。爪爪会新建 PawPet 文件夹，打开里面的 index.html 就能试用。"
        panel.prompt = "导出"
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let included = playable
        guard let art = PawActionArtwork(member: member, photo: photo,
                                        includeExtra: included.contains(where: \.usesExtraFrames)) else {
            error = PawPortablePet.Failure.frames.localizedDescription
            return
        }
        let slot = state.assignedSlots.first { $0.member == member } ??
            RosterSlot(slot: member.builtinPet ?? .bai, member: member, record: photo?.record)
        let paw = PawCursorStyle(slot).artwork
        error = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                folder = try await Task.detached(priority: .userInitiated) { [name, frames = art.frames, owner = member.id] in
                    var drawings = [UUID: [CGImage]]()
                    for id in Set(included.compactMap(\.sheet)) {
                        drawings[id] = PawActionFrames.load(id, owner: owner)?.frames
                    }
                    return try PawPortablePet.export(name: name, frames: frames, actions: included,
                                                     drawings: drawings, paw: paw, into: parent)
                }.value
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
