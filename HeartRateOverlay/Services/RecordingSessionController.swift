import Foundation
import Combine
#if os(macOS)
import AppKit
#endif

/// Manages heart rate recording sessions, automatic start/stop, buffering, and persistence.
/// Policy (approved):
/// - Storage under Application Support/HeartRateOverlay/Sessions
/// - Auto-start on first sample
/// - Auto-stop when idle for 5 minutes
/// - Record every sample with UTC timestamps
/// - Maintain recent sessions list for UI (latest first)
final class RecordingSessionController: ObservableObject {
    static let shared = RecordingSessionController()

    // Published state for UI bindings
    @Published private(set) var recentSessions: [RecordingSession] = []
    @Published private(set) var isRecording: Bool = false

    // Config
    private let idleGap: TimeInterval = 5 * 60 // 5 minutes
    private let flushInterval: TimeInterval = 10 // seconds
    private let flushSampleThreshold: Int = 50

    // Runtime
    private var currentSession: RecordingSession?
    private var buffer: [HRSample] = []
    private var lastSampleTime: Date?
    private var flushTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    private init() {
        loadExistingSessions()
        startFlushTimer()
        // Ensure final flush on app termination (macOS only)
        #if os(macOS)
        NotificationCenter.default.addObserver(self, selector: #selector(handleWillTerminate), name: NSApplication.willTerminateNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleWillResignActive), name: NSApplication.willResignActiveNotification, object: nil)
        #endif
    }

    deinit {
        flushTimer?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Public API

    func recordSample(bpm: Int, deviceName: String?) {
        let nowUTC = Date()
        autoStartIfNeeded(now: nowUTC)

        // Idle auto-stop/roll
        if let last = lastSampleTime, nowUTC.timeIntervalSince(last) >= idleGap {
            // Close existing session due to idle and start new
            closeCurrentSession(end: last)
            autoStartIfNeeded(now: nowUTC)
        }

        lastSampleTime = nowUTC
        let sample = HRSample(timestamp: nowUTC, bpm: bpm)
        buffer.append(sample)

        if var s = currentSession {
            s.samples.append(sample)
            s.deviceName = s.deviceName ?? deviceName
            currentSession = s
        }

        if buffer.count >= flushSampleThreshold {
            flushToDisk()
        }
    }

    func manualToggleRecording() {
        if isRecording {
            closeCurrentSession(end: Date())
        } else {
            startNewSession(start: Date())
        }
    }

    // Expose list reload on demand
    func reloadSessions() {
        loadExistingSessions()
    }

    // Delete a session file (move to Trash)
    func deleteSession(_ session: RecordingSession) -> Bool {
        guard let url = urlForSessionId(session.id) else { return false }
        let ok = StorageProvider.moveToTrash(url)
        if ok {
            recentSessions.removeAll { $0.id == session.id }
        }
        return ok
    }

    // MARK: - Internals

    private func startNewSession(start: Date) {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        currentSession = RecordingSession(startTime: start, appVersion: appVersion)
        isRecording = true
    }

    private func autoStartIfNeeded(now: Date) {
        if currentSession == nil {
            startNewSession(start: now)
        }
    }

    private func closeCurrentSession(end: Date) {
        guard var session = currentSession else { return }
        session.endTime = end
        session.recomputeMetrics()
        // Persist final snapshot (best-effort)
        if let data = try? JSONEncoder.iso8601.encode(session),
           let url = try? ensureUrl(for: session) {
            try? StorageProvider.writeJSON(data, to: url)
        }
        // Update list (latest first)
        upsertRecent(session)
        currentSession = nil
        buffer.removeAll(keepingCapacity: true)
        isRecording = false
    }

    private func upsertRecent(_ session: RecordingSession) {
        if let idx = recentSessions.firstIndex(where: { $0.id == session.id }) {
            recentSessions[idx] = session
        } else {
            recentSessions.append(session)
        }
        recentSessions.sort { (a, b) in
            let aEnd = a.endTime ?? a.startTime
            let bEnd = b.endTime ?? b.startTime
            return aEnd > bEnd
        }
    }

    private func startFlushTimer() {
        flushTimer?.invalidate()
        flushTimer = Timer.scheduledTimer(withTimeInterval: flushInterval, repeats: true) { [weak self] _ in
            self?.flushToDisk()
            self?.autoStopIfIdle()
        }
        RunLoop.main.add(flushTimer!, forMode: .common)
    }

    private func autoStopIfIdle() {
        guard isRecording, let last = lastSampleTime else { return }
        if Date().timeIntervalSince(last) >= idleGap {
            closeCurrentSession(end: last)
        }
    }

    private func flushToDisk() {
        guard var session = currentSession else { return }
        session.recomputeMetrics()
        if let data = try? JSONEncoder.iso8601.encode(session),
           let url = try? ensureUrl(for: session) {
            try? StorageProvider.writeJSON(data, to: url)
        }
        currentSession = session
    }

    // MARK: - Persistence

    // Deprecated helper (kept for reference only). Call sites now use inline best-effort writes.
    private func writeSession(_ session: RecordingSession) throws {
        let data = try JSONEncoder.iso8601.encode(session)
        let url = try ensureUrl(for: session)
        try StorageProvider.writeJSON(data, to: url)
    }

    private func ensureUrl(for session: RecordingSession) throws -> URL {
        let dir = try StorageProvider.sessionsDirectory()
        if let existing = urlForSessionId(session.id) {
            return existing
        }
        return dir.appendingPathComponent(session.suggestedFilenameJson(), isDirectory: false)
    }

    private func urlForSessionId(_ id: UUID) -> URL? {
        let match = StorageProvider.listSessionFiles().first { $0.lastPathComponent.contains(id.uuidString) }
        return match
    }

    private func loadExistingSessions() {
        let files = StorageProvider.listSessionFiles()
        var decoded: [RecordingSession] = []
        let decoder = JSONDecoder.iso8601
        for f in files {
            do {
                let data = try Data(contentsOf: f)
                if let s = try? decoder.decode(RecordingSession.self, from: data) {
                    decoded.append(s)
                }
            } catch {
                // Ignore unreadable files and continue
            }
        }
        decoded.sort { (a, b) in
            let aEnd = a.endTime ?? a.startTime
            let bEnd = b.endTime ?? b.startTime
            return aEnd > bEnd
        }
        recentSessions = decoded
    }

    // MARK: - App lifecycle

    #if os(macOS)
    @objc private func handleWillTerminate() {
        // If recording, close the session at last sample time or now
        if isRecording {
            let end = lastSampleTime ?? Date()
            closeCurrentSession(end: end)
        } else {
            // Still do a flush of any pending data
            flushToDisk()
        }
    }

    @objc private func handleWillResignActive() {
        // Opportunistic flush when app goes inactive
        flushToDisk()
    }
    #endif
}

// MARK: - JSON Codable helpers

private extension JSONEncoder {
    static let iso8601: JSONEncoder = {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ISO8601DateFormatter.utcFull.string(from: date))
        }
        return enc
    }()
}

private extension JSONDecoder {
    static let iso8601: JSONDecoder = {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let s = try c.decode(String.self)
            // Try with fractional first, then without
            if let d = ISO8601DateFormatter.utcFull.date(from: s) {
                return d
            }
            let f = ISO8601DateFormatter()
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.formatOptions = [.withInternetDateTime]
            if let d2 = f.date(from: s) {
                return d2
            }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid ISO8601 date: \(s)")
        }
        return dec
    }()
}