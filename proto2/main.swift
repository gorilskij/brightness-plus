// Step-2 prototype: brightness keys walk one extended bar (dim | normal | boost),
// shown in a lookalike of the macOS brightness overlay.
// Build: swiftc -O proto2/main.swift -o proto2/hud-proto
// Run:   proto2/hud-proto            (needs Accessibility permission for the launching terminal)
//        proto2/hud-proto --demo 13  (just show the overlay at a fixed level, no key handling)
import Cocoa
import MetalKit
import SwiftUI

// MARK: - Private brightness API

private let displayServices = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
let getBrightnessFn = dlsym(displayServices, "DisplayServicesGetBrightness").map { unsafeBitCast($0, to: GetBrightnessFn.self) }
let setBrightnessFn = dlsym(displayServices, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: SetBrightnessFn.self) }

func systemBrightness(_ id: CGDirectDisplayID) -> Float? {
    var v: Float = 0
    guard let f = getBrightnessFn, f(id, &v) == 0 else { return nil }
    return v
}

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

// MARK: - HDR trigger: a 1pt window with EDR content in the top-left corner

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
        let r = TriggerRenderer(device: device)
        view.delegate = r
        w.contentView = view
        w.setFrame(frame, display: true)
        w.orderFrontRegardless()
        window = w
        renderer = r
    }
}

// MARK: - Overlay

final class HUDState: ObservableObject {
    @Published var filled: Double = 0   // in segments, across all zones
    @Published var dim = 6              // segments below the normal range
    @Published var boost = 8            // segments above it (0 on displays without HDR headroom)
    let normal = 16
    @Published var hovering = false     // pointer is over the overlay: show a continuous slider
    @Published var dragging = false

    var count: Int { dim + normal + boost }
    private func ticksBefore(_ i: Int) -> Int { (dim > 0 && i >= dim ? 1 : 0) + (boost > 0 && i >= dim + normal ? 1 : 0) }
    /// Left edge of segment i within the bar.
    func segStart(_ i: Int) -> CGFloat {
        CGFloat(i) * (HUDMetrics.segWidth + HUDMetrics.segGap) + CGFloat(ticksBefore(i)) * (HUDMetrics.tickSlot + HUDMetrics.segGap)
    }
    var barWidth: CGFloat { segStart(count - 1) + HUDMetrics.segWidth }
    func x(forLevel l: Double) -> CGFloat {
        let i = min(max(Int(l.rounded(.down)), 0), count - 1)
        return segStart(i) + CGFloat(min(max(l - Double(i), 0), 1)) * HUDMetrics.segWidth
    }
    func level(forX x: CGFloat) -> Double {
        for i in 0..<count {
            let a = segStart(i)
            if x < a { return Double(i) }
            if x <= a + HUDMetrics.segWidth { return Double(i) + Double((x - a) / HUDMetrics.segWidth) }
        }
        return Double(count)
    }
    var zoneTickCentres: [CGFloat] {
        var t: [CGFloat] = []
        if dim > 0 { t.append(segStart(dim) - HUDMetrics.segGap - HUDMetrics.tickSlot / 2) }
        if boost > 0 { t.append(segStart(dim + normal) - HUDMetrics.segGap - HUDMetrics.tickSlot / 2) }
        return t
    }
}

/// Measurements taken from the native overlay (points): 305x66 capsule, 16 segments over 214pt.
enum HUDMetrics {
    static let height: CGFloat = 66
    static let iconLeading: CGFloat = 21
    static let iconWidth: CGFloat = 28
    static let iconToBar: CGFloat = 13
    static let trailing: CGFloat = 29
    static let segWidth: CGFloat = 11.9
    static let segGap: CGFloat = 1.5
    static let segHeight: CGFloat = 4
    static let tickSlot: CGFloat = 6.5   // width a zone tick occupies between two segments
    static var barLeading: CGFloat { iconLeading + iconWidth + iconToBar }
    static let shadowPad: CGFloat = 24   // room around the capsule for the glass shadow
    static let screenRight: CGFloat = 12
    static let belowMenuBar: CGFloat = 10
}

