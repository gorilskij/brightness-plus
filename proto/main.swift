// Step-1 prototype: one gamma multiplier that covers both effects.
//   factor < 1  -> software dimming below minimum brightness
//   factor > 1  -> HDR boost (needs the display in EDR mode, which a tiny HDR "trigger" window forces)
// Build: swiftc -O proto/main.swift -o proto/brightness-proto
import Cocoa
import MetalKit

// MARK: - Private brightness API (read-only here, to confirm we can see the system level)

typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
let getBrightness: GetBrightnessFn? = {
    guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
          let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
    return unsafeBitCast(sym, to: GetBrightnessFn.self)
}()

func systemBrightness(_ id: CGDirectDisplayID) -> Float? {
    var v: Float = 0
    guard let f = getBrightness, f(id, &v) == 0 else { return nil }
    return v
}

typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
let setBrightnessFn: SetBrightnessFn? = {
    guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
          let sym = dlsym(h, "DisplayServicesSetBrightness") else { return nil }
    return unsafeBitCast(sym, to: SetBrightnessFn.self)
}()

// MARK: - Gamma

struct GammaTable {
    var r = [CGGammaValue](repeating: 0, count: 256)
    var g = [CGGammaValue](repeating: 0, count: 256)
    var b = [CGGammaValue](repeating: 0, count: 256)
    var count: UInt32 = 0

    static func capture(_ id: CGDirectDisplayID) -> GammaTable? {
        var t = GammaTable()
        guard CGGetDisplayTransferByTable(id, 256, &t.r, &t.g, &t.b, &t.count) == .success, t.count > 0 else { return nil }
        return t
    }

    func apply(_ id: CGDirectDisplayID, factor: Float) {
        let n = Int(count)
        let r2 = r[..<n].map { $0 * factor }, g2 = g[..<n].map { $0 * factor }, b2 = b[..<n].map { $0 * factor }
        CGSetDisplayTransferByTable(id, count, r2, g2, b2)
    }
}

// MARK: - HDR trigger: a 1pt window with EDR content, tucked into the top-left corner

final class TriggerRenderer: NSObject, MTKViewDelegate {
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

final class HDRTrigger {
    private var window: NSWindow?
    private var renderer: TriggerRenderer?
    var isOn: Bool { window != nil }

    func set(on: Bool, screen: NSScreen) {
        if on == isOn { return }
        guard on else { window?.orderOut(nil); window = nil; renderer = nil; return }
        guard let device = MTLCreateSystemDefaultDevice() else { return }

        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - 1, width: 1, height: 1)
        let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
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
        let r = TriggerRenderer(device: device)
        view.delegate = r
        w.contentView = view
        w.setFrame(frame, display: true)
        w.orderFrontRegardless()
        window = w
        renderer = r
    }
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate {
    let minFactor: Float = 0.02
    let maxBoost: Float = 4   // top of the boost range; will become a setting
    var displayID: CGDirectDisplayID = CGMainDisplayID()
    var screen: NSScreen { NSScreen.screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == displayID } ?? NSScreen.main! }
    var baseline: GammaTable?
    let trigger = HDRTrigger()
    var applied: Float = 1
    var lastSlider: Float = 0.5
    let sysMin: Float = 1.0 / 16   // one tick on the system bar; 0 would turn the backlight off
    func sysToSlider(_ b: Float) -> Float { min(max((b - sysMin) / (1 - sysMin), 0), 1) }
    func sliderToSys(_ v: Float) -> Float { sysMin + min(max(v, 0), 1) * (1 - sysMin) }

    var panel: NSPanel!
    let slider = NSSlider(value: 0.5, minValue: -1, maxValue: 2, target: nil, action: nil)
    let info = NSTextField(labelWithString: "")

    func applicationDidFinishLaunching(_ n: Notification) {
        baseline = GammaTable.capture(displayID)

        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 190),
                        styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        panel.title = "Brightness+ prototype"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false

        slider.target = self; slider.action = #selector(tick)
        slider.isContinuous = true
        slider.numberOfTickMarks = 4   // marks at the two ends of the normal range
        slider.doubleValue = Double(sysToSlider(systemBrightness(displayID) ?? 0.5))
        lastSlider = Float(slider.doubleValue)
        let reset = NSButton(title: "Reset to normal (Esc)", target: self, action: #selector(resetFactor))
        reset.keyEquivalent = "\u{1b}"
        let ends = NSTextField(labelWithString: "dim below minimum   |   normal system brightness   |   HDR boost")
        ends.textColor = .secondaryLabelColor
        info.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        info.maximumNumberOfLines = 0

        let stack = NSStackView(views: [ends, slider, info, reset])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        slider.widthAnchor.constraint(equalToConstant: 428).isActive = true
        panel.contentView = stack
        // Quit only when the panel itself is closed (not when the HDR trigger window goes away).
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: .main) { _ in
            fputs("panel closed by user, quitting\n", stderr); NSApp.terminate(nil)
        }
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // EDR headroom ramps over a second or so and moves with system brightness, so re-apply continuously.
        Timer.scheduledTimer(timeInterval: 0.05, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
    }

    @objc func resetFactor() { slider.doubleValue = min(max(slider.doubleValue, 0), 1); tick() }

    @objc func tick() {
        guard let baseline else { info.stringValue = "Could not read the display's gamma table."; return }
        let s = screen
        let potential = Float(s.maximumPotentialExtendedDynamicRangeColorComponentValue)
        let current = Float(s.maximumExtendedDynamicRangeColorComponentValue)
        var v = Float(slider.doubleValue)

        // One bar: [-1,0) dims below minimum, [0,1] is the real system brightness, (1,2] is HDR boost.
        if v != lastSlider {
            _ = setBrightnessFn?(displayID, sliderToSys(v))
            lastSlider = v
        } else if v >= 0, v <= 1, let sys = systemBrightness(displayID), abs(sys - sliderToSys(v)) > 0.005 {
            // Brightness keys (or auto-brightness) moved the system level: follow it.
            v = sysToSlider(sys); slider.doubleValue = Double(v); lastSlider = v
        }
        let target: Float = v < 0 ? 1 + v * (1 - minFactor)
                          : v > 1 ? 1 + (v - 1) * (min(maxBoost, potential) - 1) : 1
        trigger.set(on: target > 1 && potential > 1, screen: s)
        // Never push the table past the headroom the display currently grants, or highlights clip.
        let factor = target > 1 ? min(target, max(current, 1)) : target
        if factor != applied { baseline.apply(displayID, factor: factor); applied = factor }

        let sys = systemBrightness(displayID).map { String(format: "%.3f", $0) } ?? "unavailable"
        info.stringValue = String(format: """
            system brightness : %@
            EDR headroom      : %.2fx now, %.2fx potential
            target factor     : %.3fx
            applied factor    : %.3fx%@
            """, sys, current, potential, target, factor, factor < target ? "  (limited by current headroom)" : "")
    }

    func applicationWillTerminate(_ n: Notification) { CGDisplayRestoreColorSyncSettings() }
}

for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { s in CGDisplayRestoreColorSyncSettings(); fputs("killed by signal \(s)\n", stderr); exit(128 + s) }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
