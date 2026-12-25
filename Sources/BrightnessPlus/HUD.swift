import Cocoa
import SwiftUI

// MARK: - Overlay

final class HUDState: ObservableObject {
    @Published var filled: Double = 0   // in segments, across all zones
    @Published var dim = 6              // segments below the normal range
    @Published var boost = 8            // segments above it (0 on displays without HDR headroom)
    let normal = BrightnessController.normalSteps
    @Published var hovering = false     // pointer is over the overlay: show a continuous slider
    @Published var dragging = false
    /// A system overlay (volume etc.) is on screen underneath ours: go opaque so it doesn't show through.
    @Published var covering = false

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
        .background { Capsule().fill(Color(white: 0.13)).opacity(s.covering ? 1 : 0) }
        .animation(.easeOut(duration: 0.25), value: s.covering)

        Group {
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular, in: Capsule())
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

enum SystemOverlay {
    /// Whether the system's own overlay (volume, keyboard backlight) is currently on screen in `slot`
    /// (screen coordinates, origin top-left). It can't be dismissed from outside, only detected.
    static func isVisible(in slot: CGRect) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains { w in
            guard w[kCGWindowOwnerName as String] as? String == "MenuBarAgent",
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let b = CGRect(dictionaryRepresentation: d) else { return false }
            return b.height > 60 && b.height < 250 && b.width < 700 && b.intersects(slot)
        }
    }
}

final class HUDWindow {
    let state = HUDState()
    let container: HUDContainer
    private var panel: NSPanel
    private var hideTimer: Timer?
    private var pointerTimer: Timer?
    private var pollCount = 0

    init() {
        container = HUDContainer(state: state)
        panel = Self.makePanel()
        panel.contentView = container
        container.onHoverChange = { [weak self] hovering in
            if hovering { self?.hideTimer?.invalidate() } else { self?.scheduleHide() }
        }
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        // NSPanel hides itself whenever its app is inactive, which a menu bar app almost always is.
        // Left on, the window server keeps it off every Space, so it only shows where it was first drawn.
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        return panel
    }

    /// Move the overlay into a new panel. After days of use the window server can end up listing a panel on
    /// a single Space although it is still flagged for all of them, and neither ordering it out and in nor
    /// setting collectionBehavior again repairs that. A new panel always starts out on every Space.
    private func renewPanel() {
        let old = panel
        old.contentView = nil
        old.close()
        panel = Self.makePanel()
        panel.contentView = container
    }

    func show(on screen: NSScreen, autoHide: Bool = true) {
        if !panel.isVisible { renewPanel() }
        let size = container.fittingSize
        let pad = HUDMetrics.shadowPad
        let x = screen.frame.maxX - HUDMetrics.screenRight + pad - size.width
        let y = screen.visibleFrame.maxY - HUDMetrics.belowMenuBar + pad - size.height
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; panel.animator().alphaValue = 1 }
        if pointerTimer == nil {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.poll() }
            RunLoop.main.add(t, forMode: .common)
            pointerTimer = t
        }
        updateCovering()
        hideTimer?.invalidate()
        if autoHide && !state.hovering { scheduleHide() }
    }

    private func poll() {
        container.pointerMoved(toScreen: NSEvent.mouseLocation)
        pollCount += 1
        if pollCount % 6 == 0 { updateCovering() }
    }

    private func updateCovering() {
        guard let primary = NSScreen.screens.first else { return }
        // Our capsule in the window list's coordinates (origin at the top-left of the primary screen).
        let c = panel.frame.insetBy(dx: HUDMetrics.shadowPad, dy: HUDMetrics.shadowPad)
        let slot = CGRect(x: c.minX, y: primary.frame.maxY - c.maxY, width: c.width, height: c.height)
        let covering = SystemOverlay.isVisible(in: slot)
        if state.covering != covering { state.covering = covering }
    }

    /// Remove the overlay at once, with no fade (another system overlay is taking the slot).
    func hideNow() {
        hideTimer?.invalidate()
        pointerTimer?.invalidate(); pointerTimer = nil
        state.hovering = false
        state.dragging = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0
        panel.orderOut(nil)
    }

    private func scheduleHide() {
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.6, repeats: false) { [weak self] _ in
            guard let self, !self.state.hovering else { return }
            let fading = self.panel
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.35; fading.animator().alphaValue = 0 },
                                                 completionHandler: {
                // Shown again meanwhile, possibly in a new panel.
                guard self.panel === fading, fading.alphaValue == 0 else { return }
                self.panel.orderOut(nil)
                self.pointerTimer?.invalidate(); self.pointerTimer = nil
            })
        }
    }
}
