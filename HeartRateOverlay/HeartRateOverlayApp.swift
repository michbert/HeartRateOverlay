
import SwiftUI
import Combine

@main
struct HeartOverlayRateApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    // Do not create any default app window. Provide a Settings scene to keep the app valid.
    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    private var statusItem: NSStatusItem?
    private var viewModel = HeartRateViewModel()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ aNotification: Notification) {
        // Create the window
        // Increased default size to comfortably fit 2–3 digit heart rate plus label
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 220),
            styleMask: [.borderless],
            backing: .buffered, defer: false)

        // Configure the window
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.center()

        // Ensure borderless overlay can become key/main to avoid warnings
        window.ignoresMouseEvents = false
        window.hidesOnDeactivate = false

        // Allow a borderless window to become key by subclassing or overriding canBecomeKey/CanBecomeMain
        // Here we set properties available to reduce the warning surface.
        if let controller = window.contentViewController {
            controller.view.window?.makeMain()
        }

        // Set the content view using the shared view model so updates are consistent
        window.contentView = NSHostingView(rootView: ContentView().environmentObject(viewModel))

        // For borderless windows, use orderFront and make the app active first to avoid canBecomeKeyWindow warnings
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()

        // Create a menu bar status item
        setupStatusItem()

        // Bind heart rate to status item title
        bindStatusItemToHeartRate()
    }
    
    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item
        
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: "Heart Rate Overlay")
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .small), weight: .regular)
            button.title = "—"
        }
        
        let menu = NSMenu()
        // Toggle overlay visibility
        menu.addItem(NSMenuItem(title: "Toggle Overlay", action: #selector(toggleOverlay), keyEquivalent: "t"))
        // Quit
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q"))
        
        menu.items.forEach { $0.target = self }
        item.menu = menu
    }
    
    private func bindStatusItemToHeartRate() {
        viewModel.$heartRate
            .receive(on: RunLoop.main)
            .sink { [weak self] hr in
                guard let button = self?.statusItem?.button else { return }
                if hr > 0 {
                    button.title = " \(hr)"
                } else {
                    button.title = " —"
                }
            }
            .store(in: &cancellables)
    }
    
    @objc private func toggleOverlay() {
        if window.isVisible {
            window.orderOut(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            window.orderFrontRegardless()
            window.level = .statusBar
        }
    }
    
    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
