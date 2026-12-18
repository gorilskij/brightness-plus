import Cocoa
import Combine

/// Owns the position on the extended bar and turns it into system brightness, gamma and HDR state.
///
/// The position (`level`) is counted in segments:
///   [0, dim]              dim zone: system brightness pinned at one tick, gamma multiplier below 1
///   [dim+1, dim+16]       normal zone: plain system brightness, 1/16 per segment
///   (dim+16, dim+16+boost] boost zone: system brightness pinned at max, gamma multiplier above 1
final class BrightnessController {
    static let normalSteps = 16
    /// Gamma multiplier at the darkest dim level.
    static let minFactor: Float = 0.02
    /// The normal range bottoms out at one tick, so the backlight never switches off.
    static let sysMin: Float = 1.0 / 16

    let settings: Settings
    let hud = HUDWindow()
    let displayID: CGDirectDisplayID
    private let gamma: GammaController
    private let trigger = HDRTrigger()
    private var timer: Timer?
    private var tickCount = 0
    private var cancellables: Set<AnyCancellable> = []

    private(set) var level: Double = 0
    private var dim: Double { Double(hud.state.dim) }
    private var boost: Double { Double(hud.state.boost) }
    private var top: Double { dim + Double(Self.normalSteps) }
    private var total: Double { top + boost }
    private var floorLevel: Double { hud.state.dim > 0 ? 0 : 1 }

    var screen: NSScreen? { Displays.screen(for: displayID) }
    /// Whether this display can go brighter than its normal maximum at all.
    var boostAvailable: Bool { (screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1 }
    /// False when the display's brightness isn't ours to control (then the keys are left to the system).
    var canControl: Bool { SystemBrightness.get(displayID) != nil }

    init(settings: Settings) {
        self.settings = settings
        displayID = Displays.target
        gamma = GammaController(displayID: displayID)
        hud.state.dim = settings.dimSteps
        hud.state.boost = boostAvailable ? settings.boostSteps : 0
        syncFromSystem()
        hud.state.filled = level
        hud.container.onDrag = { [weak self] l in self?.setLevel(l) }

        settings.$dimSteps.combineLatest(settings.$boostSteps).dropFirst()
            .sink { [weak self] d, b in self?.reconfigure(dim: d, boost: b) }.store(in: &cancellables)
        settings.$maxBoost.dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.apply() } }.store(in: &cancellables)

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        ws.addObserver(self, selector: #selector(didWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        // HDR headroom ramps over a second or so and the system can move brightness by itself, so keep following.
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Zones

    private var inDimZone: Bool { level < dim + 1 }
    private var inBoostZone: Bool { level > top }
    private var inNormalZone: Bool { !inDimZone && !inBoostZone }

    /// Adopt whatever the system brightness currently is as our position in the normal zone.
    private func syncFromSystem() {
        let sys = Double(SystemBrightness.get(displayID) ?? 0.5)
        level = min(max(dim + sys * Double(Self.normalSteps), dim + 1), top)
    }

    // MARK: Changing the level

    /// One brightness-key press. `fine` is the Option+Shift quarter step.
    func step(up: Bool, fine: Bool) {
        // In the normal zone the system may have moved brightness itself (auto-brightness, Control Centre).
        if inNormalZone { syncFromSystem() }
        let s = fine ? 0.25 : 1.0
        let next = up ? (level / s + 1e-3).rounded(.down) * s + s : (level / s - 1e-3).rounded(.up) * s - s
        setLevel(next)
        showHUD()
    }

    func setLevel(_ new: Double) {
        level = min(max(new, floorLevel), total)
        SystemBrightness.set(displayID, pinnedSystemBrightness)
        apply()
        hud.state.filled = level
    }

    func showHUD() {
        if let screen { hud.show(on: screen) }
    }

    private var pinnedSystemBrightness: Float {
        Float(min(max((level - dim) / Double(Self.normalSteps), Double(Self.sysMin)), 1))
    }

    private func apply(force: Bool = false) {
        guard let screen else { return }
        var factor: Float = 1
        if inDimZone {
            factor = Self.minFactor + (1 - Self.minFactor) * Float(level / (dim + 1))
        } else if inBoostZone {
            // Never ask for more than the display currently grants, or highlights clip.
            let headroom = Float(screen.maximumExtendedDynamicRangeColorComponentValue)
            let cap = min(Float(settings.maxBoost), max(headroom, 1))
            factor = 1 + Float((level - top) / boost) * (cap - 1)
        }
        trigger.set(on: inBoostZone, screen: screen)
        gamma.apply(factor: factor, force: force)
    }

    private func tick() {
        guard !inNormalZone || gamma.applied != 1 || trigger.isOn else { return }
        apply()
        // In the extra zones the system level is pinned: undo auto-brightness and other outside changes.
        tickCount += 1
        if tickCount % 5 == 0, !inNormalZone, !hud.state.dragging,
           let sys = SystemBrightness.get(displayID), abs(sys - pinnedSystemBrightness) > 0.004 {
            SystemBrightness.set(displayID, pinnedSystemBrightness)
        }
    }

    // MARK: Settings and system events

    /// Step counts changed: keep the same brightness, expressed on the new bar.
    private func reconfigure(dim newDim: Int, boost newBoostSetting: Int) {
        let newBoost = boostAvailable ? newBoostSetting : 0
        let n = Double(Self.normalSteps)
        var newLevel: Double
        if inDimZone {
            newLevel = newDim > 0 ? level / (dim + 1) * Double(newDim + 1) : 1
        } else if inBoostZone {
            newLevel = Double(newDim) + n + (newBoost > 0 ? (level - top) / boost * Double(newBoost) : 0)
        } else {
            newLevel = Double(newDim) + (level - dim)
        }
        hud.state.dim = newDim
        hud.state.boost = newBoost
        if newLevel.isNaN { newLevel = Double(newDim) + n }
        setLevel(newLevel)
    }

    @objc private func didWake() {
        if inBoostZone && settings.resetBoostOnWake { setLevel(top) }
        if inDimZone && settings.resetDimOnWake { setLevel(dim + 1) }
        // The system restores its own gamma table around wake; put ours back once it has settled.
        for delay in [0.5, 2.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.apply(force: true) }
        }
    }

    @objc private func screensChanged() {
        let want = boostAvailable ? settings.boostSteps : 0
        if want != hud.state.boost { reconfigure(dim: hud.state.dim, boost: settings.boostSteps) }
        apply()
    }

    func shutdown() {
        timer?.invalidate()
        GammaController.restoreSystemDefaults()
    }
}
