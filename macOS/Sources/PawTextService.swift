import AppKit
import SwiftUI

/// A one-way macOS Service. Return to the source app immediately. Only the
/// local confirmation window can consume a listener, never the invoking app.
@MainActor
final class PawTextService: NSObject, NSWindowDelegate {
    private let hub: PawBridgeHub
    private let openHub: () -> Void
    private var panel: PawOverlayPanel?
    private var review: PawTextReview?
    private var present: (PawOverlayPanel) -> Void = { window in
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    init(hub: PawBridgeHub, openHub: @escaping () -> Void) {
        self.hub = hub
        self.openHub = openHub
    }

    @objc(pawSendSelection:userData:error:)
    func pawSendSelection(_ pasteboard: NSPasteboard, userData: String?,
                          error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        // Never replace an open draft under the user's pointer or carry an
        // earlier recipient across to a new selection.
        if review?.sent == true { panel?.close() }
        if let panel, let review {
            review.busy = true
            present(panel)
            return
        }
        let request = PawTextReview(pasteboard: pasteboard, hub: hub)
        let window = PawOverlayPanel(contentRect: .zero, styleMask: [.closable, .titled],
                                     backing: .buffered, defer: false)
        review = request
        panel = window
        window.title = "爪爪 · 发送所选文字"
        window.allowKeyFocus = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.hidesOnDeactivate = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        window.onEscape = { [weak window] in window?.close() }
        window.onKey = { [weak window] event in
            guard event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" else { return false }
            window?.close()
            return true
        }
        let view = PawTextReviewView(hub: hub, review: request, close: { [weak window] in
            window?.close()
        }, connect: { [weak self, weak window] in
            window?.close()
            self?.openHub()
        }, confirm: { [weak self, weak window, weak request] in
            guard let self, let window, let request, self.review === request,
                  window.isKeyWindow, !window.isComposing, !window.modifiedClick,
                  request.send(to: self.hub) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak window] in window?.close() }
        })
        let content = NSHostingView(rootView: view)
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
        present(window)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? PawOverlayPanel, panel === window else { return }
        window.contentView = nil
        review?.draft = ""
        review = nil
        panel = nil
    }
}

@MainActor
private final class PawTextReview: ObservableObject {
    static let limit = 240
    let recipients: [PawCommandReceiver]
    @Published var selectedID = ""
    @Published var draft = ""
    @Published var busy = false
    @Published private(set) var sent = false
    private(set) var explanation: String?
    private(set) var offerHub = false

    init(pasteboard: NSPasteboard, hub: PawBridgeHub) {
        recipients = hub.receivers.filter { $0.expiresAt > Date() }
        // Decline before requesting even a lazy pasteboard representation.
        if !hub.settings.enabled || !hub.settings.allowInteractiveAsk {
            explanation = "请在「AI 互联」开启「本机连接」和「提问和传话」，再重新选择文字。"
            offerHub = true
        } else if recipients.isEmpty {
            explanation = "还没有助手等待接收。请打开「AI 互联」连接助手，再重新选择文字。"
            offerHub = true
        } else if pasteboard.name != .general,
                  let text = pasteboard.string(forType: .string)
                    ?? pasteboard.string(forType: NSPasteboard.PasteboardType("public.plain-text")) {
            guard text.utf8.count <= 65_536 else {
                explanation = "所选内容过长，请重新选择一小段文字。每次最多发送 \(Self.limit) 字。"
                return
            }
            draft = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            if message.isEmpty {
                explanation = "选文里只有空白，请重新选择文字。"
                draft = ""
            } else if recipients.count == 1 {
                selectedID = recipients[0].id
            }
        } else {
            explanation = "请在原应用中选择一段纯文字，再使用这项服务。"
        }
    }

    var message: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    var selected: PawCommandReceiver? { recipients.first { $0.id == selectedID } }

    func warning(in hub: PawBridgeHub, now: Date) -> String? {
        if !hub.settings.enabled || !hub.settings.allowInteractiveAsk {
            return "互动已暂停，请恢复后再试。"
        }
        if let selected, selected.expiresAt <= now || hub.currentReceiver(selected) == nil {
            return recipients.count > 1 ? "连接已结束，请选择其他助手。" : "连接已结束，请重连后重新选文。"
        }
        if let selected, selected.isDesktopTask, hub.codex.pendingCount(for: selected.id) >= PawCodexTasks.maxPending {
            return "补充已排满，请等 Codex 取走再发。"
        }
        let text = message
        if text.isEmpty { return "请输入要发送的文字。" }
        if text.count > Self.limit { return "请删减 \(text.count - Self.limit) 字。" }
        if !PawBridgeJSON.validContent(text, limit: Self.limit) { return "请移除特殊控制字符。" }
        return nil
    }