struct Segment: View {
    let fill: Double
    var body: some View {
        ZStack(alignment: .leading) {
            Rectangle().fill(.white.opacity(0.2))
            Rectangle().fill(.white).frame(width: HUDMetrics.segWidth * min(max(fill, 0), 1))
        }
        .frame(width: HUDMetrics.segWidth, height: HUDMetrics.segHeight)
        .clipShape(RoundedRectangle(cornerRadius: 1.2))
    }
}

struct ZoneTick: View {
    var body: some View {
        Capsule().fill(.white.opacity(0.6))
            .frame(width: 1.5, height: 11)
            .padding(.horizontal, (HUDMetrics.tickSlot - 1.5) / 2)
    }
}

/// What the bar turns into while the pointer is over the overlay: a continuous track with a knob.
struct SliderBar: View {
    @ObservedObject var s: HUDState
    var body: some View {
        let x = s.x(forLevel: s.filled)
        ZStack(alignment: .leading) {
            Capsule().fill(.white.opacity(0.2)).frame(width: s.barWidth, height: HUDMetrics.segHeight)
            Capsule().fill(.white).frame(width: max(x, HUDMetrics.segHeight), height: HUDMetrics.segHeight)
            ForEach(s.zoneTickCentres, id: \.self) { c in
                Capsule().fill(.white.opacity(0.6)).frame(width: 1.5, height: 11).offset(x: c - 0.75)
            }
            Capsule().fill(.white.opacity(s.dragging ? 0.85 : 1))
                .frame(width: 19, height: 14)
                .scaleEffect(s.dragging ? 1.2 : 1)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 0.5)
                .offset(x: min(max(x - 9.5, -2), s.barWidth - 17))
        }
        .frame(width: s.barWidth, height: 20, alignment: .leading)
    }
}

struct HUDView: View {
    @ObservedObject var s: HUDState

