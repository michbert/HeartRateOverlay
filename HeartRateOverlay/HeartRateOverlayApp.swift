
import SwiftUI
import Combine
import UniformTypeIdentifiers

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
    private var terminationObserver: Any?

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

        // Ensure graceful shutdown: flush buffers and close active session on app terminate
        terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            // RecordingSessionController handles finalization on willTerminate
            // Force reload to capture any last persisted state if needed (noop for UI at shutdown)
            RecordingSessionController.shared.reloadSessions()
        }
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

        // Recording toggle
        menu.addItem(NSMenuItem.separator())
        let toggleRecordingItem = NSMenuItem(title: "Recording: Off", action: #selector(toggleRecording), keyEquivalent: "")
        toggleRecordingItem.target = self
        menu.addItem(toggleRecordingItem)

        // Recent Sessions submenu (up to 10)
        let recentSessionsItem = NSMenuItem(title: "Recent Sessions", action: nil, keyEquivalent: "")
        let sessionsSubmenu = NSMenu(title: "Recent Sessions")
        recentSessionsItem.submenu = sessionsSubmenu
        menu.addItem(recentSessionsItem)
        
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

        // Keep Recording toggle label in sync
        viewModel.$isRecording
            .receive(on: RunLoop.main)
            .sink { [weak self] isRec in
                guard let self = self, let menu = self.statusItem?.menu else { return }
                if let item = menu.items.first(where: { $0.action == #selector(self.toggleRecording) }) {
                    item.title = isRec ? "Recording: On" : "Recording: Off"
                }
            }
            .store(in: &cancellables)

        // Populate sessions submenu and keep it updated
        observeRecentSessions(sessionsMenu: sessionsSubmenu)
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

     // MARK: - Sessions submenu handling

     private func observeRecentSessions(sessionsMenu: NSMenu) {
         viewModel.$recentSessions
             .receive(on: RunLoop.main)
             .sink { [weak self] _ in
                 self?.rebuildSessionsMenu(sessionsMenu)
             }
             .store(in: &cancellables)
     }

     private func rebuildSessionsMenu(_ sessionsMenu: NSMenu) {
         sessionsMenu.removeAllItems()
         let sessions = Array(viewModel.recentSessions.prefix(10))
         if sessions.isEmpty {
             let empty = NSMenuItem(title: "No sessions yet", action: nil, keyEquivalent: "")
             empty.isEnabled = false
             sessionsMenu.addItem(empty)
             return
         }

         let dateFormatter = DateFormatter()
         dateFormatter.dateStyle = .medium
         dateFormatter.timeStyle = .short

         for session in sessions {
             let startStr = dateFormatter.string(from: session.startTime)
             let durMin = Int(round(session.duration / 60))
             let avgText: String
             if let avg = session.avgBPM {
                 avgText = " • avg \(Int(round(avg))) bpm"
             } else {
                 avgText = ""
             }
             let title = "\(startStr) • \(durMin) min\(avgText)"
             let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
             let perSession = NSMenu(title: title)

             // Export TCX…
             let exportItem = NSMenuItem(title: "Export TCX…", action: #selector(exportTCX(_:)), keyEquivalent: "")
             exportItem.representedObject = session.id.uuidString
             exportItem.target = self
             perSession.addItem(exportItem)

             // Reveal in Finder
             let revealItem = NSMenuItem(title: "Reveal in Finder", action: #selector(revealInFinder(_:)), keyEquivalent: "")
             revealItem.representedObject = session.id.uuidString
             revealItem.target = self
             perSession.addItem(revealItem)

             // Delete…
             let deleteItem = NSMenuItem(title: "Delete…", action: #selector(deleteSession(_:)), keyEquivalent: "")
             deleteItem.representedObject = session.id.uuidString
             deleteItem.target = self
             perSession.addItem(deleteItem)

             parent.submenu = perSession
             sessionsMenu.addItem(parent)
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

     @objc private func toggleRecording() {
         viewModel.toggleRecording()
     }

     @objc private func exportTCX(_ sender: NSMenuItem) {
         guard let idStr = sender.representedObject as? String,
               let uuid = UUID(uuidString: idStr),
               let session = viewModel.recentSessions.first(where: { $0.id == uuid }) else { return }
         // Save Panel
         let panel = NSSavePanel()
         panel.canCreateDirectories = true
         // Use UTType for macOS 12+; fall back to allowedFileTypes on older systems
         if #available(macOS 12.0, *) {
             let tcxType = UTType(filenameExtension: "tcx") ?? UTType.xml
             panel.allowedContentTypes = [tcxType]
         } else {
             panel.allowedFileTypes = ["tcx"]
         }
         panel.nameFieldStringValue = session.suggestedFilenameTCX()
         panel.begin { response in
             if response == .OK, let url = panel.url {
                 do {
                     let data = try TCXExporter.tcxData(for: session)
                     try data.write(to: url, options: .atomic)
                 } catch {
                     // Silently ignore; in a full app we should show an alert
                 }
             }
         }
     }

     @objc private func revealInFinder(_ sender: NSMenuItem) {
         guard let idStr = sender.representedObject as? String,
               let uuid = UUID(uuidString: idStr) else { return }
         
         // Try to resolve exact file under Sessions dir first
         var resolvedURL: URL?
         if let sessionsDir = try? StorageProvider.sessionsDirectory() {
             // Prefer exact filename pattern if we can obtain the session from view model
             if let session = viewModel.recentSessions.first(where: { $0.id == uuid }) {
                 let candidate = sessionsDir.appendingPathComponent(session.suggestedFilenameJson(), isDirectory: false)
                 if FileManager.default.fileExists(atPath: candidate.path) {
                     resolvedURL = candidate
                 }
             }
         }
         
         // Fallback: scan known session files for first containing the UUID
         if resolvedURL == nil {
             resolvedURL = StorageProvider.listSessionFiles().first { $0.lastPathComponent.contains(uuid.uuidString) }
         }
         
         if let url = resolvedURL {
             NSWorkspace.shared.activateFileViewerSelecting([url])
         } else if let sessionsDir = try? StorageProvider.sessionsDirectory() {
             // As a last resort, open the Sessions directory
             NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: sessionsDir.path)
         }
     }

     @objc private func deleteSession(_ sender: NSMenuItem) {
         guard let idStr = sender.representedObject as? String,
               let uuid = UUID(uuidString: idStr),
               let session = viewModel.recentSessions.first(where: { $0.id == uuid }) else { return }
         // Confirmation alert
         let alert = NSAlert()
         alert.messageText = "Delete Session?"
         alert.informativeText = "This will move the session file to the Trash."
         alert.alertStyle = .warning
         alert.addButton(withTitle: "Delete")
         alert.addButton(withTitle: "Cancel")
         let resp = alert.runModal()
         if resp == .alertFirstButtonReturn {
             _ = viewModel.deleteSession(session)
         }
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