    func send(to hub: PawBridgeHub) -> Bool {
        // The endpoint name is self-reported. Compare the immutable ID and
        // expiry too, so reconnecting under the same name cannot take a draft.
        guard !sent, explanation == nil, let selected, warning(in: hub, now: Date()) == nil,
              hub.sendCommand(message, to: selected.id) else { return false }
        sent = true
        draft = ""
        return true
    }
}

@MainActor
private struct PawTextReviewView: View {
    @ObservedObject var hub: PawBridgeHub
    @ObservedObject var review: PawTextReview
    let close: () -> Void
    let connect: () -> Void
    let confirm: () -> Void
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let reason = review.explanation {
                Label("选文尚未发送", systemImage: "pawprint.fill")
                    .font(.headline)
                Text(reason).foregroundStyle(PawTheme.muted)
                HStack {
                    Spacer()
                    Button("关闭", action: close).buttonStyle(PawActionButtonStyle(style: .secondary))
                    if review.offerHub {
                        Button("打开 AI 互联", action: connect).buttonStyle(PawActionButtonStyle(style: .primary))
                    }
                }
            } else {
                let destination = review.selected.map { hub.currentReceiver($0) ?? $0 }
                HStack(alignment: .firstTextBaseline) {
                    Label("发给", systemImage: "pawprint.fill").font(.headline).fixedSize()
                    // A native menu truncates long labels. Show the complete
                    // self-reported name as separate, wrapping text.
                    if let destination {
                        Text(verbatim: destination.displayName)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if review.recipients.count > 1 {
                        Menu(review.selected == nil ? "选择助手" : "切换") {
                            ForEach(review.recipients) { receiver in
                                let current = hub.currentReceiver(receiver) ?? receiver
                                let title = [current.displayName, current.displayDetails].filter { !$0.isEmpty }.joined(separator: " · ")
                                Button(title) { review.selectedID = receiver.id }
                                    .disabled(hub.currentReceiver(receiver) == nil)
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let destination, destination.isDesktopTask {
                        Text(verbatim: destination.displayDetails.isEmpty ? "Codex" : "Codex · " + destination.displayDetails)
                            .fontWeight(.medium)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("请核对会话。选中的文字可能会传到云端。")
                    } else {
                        Text("应用名称由对方提供，请核对。内容可能会传到云端。")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(PawTheme.muted)
                TextEditor(text: $review.draft)
                    .accessibilityLabel("要发送的文字")
                    .font(.system(size: 14))
                    .focused($editing)
                    .onAppear { DispatchQueue.main.async { editing = true } }
                    .autocorrectionDisabled()
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .frame(height: 126)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(PawTheme.border))
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let warning = review.warning(in: hub, now: timeline.date)
                    let canSend = warning == nil && review.selected != nil
                    HStack {
                        if let warning {
                            Text(warning).foregroundStyle(PawTheme.danger)
                        } else if review.busy {
                            Text("请先处理当前选文，再重新选择。")
                        } else if let selected = review.selected, selected.isDesktopTask {
                            let current = hub.currentReceiver(selected) ?? selected
                            Text(current.deliveryMode == .queue ? "Codex 将在下一次检查时取走" : "后台发送到当前任务")
                        } else if let selected = review.selected {
                            let left = max(0, Int(ceil(selected.expiresAt.timeIntervalSince(timeline.date))))
                            Text(String(format: "剩余 %d:%02d", left / 60, left % 60))
                        }
                        Spacer()
                        Text("\(review.message.count) / \(PawTextReview.limit)").monospacedDigit()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(PawTheme.muted)
                    HStack {
                        Spacer()
                        Button("取消", action: close).buttonStyle(PawActionButtonStyle(style: .secondary))
                        Button("确认发送", action: confirm)
                            .buttonStyle(PawActionButtonStyle(style: .primary))
                            .accessibilityLabel(destination.map { "确认发送给 " + $0.displayName } ?? "确认发送")
                            .disabled(!canSend)
                            .opacity(canSend ? 1 : 0.45)
                    }
                }
            }
        }
        .foregroundStyle(PawTheme.ink)
        .tint(PawTheme.accent)
        .padding(20)
        .frame(width: 408, alignment: .leading)
        .opacity(review.sent ? 0 : 1)
        .disabled(review.sent)
        .accessibilityHidden(review.sent)
        .overlay {
            if review.sent, let selected = review.selected {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(PawTheme.mint)
                    let current = hub.currentReceiver(selected) ?? selected
                    Text(current.isDesktopTask ? current.activeReceipt ?? current.sendingLabel : "已发给 \(current.displayName)")
                        .font(.headline)
                        .foregroundStyle(PawTheme.ink)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
        }
        .background(PawTheme.paper)
        .onChange(of: hub.settings.enabled && hub.settings.allowInteractiveAsk) { _, enabled in
            if !enabled && review.explanation == nil { close() }
        }
    }
}
