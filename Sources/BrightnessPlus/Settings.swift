import Foundation
import ServiceManagement

final class Settings: ObservableObject {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    static let dimStepsRange = 3...16
    static let boostStepsRange = 3...16
    static let maxBoostRange: ClosedRange<Double> = 1.5...4
    static let minBrightnessRange: ClosedRange<Double> = 0.02...0.5

    /// Segments below the normal range.
    @Published var dimSteps: Int { didSet { defaults.set(dimSteps, forKey: "dimSteps") } }
    /// Segments above the normal range.
    @Published var boostSteps: Int { didSet { defaults.set(boostSteps, forKey: "boostSteps") } }
    /// Brightness multiplier at the top of the boost range (also limited by what the display grants).
    @Published var maxBoost: Double { didSet { defaults.set(maxBoost, forKey: "maxBoost") } }
    /// Brightness multiplier at the bottom of the dim range (an empty bar).
    @Published var minBrightness: Double { didSet { defaults.set(minBrightness, forKey: "minBrightness") } }
    @Published var resetBoostOnWake: Bool { didSet { defaults.set(resetBoostOnWake, forKey: "resetBoostOnWake") } }
    @Published var resetDimOnWake: Bool { didSet { defaults.set(resetDimOnWake, forKey: "resetDimOnWake") } }

    private init() {
        defaults.register(defaults: [
            "dimSteps": 6, "boostSteps": 8, "maxBoost": 4.0, "minBrightness": 0.02,
            "resetBoostOnWake": true, "resetDimOnWake": false,
        ])
        dimSteps = min(max(defaults.integer(forKey: "dimSteps"), Self.dimStepsRange.lowerBound), Self.dimStepsRange.upperBound)
        boostSteps = min(max(defaults.integer(forKey: "boostSteps"), Self.boostStepsRange.lowerBound), Self.boostStepsRange.upperBound)
        maxBoost = min(max(defaults.double(forKey: "maxBoost"), Self.maxBoostRange.lowerBound), Self.maxBoostRange.upperBound)
        minBrightness = min(max(defaults.double(forKey: "minBrightness"), Self.minBrightnessRange.lowerBound), Self.minBrightnessRange.upperBound)
        resetBoostOnWake = defaults.bool(forKey: "resetBoostOnWake")
        resetDimOnWake = defaults.bool(forKey: "resetDimOnWake")
    }

    // MARK: Launch at login

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSLog("brightness+: could not change launch at login: \(error.localizedDescription)")
            }
        }
    }
}