    var body: some View {
        let content = HStack(spacing: 0) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: HUDMetrics.iconWidth)
                .padding(.leading, HUDMetrics.iconLeading)
                .padding(.trailing, HUDMetrics.iconToBar)
            ZStack(alignment: .leading) {
                HStack(spacing: HUDMetrics.segGap) {
                    ForEach(0..<s.count, id: \.self) { i in
                        if i == s.dim && s.dim > 0 || i == s.dim + s.normal { ZoneTick() }
                        Segment(fill: s.filled - Double(i))
                    }
                }
                .opacity(s.hovering ? 0 : 1)
                SliderBar(s: s).opacity(s.hovering ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.18), value: s.hovering)
            .animation(.easeOut(duration: 0.12), value: s.dragging)
            .padding(.trailing, HUDMetrics.trailing)
        }
        .frame(height: HUDMetrics.height)

        Group {
            if #available(macOS 26.0, *) {
                content.glassEffect(ProcessInfo.processInfo.environment["HUD_GLASS"] == "clear" ? .clear : .regular, in: Capsule())
            } else {
                content.background(.ultraThinMaterial, in: Capsule())
            }
        }
        .overlay {
            // The native overlay has a bright specular rim, strongest at top-left and bottom-right.
            Capsule().strokeBorder(
                LinearGradient(stops: [.init(color: .white.opacity(0.55), location: 0), .init(color: .white.opacity(0.08), location: 0.4),
                                       .init(color: .white.opacity(0.08), location: 0.6), .init(color: .white.opacity(0.4), location: 1)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .environment(\.colorScheme, .dark)
        .padding(HUDMetrics.shadowPad)
    }
}

/// Hosts the SwiftUI overlay and turns pointer hover/drag over the capsule into level changes.
final class HUDContainer: NSView {
    let state: HUDState
    var onDrag: ((Double) -> Void)?
    var onHoverChange: ((Bool) -> Void)?
    init(state: HUDState) {
        self.state = state
        super.init(frame: .zero)
        let host = NSHostingView(rootView: HUDView(s: state))
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([host.leadingAnchor.constraint(equalTo: leadingAnchor), host.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     host.topAnchor.constraint(equalTo: topAnchor), host.bottomAnchor.constraint(equalTo: bottomAnchor)])
    }
    required init?(coder: NSCoder) { fatalError() }

    var capsuleRect: NSRect { bounds.insetBy(dx: HUDMetrics.shadowPad, dy: HUDMetrics.shadowPad) }

    /// True if the point (view coordinates) is inside the capsule shape, not just its bounding rectangle.
    func capsuleContains(_ p: NSPoint) -> Bool {
        let r = capsuleRect, rad = r.height / 2
        let cx = min(max(p.x, r.minX + rad), r.maxX - rad)
        return hypot(p.x - cx, p.y - r.midY) <= rad
    }
    /// The slider track plus a little slack for the knob.
    var barRect: NSRect {
        let x0 = HUDMetrics.shadowPad + HUDMetrics.barLeading
        return NSRect(x: x0 - 10, y: bounds.midY - 12, width: state.barWidth + 20, height: 24)
    }

    /// Called while the overlay is visible. Hover is polled rather than tracked so the window can let
    /// clicks through everywhere outside the capsule shape.
    func pointerMoved(toScreen p: NSPoint) {
        guard let window, !state.dragging else { return }
        let inside = capsuleContains(convert(window.convertPoint(fromScreen: p), from: nil))
        window.ignoresMouseEvents = !inside
        setHover(inside)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func setHover(_ h: Bool) {
        guard state.hovering != h else { return }
        state.hovering = h
        onHoverChange?(h)
    }

    private func drag(_ e: NSEvent) {
        let x = convert(e.locationInWindow, from: nil).x - HUDMetrics.shadowPad - HUDMetrics.barLeading
        onDrag?(state.level(forX: x))
    }
    override func mouseDown(with e: NSEvent) {
        // Only the slider itself reacts; clicks elsewhere on the capsule are swallowed and do nothing.
        guard barRect.contains(convert(e.locationInWindow, from: nil)) else { return }
        state.dragging = true
        drag(e)
    }
    override func mouseDragged(with e: NSEvent) { if state.dragging { drag(e) } }
    override func mouseUp(with e: NSEvent) { state.dragging = false }
}

final class HUDWindow {
    let state = HUDState()
    let container: HUDContainer
    private let panel: NSPanel
    private var hideTimer: Timer?
    private var pointerTimer: Timer?

    init() {
        container = HUDContainer(state: state)
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = container
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        container.onHoverChange = { [weak self] hovering in
            if hovering { self?.hideTimer?.invalidate() } else { self?.scheduleHide() }
        }
    }

    func show(on screen: NSScreen, autoHide: Bool = true) {
        let size = container.fittingSize
        let pad = HUDMetrics.shadowPad
        let x = screen.frame.maxX - HUDMetrics.screenRight + pad - size.width
        let y = screen.visibleFrame.maxY - HUDMetrics.belowMenuBar + pad - size.height
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        if pointerTimer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.container.pointerMoved(toScreen: NSEvent.mouseLocation) }
            RunLoop.main.add(t, forMode: .common)
            pointerTimer = t
        }
        hideTimer?.invalidate()
        if autoHide && !state.hovering { scheduleHide() }
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            guard let self, !self.state.hovering else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; self.panel.animator().alphaValue = 0 },
                                                 completionHandler: {
                guard self.panel.alphaValue == 0 else { return }
                self.panel.orderOut(nil)
                self.pointerTimer?.invalidate(); self.pointerTimer = nil
            })
        }
    }
}

// MARK: - App

final class App: NSObject, NSApplicationDelegate {
    let minFactor: Float = 0.02   // darkest dim level, as a gamma multiplier
    let maxBoost: Float = 4       // top of the boost range; will become a setting
    let sysMin: Float = 1.0 / 16  // the normal range bottoms out at one tick, never backlight-off

    let displayID = CGMainDisplayID()
    var screen: NSScreen {
        NSScreen.screens.first { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID == displayID } ?? NSScreen.main!
    }
    var baseline: GammaTable?
    let trigger = HDRTrigger()
    let hud = HUDWindow()
    var applied: Float = 1
    var tap: CFMachPort?
    var statusItem: NSStatusItem?

