import SwiftUI

/// Things the settings window shows that aren't stored preferences.
final class AppStatus: ObservableObject {
    @Published var keysActive = false
    @Published var boostAvailable = true
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status: AppStatus

    var body: some View {
        Form {
            Section("Extended range") {
                Stepper("Dim steps: \(settings.dimSteps)", value: $settings.dimSteps, in: Settings.dimStepsRange)
                LabeledContent("Minimum brightness") {
                    HStack {
                        Slider(value: $settings.minBrightness, in: Settings.minBrightnessRange)
                        Text(String(format: "%.0f%%", settings.minBrightness * 100)).monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                Stepper("Boost steps: \(settings.boostSteps)", value: $settings.boostSteps, in: Settings.boostStepsRange)
                    .disabled(!status.boostAvailable)
                LabeledContent("Maximum boost") {
                    HStack {
                        Slider(value: $settings.maxBoost, in: Settings.maxBoostRange, step: 0.25)
                        Text(String(format: "%.2f×", settings.maxBoost)).monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                .disabled(!status.boostAvailable)
                if !status.boostAvailable {
                    Text("This display has no HDR headroom, so only the dim range is available.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("After sleep") {
                Toggle("Turn off HDR boost", isOn: $settings.resetBoostOnWake)
                Toggle("Turn off extra dimming", isOn: $settings.resetDimOnWake)
            }

            Section("General") {
                Toggle("Launch at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
                LabeledContent("Brightness keys") {
                    if status.keysActive {
                        Text("Active").foregroundStyle(.secondary)
                    } else {
                        Button("Grant Accessibility access…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}
