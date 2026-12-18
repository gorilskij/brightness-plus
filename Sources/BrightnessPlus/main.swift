import Cocoa
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings.shared
    private let status = AppStatus()
    private var controller: BrightnessController!
    private let keyTap = KeyTap()
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        controller = BrightnessController(settings: settings)
        status.boostAvailable = controller.boostAvailable

        // `--demo <level>` shows the overlay at a fixed level and does nothing else (for working on its look).
        if let i = CommandLine.arguments.firstIndex(of: "--demo"), CommandLine.arguments.count > i + 1,
           let v = Double(CommandLine.arguments[i + 1]), let screen = controller.screen {
            controller.hud.state.filled = v
            controller.hud.show(on: screen, autoHide: false)
            return
        }

        keyTap.onKey = { [weak self] up, fine in
            guard let c = self?.controller, c.canControl else { return false }
            c.step(up: up, fine: fine)
            return true
        }
        keyTap.onOtherOverlayKey = { [weak self] in self?.controller.hud.hideNow() }
        startKeyTap()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "sun.max.circle", accessibilityDescription: "brightness+")
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit brightness+", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        if CommandLine.arguments.contains("--settings") { showSettings() }
    }

    func applicationWillTerminate(_ n: Notification) { controller?.shutdown() }

    /// The key tap only works once Accessibility access is granted; ask once, then wait for it.
    private func startKeyTap() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(opts), keyTap.start() {
            status.keysActive = true
            return
        }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
            guard let self, AXIsProcessTrusted(), self.keyTap.start() else { return }
            self.status.keysActive = true
            t.invalidate()
        }
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(settings: settings, status: status)))
            w.title = "brightness+ Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        status.boostAvailable = controller.boostAvailable
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

for sig in [SIGINT, SIGTERM, SIGHUP] {
    signal(sig) { s in GammaController.restoreSystemDefaults(); exit(128 + s) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
