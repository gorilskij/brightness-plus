import Cocoa

/// Intercepts the brightness keys before the system sees them. Needs the Accessibility permission.
final class KeyTap {
    /// Return true to swallow the key (the system then neither changes brightness nor shows its overlay).
    var onKey: ((_ up: Bool, _ fine: Bool) -> Bool)?
    /// A key whose system overlay uses the same slot as ours was pressed (volume, mute, keyboard backlight).
    var onOtherOverlayKey: (() -> Void)?
    private var tap: CFMachPort?
    private var swallowedLastDown = false
    var isRunning: Bool { tap != nil }

    private static let systemDefined: UInt32 = 14      // NX_SYSDEFINED
    private static let brightnessUp = 2, brightnessDown = 3
    /// Sound up, sound down, mute, keyboard backlight up, down.
    private static let otherOverlayKeys: Set<Int> = [0, 1, 7, 21, 22]

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            Unmanaged<KeyTap>.fromOpaque(refcon!).takeUnretainedValue().handle(type: type, event: event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: CGEventMask(1 << Self.systemDefined), callback: callback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        return true
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type.rawValue == Self.systemDefined, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return pass }
        let key = (ns.data1 & 0xFFFF0000) >> 16
        let isDown = ((ns.data1 & 0xFF00) >> 8) == 0xA
        if Self.otherOverlayKeys.contains(key) {
            if isDown { onOtherOverlayKey?() }
            return pass
        }
        guard key == Self.brightnessUp || key == Self.brightnessDown else { return pass }
        // A key-up follows whatever we did with its key-down.
        guard isDown else { return swallowedLastDown ? nil : pass }
        let fine = ns.modifierFlags.contains(.option) && ns.modifierFlags.contains(.shift)
        swallowedLastDown = onKey?(key == Self.brightnessUp, fine) == true
        return swallowedLastDown ? nil : pass
    }
}
