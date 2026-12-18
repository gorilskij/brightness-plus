import SwiftUI

/// Things the settings window shows that aren't stored preferences.
final class AppStatus: ObservableObject {
    @Published var keysActive = false
    @Published var boostAvailable = true
}

/// Every row in the range sections reads the same way: label, control, then the value in a fixed column.
struct ValueRow<Control: View>: View {
    let title: String
    let value: String
    @ViewBuilder let control: Control

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 12) {
                control
                Text(value).monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
            }
        }
    }
}

struct StepButtons: View {
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        ControlGroup {
            Button { value -= 1 } label: { Image(systemName: "minus") }.disabled(value <= range.lowerBound)
            Button { value += 1 } label: { Image(systemName: "plus") }.disabled(value >= range.upperBound)
        }
        .fixedSize()
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @ObservedObject var status: AppStatus
    private let sliderWidth: CGFloat = 170

    var body: some View {
        Form {
            Section("Dim") {
                ValueRow(title: "Dim steps", value: "\(settings.dimSteps)") {
                    StepButtons(value: $settings.dimSteps, range: Settings.dimStepsRange)
                }
                ValueRow(title: "Minimum dim", value: String(format: "%.0f%%", settings.minBrightness * 100)) {
                    Slider(value: $settings.minBrightness, in: Settings.minBrightnessRange)
                        .controlSize(.small).frame(width: sliderWidth)
                }
            }

            Section {
                ValueRow(title: "Boost steps", value: "\(settings.boostSteps)") {
                    StepButtons(value: $settings.boostSteps, range: Settings.boostStepsRange)
                }
                ValueRow(title: "Maximum boost", value: String(format: "%.1f×", settings.maxBoost)) {
                    Slider(value: $settings.maxBoost, in: Settings.maxBoostRange)
                        .controlSize(.small).frame(width: sliderWidth)
                }
            } header: {
                Text("Boost")
            } footer: {
                if !status.boostAvailable {
                    Text("This display has no HDR headroom, so only the dim range is available.")
                }
            }
            .disabled(!status.boostAvailable)

            Section("After sleep") {
                Toggle("Turn off dimming", isOn: $settings.resetDimOnWake)
                Toggle("Turn off boost", isOn: $settings.resetBoostOnWake)
            }

            Section("General") {
                Toggle("Launch at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
                // Only shown when something needs doing: without this permission the brightness keys aren't ours.
                if !status.keysActive {
                    LabeledContent("Brightness keys need permission") {
                        Button("Open Accessibility settings…") {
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
