import SwiftUI

/// Drafts belong to one specific wait, never to a display name or to the next
/// question in the queue. They are local UI state, outside the bridge API.
@MainActor
final class PawInboxDrafts: ObservableObject {
    struct Target: Hashable {
        let id: String
        let source: String
        let askedAt: Date?
        let desktop: Bool

        init(_ question: PawAskRequest) {
            id = question.id
            source = question.source
            askedAt = question.createdAt
            desktop = question.desktopTask == true
        }

        init(_ receiver: PawCommandReceiver) {
            id = receiver.id
            source = receiver.source
            askedAt = nil
            desktop = receiver.isDesktopTask
        }
    }

    struct Unsent: Identifiable {
        let id = UUID()
        let source: String
        let text: String
        let until: Date
        let desktop: Bool
        var unconfirmed = false
    }

    @Published private(set) var unsent: [Unsent] = []
    @Published private var editing: [Target: String] = [:]
    private var expiry: Task<Void, Never>?

    func field(_ target: Target, hub: PawBridgeHub) -> Binding<String> {
        Binding(get: { self.editing[target] ?? "" }, set: { value in
            // Discard late updates from an editor that has been replaced.
            guard hub.isRunning, hub.settings.allowInteractiveAsk, !target.desktop || hub.settings.allowCodexTasks,
                  self.isWaiting(target, hub: hub) else { return }
            self.editing[target] = value.isEmpty ? nil : value
        })
    }

    private func isWaiting(_ target: Target, hub: PawBridgeHub) -> Bool {
        if target.askedAt != nil {
            guard let question = hub.pendingAsk, question.allowInput else { return false }
            return Target(question) == target
        }
        return hub.receivers.contains { Target($0) == target }
    }

    func sync(_ hub: PawBridgeHub, now: Date = Date()) {
        guard hub.isRunning && hub.settings.enabled && hub.settings.allowInteractiveAsk else {
            if !editing.isEmpty { editing.removeAll() }
            if !unsent.isEmpty { unsent.removeAll() }
            expiry?.cancel()
            expiry = nil
            return
        }
        for (target, value) in editing where !isWaiting(target, hub: hub) {
            editing[target] = nil
            if target.desktop && !hub.settings.allowCodexTasks { continue }
            if target.askedAt != nil, let status = hub.resolvedAskStatus(id: target.id),
               status == "answered" || status == "dismissed" { continue }
            retain(value, for: target, now: now)
        }
        let paused = !hub.settings.allowCodexTasks
        if unsent.contains(where: { $0.until <= now || (paused && $0.desktop) }) {
            unsent.removeAll { $0.until <= now || (paused && $0.desktop) }
            scheduleExpiry()
        }
    }

    /// A successful handoff synchronously removes the receiver and refreshes
    /// the UI. Pull the draft out before that refresh, restoring it on failure.
    func send(_ text: String, to receiver: PawCommandReceiver, hub: PawBridgeHub) -> Bool {
        let target = Target(receiver)
        guard isWaiting(target, hub: hub) else { return false }
        let draft = editing.removeValue(forKey: target)
        if hub.sendCommand(text, to: receiver.id) { return true }
        if let draft {
            editing[target] = draft
            sync(hub)
        }
        return false
    }

    func end(_ receiver: PawCommandReceiver, hub: PawBridgeHub) {
        if !receiver.isDesktopTask { editing[Target(receiver)] = nil }
        hub.cancelListener(id: receiver.id)
    }

    func discard(_ item: Unsent) {
        unsent.removeAll { $0.id == item.id }
        scheduleExpiry()
    }

    func restoreUnsent(_ messages: [String], source: String, unconfirmedCount: Int = 0) {
        let now = Date()
        for (index, message) in messages.enumerated() {
            unsent.insert(Unsent(source: source, text: message, until: now.addingTimeInterval(300), desktop: true,
                                 unconfirmed: index < unconfirmedCount), at: 0)
        }
        if unsent.count > 20 { unsent.removeLast(unsent.count - 20) }
        scheduleExpiry()
    }

    private func retain(_ value: String, for target: Target, now: Date) {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        unsent.insert(Unsent(source: target.source, text: value, until: now.addingTimeInterval(300), desktop: target.desktop), at: 0)
        if unsent.count > 20 { unsent.removeLast() }
        scheduleExpiry()
    }

    private func scheduleExpiry() {
        expiry?.cancel()
        guard let deadline = unsent.map(\.until).min() else { expiry = nil; return }
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow))) }
            catch { return }
            self?.unsent.removeAll { $0.until <= Date() }
            self?.scheduleExpiry()
        }
    }
}
