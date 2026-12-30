import SwiftUI

/// Both the wardrobe and the pointer settings edit the same per-pet draft.
/// Closing the sheet without saving leaves every live actor untouched.
struct PawAgentLooksView: View {
    let member: RosterMember
    let state: AppState
    @Environment(\.dismiss) private var dismiss
    @SwiftUI.State private var draft: PawAgentLooks
    @SwiftUI.State private var pointers: Bool
    @SwiftUI.State private var name = ""
    @SwiftUI.State private var source: PawPortraitSource?
    private let daily: PetWardrobe
    private let favorites: [PetWardrobe]
    private let suggestions: [PawLookTarget]

    init(member: RosterMember, state: AppState, pointers: Bool = false) {
        self.member = member
        self.state = state
        _draft = SwiftUI.State(initialValue: .load(member))
        _pointers = SwiftUI.State(initialValue: pointers)
        daily = state.wardrobe(for: member)
        favorites = prefs.data(forKey: "PawFavoriteLooksV1." + member.id)
            .flatMap { try? JSONDecoder().decode([PetWardrobe].self, from: $0) } ?? []
        var detected: [PawLookTarget] = []
#if !PAW_LITE
        if let hub = state.bridgeHub, hub.settings.enabled, !hub.quiet {
            let sources = hub.activeStatuses.filter { $0.pluginID == nil }.map(\.source)
                + hub.receivers.filter { !$0.isDesktopTask }.map(\.source)
                + [hub.activeBubble?.source, hub.pendingAsk?.source].compactMap { $0 }
            for raw in sources where hub.codex.taskName(for: raw) == nil {
                if let target = PawLookTarget.named(raw), !detected.contains(where: { $0.id == target.id }) {
                    detected.append(target)
                }
            }
        }
#endif
        suggestions = detected
    }

    private var record: PetRecord? { member.customID.flatMap { state.record(for: $0) } }
    private var petName: String { record?.name ?? member.builtinPet?.name ?? "伙伴" }
    private var newAgent: PawLookTarget? {
        guard let target = PawLookTarget.named(name),
              !draft.agents.contains(where: { $0.id == target.id }) else { return nil }
        return target
    }
    private var rows: [PawLookTarget] {
        pointers ? (1...PawAgentLooks.palette.count).map(PawLookTarget.codexSlot) : draft.agents
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(petName) 的 Agent 穿搭").font(.title2.weight(.semibold)).lineLimit(1)
                Spacer()
                Toggle("分别穿搭", isOn: $draft.enabled).toggleStyle(.switch).controlSize(.small)
            }
            Picker("穿搭对象", selection: $pointers) {
                Text("按 Agent").tag(false)
                Text("Codex 任务与指针").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden()
            Text(!draft.enabled ? "所有 Agent 和宠物鼠标都跟随日常穿搭。已选的搭配会保留。"
                 : pointers ? "任务和指针各自按出现顺序编号。两边的第 1 套都沿用 Codex 穿搭。"
                 : "按 Agent 名称匹配。互动结束后，\(petName) 会换回日常穿搭。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(rows) { target in
                            row(target).id(target.id)
                        }
                    }.padding(.trailing, 3)
                }
                .scrollBounceBehavior(.basedOnSize)
                .disabled(!draft.enabled)
                .onChange(of: draft.names) { previous, current in
                    if current.count > previous.count, let last = draft.agents.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
            if !pointers { addAgent.disabled(!draft.enabled) }
            Divider()
            HStack {
                Button("恢复自动搭配") {
                    for target in rows { draft[target] = .automatic }
                    draft.enabled = true
                }
                .help("将当前列表恢复为自动搭配，保留已添加的 Agent")
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if !pointers && draft.enabled { add() }
                    draft.save(member)
                    state.wardrobeRevision &+= 1
                    state.onWardrobeChanged?()
                    dismiss()
                }
                .disabled(!pointers && draft.enabled && !name.isEmpty && newAgent == nil)
                .keyboardShortcut(.defaultAction).accessibilityIdentifier("agent.looks.save")
            }
        }
        .padding(22).frame(width: 536, height: 474)
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: member) {
            let custom: PhotoPet?
            if let record { custom = await PetAvatarCache.shared.previewPet(record) }
            else { custom = nil }
            if !Task.isCancelled { source = PawPortraitSource(member: member, custom: custom) }
        }
    }

    private var addAgent: some View {
        HStack {
            TextField("输入 Agent 名称，例如「写作助手」", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { add() }
                .accessibilityIdentifier("agent.looks.source")
            let fresh = suggestions.filter { agent in !draft.agents.contains { $0.id == agent.id } }
            if !fresh.isEmpty {
                Menu("正在使用") {
                    ForEach(fresh) { agent in Button(agent.title) { draft.add(agent) } }
                }.fixedSize()
            }
            Button("添加") { add() }.disabled(newAgent == nil)
            if !name.isEmpty && newAgent == nil {
                let hint = PawLookTarget.named(name) == nil ? "请填写 1 到 48 字的单行名称" : "已在列表中"
                Text(hint).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func add() {
        guard let newAgent else { return }
        draft.add(newAgent)
        name = ""
    }

    private func row(_ target: PawLookTarget) -> some View {
        let look = draft.wardrobe(for: target, daily: daily)
        let title = pointers && target == .codex ? "第 1 套 · Codex" : target.title
        return HStack(spacing: 12) {
            WardrobeThumbnail(source: source, look: look).frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).lineLimit(1).truncationMode(.middle).help(title)
                Text(look.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(look.summary)
            }
            Spacer(minLength: 0)
            lookPicker(for: target, title: title)
            if !pointers {
                Button { draft.remove(target) } label: {
                    Image(systemName: "minus.circle").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("移除 " + title).accessibilityLabel("移除 " + title)
                .opacity(target == .codex || target == .claude ? 0 : 1)
                .disabled(target == .codex || target == .claude)
                .accessibilityHidden(target == .codex || target == .claude)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(PawTheme.well, in: RoundedRectangle(cornerRadius: 12))
    }

    private typealias Item = (title: String, choice: PawAgentLooks.Choice)

    private func lookPicker(for target: PawLookTarget, title: String) -> some View {
        let items = options(for: target)
        let selection = Binding<Int>(
            get: { items.firstIndex { $0.choice == draft[target] } ?? 0 },
            set: { index in if items.indices.contains(index) { draft[target] = items[index].choice } })
        return Picker(title + " 的穿搭", selection: selection) {
            ForEach(items.indices, id: \.self) { index in Text(items[index].title).tag(index) }
        }.labelsHidden().frame(width: 157)
            .accessibilityIdentifier("agent.looks." + target.id)
    }

    private func options(for target: PawLookTarget) -> [Item] {
        var items: [Item] = [("自动搭配", .automatic), ("跟随日常", .daily)]
        items += WardrobePreset.all.map { ($0.title, .fixed($0.wardrobe)) }
        for (index, look) in favorites.enumerated() {
            let choice = PawAgentLooks.Choice.fixed(look.defaultFit)
            if !items.contains(where: { $0.choice == choice }) {
                items.append(("收藏 \(index + 1) · " + look.summary, choice))
            }
        }
        let snapshot = PawAgentLooks.Choice.fixed(daily.defaultFit)
        if !items.contains(where: { $0.choice == snapshot }) {
            items.append(("固定当前穿搭", snapshot))
        }
        let current = draft[target]
        if !items.contains(where: { $0.choice == current }) { items.append(("已保存的穿搭", current)) }
        return items
    }
}
