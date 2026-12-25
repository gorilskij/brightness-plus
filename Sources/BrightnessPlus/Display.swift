import Cocoa
import MetalKit

// MARK: - System brightness (private DisplayServices framework)

enum SystemBrightness {
    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getFn = dlsym(handle, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetFn.self) }
    private static let setFn = dlsym(handle, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetFn.self) }

    /// 0...1, or nil if this display's brightness can't be read (e.g. most external displays).
    static func get(_ id: CGDirectDisplayID) -> Float? {
        var v: Float = 0
        guard let getFn, getFn(id, &v) == 0 else { return nil }
        return v
    }

    static func set(_ id: CGDirectDisplayID, _ value: Float) {
        _ = setFn?(id, min(max(value, 0), 1))
    }
}

// MARK: - Display lookup

enum Displays {
    /// The built-in display if there is one, otherwise the main display.
    static var target: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == id }
    }
}

// MARK: - Gamma table

/// Scales the display's gamma table by one factor: below 1 dims, above 1 brightens (visible only in HDR mode).
final class GammaController {
    private var r = [CGGammaValue](repeating: 0, count: 256)
    private var g = [CGGammaValue](repeating: 0, count: 256)
    private var b = [CGGammaValue](repeating: 0, count: 256)
    private var count: UInt32 = 0
    private(set) var applied: Float = 1
    let displayID: CGDirectDisplayID

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
        captureBaseline()
    }

    /// Reads the current table as the neutral baseline. Only valid while our own factor is 1.
    func captureBaseline() {
        if CGGetDisplayTransferByTable(displayID, 256, &r, &g, &b, &count) != .success { count = 0 }
    }

    /// `force` re-sends the table even if the factor is unchanged, for when the system may have reset it.
    func apply(factor: Float, force: Bool = false) {
        guard count > 0, force || factor != applied else { return }
        let n = Int(count)
        let r2 = r[..<n].map { $0 * factor }, g2 = g[..<n].map { $0 * factor }, b2 = b[..<n].map { $0 * factor }
        CGSetDisplayTransferByTable(displayID, count, r2, g2, b2)
        applied = factor
    }

    static func restoreSystemDefaults() { CGDisplayRestoreColorSyncSettings() }
}

// MARK: - HDR trigger

/// A 1-point window showing HDR content in the top-left corner. Its presence makes macOS put the
/// display into HDR (EDR) mode, which is what lets gamma values above 1 show as extra brightness.
final class HDRTrigger {
    private final class Renderer: NSObject, MTKViewDelegate {
        let queue: MTLCommandQueue
        init(device: MTLDevice) { queue = device.makeCommandQueue()! }
        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        func draw(in view: MTKView) {
            guard let desc = view.currentRenderPassDescriptor,
                  let buf = queue.makeCommandBuffer(),
                  let enc = buf.makeRenderCommandEncoder(descriptor: desc) else { return }
            enc.endEncoding()
            if let d = view.currentDrawable { buf.present(d) }
            buf.commit()
        }
    }

    private var window: NSWindow?
    private var renderer: Renderer?
    private var lastBuilt = Date.distantPast
    var isOn: Bool { window != nil }

    func set(on: Bool, screen: NSScreen) {
        // Like the overlay's panel, this window can get stuck on one Space, which would end the boost on the
        // others. Only a new window fixes that (see HUDWindow.renewPanel).
        let stuck = window.map { !$0.isOnActiveSpace } ?? false && Date().timeIntervalSince(lastBuilt) > 1
        if on == isOn && !(on && stuck) { return }
        guard on else { window?.orderOut(nil); window = nil; renderer = nil; return }
        guard let device = MTLCreateSystemDefaultDevice() else { return }

        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - 1, width: 1, height: 1)
        let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()) + 1)
        w.ignoresMouseEvents = true
        w.hasShadow = false
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let view = MTKView(frame: NSRect(origin: .zero, size: frame.size), device: device)
        view.colorPixelFormat = .rgba16Float
        view.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        view.clearColor = MTLClearColor(red: 4, green: 4, blue: 4, alpha: 1)
        view.preferredFramesPerSecond = 5
        (view.layer as? CAMetalLayer)?.wantsExtendedDynamicRangeContent = true
        let r = Renderer(device: device)
        view.delegate = r
        w.contentView = view
        w.setFrame(frame, display: true)
        w.orderFrontRegardless()
        window?.orderOut(nil)   // a stuck one, removed only now so HDR mode doesn't drop out in between
        window = w
        lastBuilt = Date()
        renderer = r
    }
}
