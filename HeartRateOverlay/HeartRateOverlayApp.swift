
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
        
        // Status line item shows current connection state text (Initializing, Scanning, Connecting, Connected, Disconnected)
        let statusItemLine = NSMenuItem(title: viewModel.connectionState, action: nil, keyEquivalent: "")
        statusItemLine.isEnabled = false
        menu.addItem(statusItemLine)
        
        // Connect to Device submenu (populated dynamically)
        let connectMenuItem = NSMenuItem(title: "Connect to Device", action: nil, keyEquivalent: "")
        let devicesSubmenu = NSMenu(title: "Devices")
        connectMenuItem.submenu = devicesSubmenu
        menu.addItem(connectMenuItem)
        
        // Rescan and Disconnect actions
        let rescanItem = NSMenuItem(title: "Rescan Devices", action: #selector(rescanDevices), keyEquivalent: "r")
        let disconnectItem = NSMenuItem(title: "Disconnect", action: #selector(disconnectDevice), keyEquivalent: "")
        disconnectItem.isEnabled = false // disabled by default until connected
        menu.addItem(rescanItem)
        menu.addItem(disconnectItem)
        
        // Toggle overlay visibility
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Toggle Overlay", action: #selector(toggleOverlay), keyEquivalent: "t"))
        
        // Quit
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q"))
        
        menu.items.forEach { $0.target = self }
        item.menu = menu
        
        // Start scanning for initial population
        viewModel.startScanning()
        
        // Observe changes to refresh the devices submenu and enable state of Disconnect
        observeDiscoveredPeripherals(devicesMenu: devicesSubmenu)
        
        // Enable/disable Disconnect based on explicit connection presence
        viewModel.$isConnected
            .receive(on: RunLoop.main)
            .sink { isConnected in
                disconnectItem.isEnabled = isConnected
            }
            .store(in: &cancellables)
        
        // Keep the status line updated to reflect current connection state
        viewModel.$connectionState
            .receive(on: RunLoop.main)
            .sink { state in
                statusItemLine.title = state
            }
            .store(in: &cancellables)
    }
     
     private func bindStatusItemToHeartRate() {
         // Ensure menubar uses the same state as overlay by reacting to both HR value and connection flag
         viewModel.$heartRate
             .combineLatest(viewModel.$isConnected)
             .receive(on: RunLoop.main)
             .sink { [weak self] _, _ in
                 guard let self = self, let button = self.statusItem?.button else { return }
                 button.title = " \(self.viewModel.displayHeartRateText)"
             }
             .store(in: &cancellables)
     }
     
     // MARK: - Devices submenu handling
     
     private func observeDiscoveredPeripherals(devicesMenu: NSMenu) {
         viewModel.$devices
             .receive(on: RunLoop.main)
             .sink { [weak self] _ in
                 self?.rebuildDevicesMenu(devicesMenu)
             }
             .store(in: &cancellables)
         
         viewModel.$connectedDeviceID
             .receive(on: RunLoop.main)
             .sink { [weak self] _ in
                 self?.rebuildDevicesMenu(devicesMenu)
             }
             .store(in: &cancellables)
     }
     
     private func rebuildDevicesMenu(_ devicesMenu: NSMenu) {
         devicesMenu.removeAllItems()
         for device in viewModel.devices {
             let title = (device.name?.isEmpty == false) ? device.name! : device.identifier.uuidString
             let item = NSMenuItem(title: title, action: #selector(connectToSelectedDevice(_:)), keyEquivalent: "")
             item.representedObject = device.identifier.uuidString
             item.target = self
             if viewModel.connectedDeviceID == device.identifier.uuidString {
                 item.state = .on
             }
             devicesMenu.addItem(item)
         }
         if viewModel.devices.isEmpty {
             let empty = NSMenuItem(title: "No devices found", action: nil, keyEquivalent: "")
             empty.isEnabled = false
             devicesMenu.addItem(empty)
         }
         // Defensive: ensure Disconnect remains disabled when not connected even after menu rebuilds
         if let menu = statusItem?.menu,
            let disconnect = menu.items.first(where: { $0.action == #selector(disconnectDevice) }) {
             disconnect.isEnabled = viewModel.isConnected
         }
     }
     
     @objc private func connectToSelectedDevice(_ sender: NSMenuItem) {
         guard let idStr = sender.representedObject as? String else { return }
         viewModel.connectToDevice(uuidString: idStr)
     }
     
     @objc private func rescanDevices() {
         viewModel.startScanning()
     }
     
     @objc private func disconnectDevice() {
         viewModel.disconnect()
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
