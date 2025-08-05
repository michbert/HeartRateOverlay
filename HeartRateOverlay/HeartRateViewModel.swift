
import Foundation
import Combine
import CoreBluetooth

class HeartRateViewModel: ObservableObject {
    // UI reads ONLY from these two fields for consistency
    @Published var heartRate: Int = 0                  // last heart rate reported by service
    @Published var connectionState: String = "Initializing..." // service-driven state (Initializing, Scanning, Connecting, Connected, Disconnected)
    
    // Expose devices for menu
    @Published var devices: [CBPeripheral] = []
    @Published var connectedDeviceID: String? = nil
    @Published var isConnected: Bool = false

    // Recording exposure for menubar
    @Published var isRecording: Bool = false
    @Published var recentSessions: [RecordingSession] = []
    
    private var heartRateService = HeartRateService()
    private var cancellables = Set<AnyCancellable>()

    init() {
        // Single source of truth: mirror service publications
        heartRateService.$heartRate
            .receive(on: DispatchQueue.main)
            .sink { [weak self] hr in
                self?.heartRate = hr
            }
            .store(in: &cancellables)
        
        heartRateService.$connectionState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in
                guard let self else { return }
                self.connectionState = s
                // Authoritative connectivity from service peripheral ref
                if let connected = self.heartRateService.heartRatePeripheral {
                    self.connectedDeviceID = connected.identifier.uuidString
                    self.isConnected = true
                } else {
                    self.connectedDeviceID = nil
                    self.isConnected = false
                }
            }
            .store(in: &cancellables)
        
        heartRateService.$discoveredPeripherals
            .receive(on: DispatchQueue.main)
            .assign(to: \.devices, on: self)
            .store(in: &cancellables)

        // Mirror recorder publications for menu UI
        RecordingSessionController.shared.$isRecording
            .receive(on: DispatchQueue.main)
            .assign(to: \.isRecording, on: self)
            .store(in: &cancellables)

        RecordingSessionController.shared.$recentSessions
            .receive(on: DispatchQueue.main)
            .assign(to: \.recentSessions, on: self)
            .store(in: &cancellables)
    }
    
    // MARK: - Derived values
    
    var displayHeartRateText: String {
        // When not connected or heartRate == 0, show "—"
        if !isConnected || heartRate == 0 { return "—" }
        return "\(heartRate)"
    }
    
    // Unified connection status for UI (passthrough)
    var connectionStatusText: String { connectionState }
    
    // MARK: - Commands used by menu
    
    func startScanning() {
        heartRateService.startScan()
    }
    
    func connectToDevice(uuidString: String) {
        guard let uuid = UUID(uuidString: uuidString) else { return }
        if let match = devices.first(where: { $0.identifier == uuid }) {
            // Delegate connection exclusively to service; UI mirrors service publishers
            heartRateService.connect(to: match)
        } else {
            heartRateService.startScan()
        }
    }
    
    func disconnect() {
        // Delegate disconnection to service; let service drive resulting state/HR
        heartRateService.disconnect()
    }

    // MARK: - Recording Commands

    func toggleRecording() {
        RecordingSessionController.shared.manualToggleRecording()
    }

    func deleteSession(_ s: RecordingSession) -> Bool {
        RecordingSessionController.shared.deleteSession(s)
    }

    func reloadSessions() {
        RecordingSessionController.shared.reloadSessions()
    }
}
