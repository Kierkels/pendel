import SwiftUI
import AppKit

@main
struct PendelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // No visible window; everything lives in the status bar via AppDelegate.
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = DeparturesStore()
    private let location = LocationProvider()

    /// SF Symbol used in the menu bar. Subtle monochrome template glyph.
    /// Alternatives: "tram.fill", "cablecar.fill", "train.side.front.car".
    private let iconSymbolName = "lightrail.fill"

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var ticker: Timer?
    private var lastSignature: String?
    private var metroImage: NSImage?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu-bar agent: no Dock icon
        store.applyAppearance()               // honour the saved light/dark override

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.wantsLayer = true
            button.layer?.cornerRadius = 4
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
            let image = NSImage(systemSymbolName: iconSymbolName, accessibilityDescription: "Metro")?
                .withSymbolConfiguration(config)
            image?.isTemplate = true
            metroImage = image
            button.image = image
            button.target = self
            button.action = #selector(togglePopover)
        }

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: MenuContentView(store: store))

        store.onOpenSettings = { [weak self] in self?.showSettings() }

        // Wire location → store and let the store request permission when a
        // location-conditioned route exists.
        location.onUpdate = { [weak store] loc in store?.updateLocation(loc) }
        location.onAuth = { [weak store] status in store?.updateLocationAuthorization(status) }
        store.onNeedsLocationAuthorization = { [weak location] in location?.requestAuthorization() }
        location.start()
        if store.needsLocation, store.locationAuthorization == .notDetermined {
            location.requestAuthorization()
        }

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // Allow the system to coalesce these wakeups for energy savings. The UI
        // only shows minute resolution, so up to ~0.5s of slack is invisible.
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
        tick()
    }

    private func tick() {
        store.tick()

        // The icon is ALWAYS present (never removed) so a menu-bar manager
        // (Thaw/Bartender/Ice) can't banish it on a disappear→reappear.
        guard let button = statusItem.button else { return }
        button.image = metroImage

        // Show a countdown only inside the global window AND when a route is active.
        let active = store.countdownActive && store.activeRoute != nil
        let text = active ? store.menuBarText : ""
        let near = active && store.highlightActive
        let hasAlerts = active && !store.alerts.isEmpty
        // Active → optional background colour (near-departure highlight overrides it).
        let activeBg: NSColor? = store.activeBackgroundEnabled ? store.activeColor : nil
        let bgColor: NSColor? = active ? (near ? store.highlightColor : activeBg) : nil
        let signature = "\(active)|\(text)|\(near)|\(hasAlerts)|\(bgColor?.hexString ?? "")"
        guard signature != lastSignature else { return }
        lastSignature = signature

        let font = NSFont.menuBarFont(ofSize: 0)
        if text.isEmpty {
            button.attributedTitle = NSAttributedString(string: "")
        } else {
            // White text/icon whenever there's a coloured background.
            let textColor: NSColor = bgColor != nil ? .white : .labelColor
            // Leading space adds breathing room between the icon and the time text.
            let title = NSMutableAttributedString(
                string: "  \(text)",
                attributes: [.foregroundColor: textColor, .font: font]
            )
            if hasAlerts, let warning = warningAttachment(font: font) {
                title.append(NSAttributedString(string: " "))
                title.append(warning)
            }
            button.attributedTitle = title
        }
        button.contentTintColor = bgColor != nil ? .white : nil
        button.layer?.backgroundColor = (bgColor ?? .clear).cgColor
    }

    /// A small coloured warning triangle appended next to the time when there is
    /// a service alert on the line.
    private func warningAttachment(font: NSFont) -> NSAttributedString? {
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
            .applying(.init(paletteColors: [.systemOrange]))
        guard let image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Storing")?
            .withSymbolConfiguration(config) else { return nil }
        let attachment = NSTextAttachment()
        attachment.image = image
        let size = image.size
        attachment.bounds = CGRect(x: 0, y: font.descender, width: size.width, height: size.height)
        return NSAttributedString(attachment: attachment)
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            store.triggerFetch()
        }
    }

    private func showSettings() {
        popover.performClose(nil)

        // Build a fresh window every time: this guarantees it opens on the default
        // (General) tab (SwiftUI @State is reset) and that NSWindow sizes itself to
        // the content before we centre it — so it always lands in the middle of the
        // screen, regardless of where a previous window was dragged.
        settingsWindow?.close()
        let hosting = NSHostingController(rootView: SettingsView(store: store))
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable]
        window.title = L("Pendel-instellingen", "Pendel Settings", store.lang)
        window.isReleasedWhenClosed = false
        settingsWindow = window

        // Force the SwiftUI content to lay out and size the window NOW, so center()
        // operates on the real 700×520 frame rather than an unsized window (which
        // would leave it off-centre / poking off-screen).
        hosting.view.layoutSubtreeIfNeeded()
        let fitting = hosting.view.fittingSize
        if fitting.width > 0, fitting.height > 0 { window.setContentSize(fitting) }
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

extension NSColor {
    /// Stable string for change-detection in the menu-bar tick.
    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? self
        return String(format: "%.3f,%.3f,%.3f", c.redComponent, c.greenComponent, c.blueComponent)
    }
}
