import ApplicationServices

/// Typed reads of Accessibility attributes.
public nonisolated enum AXAttributes {
    public static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var error = AXError.success
        return attribute(name, of: element, error: &error)
    }

    /// Also tells an answer that did not come in time (`cannotComplete`) from an attribute that is not there.
    public static func attribute(_ name: String, of element: AXUIElement, error: inout AXError) -> CFTypeRef? {
        var value: CFTypeRef?
        error = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return error == .success ? value : nil
    }

    public static func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    public static func value<T: BitwiseCopyable>(_ value: CFTypeRef?, as type: AXValueType, initial: T) -> T? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = initial
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), type, &result) ? result : nil
    }

    public static func children(of element: AXUIElement) -> [AXUIElement] {
        attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? []
    }

    /// Top-left based on the primary screen, as Accessibility reports it.
    public static func frame(of element: AXUIElement) -> CGRect? {
        value(attribute("AXFrame", of: element), as: .cgRect, initial: CGRect.zero)
    }
}
