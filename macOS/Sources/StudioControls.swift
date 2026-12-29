import AppKit

// Both editions use the same keyboard routing for the house and its text fields.
final class StudioWindow:NSWindow {
    var shortcut:((NSEvent) -> Bool)?
    var escape: (() -> Bool)?
    private var skipReplyClick = false
    private var beganWithMarkedText = false
    var isComposing: Bool {
        beganWithMarkedText || (firstResponder as? NSTextView)?.hasMarkedText() == true
    }
    var canConfirmReply: Bool { !skipReplyClick && !isComposing }

    override func sendEvent(_ event: NSEvent) {
        // An IME can clear its marked range before dispatch finishes.
        let previous = beganWithMarkedText
        if event.type == .keyDown { beganWithMarkedText = isComposing }
        // A click may finish an input-method candidate before SwiftUI runs
        // the button's action. That click belongs to the editor.
        if event.type == .leftMouseDown || event.type == .leftMouseUp {
            skipReplyClick = (event.type == .leftMouseUp && skipReplyClick) ||
                isComposing || event.clickCount > 1 ||
                !event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
        }
        defer {
            beganWithMarkedText = previous
            if event.type == .leftMouseUp { skipReplyClick = false }
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) {
        guard attachedSheet == nil, !isComposing else { return }
        if escape?() != true { performClose(sender) }
    }
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection([.command,.option,.control,.shift])
        if isComposing { return false }
        if let editor = firstResponder as? NSTextView {
            let key = event.charactersIgnoringModifiers?.lowercased()
            if mods == .command {
                switch key {
                case "a": editor.selectAll(nil); return true
                case "c": editor.copy(nil); return true
                case "x": editor.cut(nil); return true
                case "v": editor.paste(nil); return true
                case "z": editor.undoManager?.undo(); return true
                default: break
                }
            } else if mods == [.shift, .command], key == "z" {
                editor.undoManager?.redo()
                return true
            }
        }
        if attachedSheet == nil {
            if shortcut?(event) == true { return true }
            if mods.isEmpty && event.keyCode == 53 {
                if !event.isARepeat { cancelOperation(nil) }
                return true
            }
            if mods == .command && event.charactersIgnoringModifiers == "w" {
                performClose(nil)
                return true
            }
        }
        return super.performKeyEquivalent(with:event)
    }
}
