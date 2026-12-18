import SwiftUI

/// Things the settings window shows that aren't stored preferences.
final class AppStatus: ObservableObject {
    @Published var keysActive = false
    @Published var boostAvailable = true
}

/// A count with − and + buttons on the right.
struct StepCountRow: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Text("\(value)").monospacedDigit().frame(minWidth: 22, alignment: .trailing)
                ControlGroup {
                    Button { value -= 1 } label: { Image(systemName: "minus").frame(width: 22, height: 18) }
                        .disabled(value <= range.lowerBound)
                    Button { value += 1 } label: { Image(systemName: "plus").frame(width: 22, height: 18) }
                        .disabled(value >= range.upperBound)
                }
                .controlSize(.large)
                .fixedSize()
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status: AppStatus

    var body: some View {
        Form {
            Section("Extended range") {
                StepCountRow(title: "Dim steps", value: $settings.dimSteps, range: Settings.dimStepsRange)
                LabeledContent("Minimum dim") {
                    HStack {
                        Slider(value: $settings.minBrightness, in: Settings.minBrightnessRange)
                        Text(String(format: "%.0f%%", settings.minBrightness * 100)).monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                StepCountRow(title: "Boost steps", value: $settings.boostSteps, range: Settings.boostStepsRange)
                    .disabled(!status.boostAvailable)
                LabeledContent("Maximum boost") {
                    HStack {
                        Slider(value: $settings.maxBoost, in: Settings.maxBoostRange)
                        Text(String(format: "%.1f×", settings.maxBoost)).monospacedDigit().frame(width: 48, alignment: .trailing)
                    }
                }
                .disabled(!status.boostAvailable)
                if !status.boostAvailable {
                    Text("This display has no HDR headroom, so only the dim range is available.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("After sleep") {
                Toggle("Turn off dimming", isOn: $settings.resetDimOnWake)
                Toggle("Turn off boost", isOn: $settings.resetBoostOnWake)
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