    /// Position on the extended bar, in segments: [0, dim] dims, (dim, dim+16] is system brightness, above is boost.
    var level: Double = 0
    var dim: Double { Double(hud.state.dim) }
    var total: Double { Double(hud.state.dim + hud.state.normal + hud.state.boost) }

    func applicationDidFinishLaunching(_ n: Notification) {
        baseline = GammaTable.capture(displayID)
        if screen.maximumPotentialExtendedDynamicRangeColorComponentValue <= 1 { hud.state.boost = 0 }
        syncFromSystem()

        if let i = CommandLine.arguments.firstIndex(of: "--demo"), CommandLine.arguments.count > i + 1,
           let v = Double(CommandLine.arguments[i + 1]) {
            hud.state.filled = v
            hud.show(on: screen, autoHide: false)
            return
        }

        installTap()
        hud.container.onDrag = { [weak self] l in self?.setLevel(l) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "sun.max.circle", accessibilityDescription: "brightness+")
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit brightness+ prototype", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        // EDR headroom ramps up over a second or so after the trigger appears; keep the gamma factor following it.
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in self?.applyGamma() }
    }

    func applicationWillTerminate(_ n: Notification) { CGDisplayRestoreColorSyncSettings() }

    // MARK: Level <-> hardware

    var inNormalZone: Bool { level >= dim + 1 && level <= dim + 16 }

    func syncFromSystem() {
        let sys = Double(systemBrightness(displayID) ?? 0.5)
        level = max(dim + 1, dim + sys * 16)
    }

    func step(up: Bool, fine: Bool) {
        // In the normal zone the system may have moved brightness by itself (auto-brightness, Control Centre).
        if inNormalZone && applied == 1 { syncFromSystem() }
        let s = fine ? 0.25 : 1.0
        let next = up ? (level / s + 1e-3).rounded(.down) * s + s : (level / s - 1e-3).rounded(.up) * s - s
        setLevel(next)
        hud.show(on: screen)
    }

    func setLevel(_ new: Double) {
        level = min(max(new, 0), total)
        let sys = Float(min(max((level - dim) / 16, Double(sysMin)), 1))
        _ = setBrightnessFn?(displayID, sys)
        applyGamma()
        hud.state.filled = level
    }

    func applyGamma() {
        guard let baseline else { return }
        let s = screen
        var factor: Float = 1
        if level < dim + 1 {
            factor = minFactor + (1 - minFactor) * Float(level / (dim + 1))
        } else if level > dim + 16, hud.state.boost > 0 {
            let headroom = Float(s.maximumExtendedDynamicRangeColorComponentValue)
            let top = min(maxBoost, max(headroom, 1))   // never exceed what the display currently grants
            factor = 1 + Float((level - dim - 16) / Double(hud.state.boost)) * (top - 1)
        }
        trigger.set(on: level > dim + 16 && hud.state.boost > 0, screen: s)
        if factor != applied { baseline.apply(displayID, factor: factor); applied = factor }
    }

    // MARK: Brightness keys

    func installTap() {
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            let me = Unmanaged<App>.fromOpaque(refcon!).takeUnretainedValue()
            return me.handle(type: type, event: event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: CGEventMask(1 << 14), callback: callback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            fputs("Could not create the key event tap: grant Accessibility permission to the launching app.\n", stderr)
            NSApp.terminate(nil); return
        }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        fputs("key tap installed\n", stderr)
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let key = (ns.data1 & 0xFFFF0000) >> 16      // 2 = brightness up, 3 = brightness down
        let isDown = ((ns.data1 & 0xFF00) >> 8) == 0xA
        guard key == 2 || key == 3 else { return Unmanaged.passUnretained(event) }
        if isDown {
            let fine = ns.modifierFlags.contains(.option) && ns.modifierFlags.contains(.shift)
            step(up: key == 2, fine: fine)
        }
        return nil   // swallow, so the system neither changes brightness nor shows its own overlay
    }
}

for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { s in CGDisplayRestoreColorSyncSettings(); exit(128 + s) }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
