import ApplicationServices
import Foundation

struct InputGeometry {
    var field: CGRect?
    var caret: CGRect?

    // top is the primary screen's AppKit maxY, even for a field on another display.
    static func read(pid: pid_t, top: Double) -> InputGeometry {
        guard pid > 0, top.isFinite, AXIsProcessTrusted() else { return InputGeometry() }

        let app = AXUIElementCreateApplication(pid)
        let timeout: Float = 0.04
        var focus: CFTypeRef?
        guard AXUIElementSetMessagingTimeout(app, timeout) == .success,
              AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focus) == .success,
              let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() else { return InputGeometry() }

        let element = focus as! AXUIElement
        var owner: pid_t = 0
        guard AXUIElementSetMessagingTimeout(element, timeout) == .success,
              AXUIElementGetPid(element, &owner) == .success, owner == pid else { return InputGeometry() }

        // Fetch in one round trip. Unsupported attributes yield individual error values.
        let attributes = [kAXRoleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXSelectedTextRangeAttribute]
        var batch: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, [], &batch) == .success,
              let batch, CFArrayGetCount(batch) == attributes.count else { return InputGeometry() }
        let values = batch as NSArray
        let role = values[0] as? String ?? ""
        let range = value(values[3] as CFTypeRef, .cfRange)
        guard range != nil || [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role)
        else { return InputGeometry() }

        var result = InputGeometry()
        var position = CGPoint.zero
        var size = CGSize.zero
        if let p = value(values[1] as CFTypeRef, .cgPoint), AXValueGetValue(p, .cgPoint, &position),
           let s = value(values[2] as CFTypeRef, .cgSize), AXValueGetValue(s, .cgSize, &size), size.width > 0 {
            result.field = convert(CGRect(origin: position, size: size), top: top)
        }

        // Pass the selection indices straight back to AX, including a collapsed selection.
        var selection = CFRange()
        var bounds: CFTypeRef?
        var rect = CGRect.zero
        if let range, AXValueGetValue(range, .cfRange, &selection),
           selection.location >= 0, selection.location != NSNotFound, selection.length >= 0,
           AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                      range, &bounds) == .success,
           let box = value(bounds, .cgRect), AXValueGetValue(box, .cgRect, &rect) {
            result.caret = convert(rect, top: top)
        }
        return result
    }

    private static func value(_ raw: CFTypeRef?, _ type: AXValueType) -> AXValue? {
        guard let raw, CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        let value = raw as! AXValue
        return AXValueGetType(value) == type ? value : nil
    }

    private static func convert(_ rect: CGRect, top: Double) -> CGRect? {
        let y = top - rect.origin.y - rect.size.height
        guard rect.origin.x.isFinite, y.isFinite, rect.size.width.isFinite, rect.size.width >= 0,
              rect.size.height.isFinite, rect.size.height > 0 else { return nil }
        return CGRect(x: rect.origin.x, y: y, width: rect.size.width, height: rect.size.height)
    }
}
