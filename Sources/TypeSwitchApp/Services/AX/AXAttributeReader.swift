import ApplicationServices

protocol AXAttributeReading {
    func setTimeout(_ element: AXUIElement, _ timeout: Float) -> AXError
    func copyAttribute(_ element: AXUIElement, _ name: String) -> (AXError, CFTypeRef?)
    func isAttributeSettable(_ element: AXUIElement, _ name: String) -> (AXError, Bool)
}

struct SystemAXAttributeReader: AXAttributeReading {
    func setTimeout(_ element: AXUIElement, _ timeout: Float) -> AXError {
        AXUIElementSetMessagingTimeout(element, timeout)
    }

    func copyAttribute(_ element: AXUIElement, _ name: String) -> (AXError, CFTypeRef?) {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        return (result, value)
    }

    func isAttributeSettable(_ element: AXUIElement, _ name: String) -> (AXError, Bool) {
        var settable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(element, name as CFString, &settable)
        return (result, settable.boolValue)
    }
}
