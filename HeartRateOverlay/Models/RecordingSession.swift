import Foundation

// MARK: - Recording Session Models

public struct HRSample: Codable, Equatable, Sendable {
    public let timestamp: Date // UTC
    public let bpm: Int

    public init(timestamp: Date, bpm: Int) {
        self.timestamp = timestamp
        self.bpm = bpm
    }
}

public struct RecordingSession: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let startTime: Date // UTC
    public var endTime: Date? // UTC
    public var samples: [HRSample]

    // Derived metrics cached to avoid recompute for listing
    public var minBPM: Int?
    public var maxBPM: Int?
    public var avgBPM: Double?

    // Metadata
    public var deviceName: String?
    public var appVersion: String?

    public init(id: UUID = UUID(),
                startTime: Date,
                endTime: Date? = nil,
                samples: [HRSample] = [],
                minBPM: Int? = nil,
                maxBPM: Int? = nil,
                avgBPM: Double? = nil,
                deviceName: String? = nil,
                appVersion: String? = nil) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.samples = samples
        self.minBPM = minBPM
        self.maxBPM = maxBPM
        self.avgBPM = avgBPM
        self.deviceName = deviceName
        self.appVersion = appVersion
    }

    public var isClosed: Bool { endTime != nil }

    public mutating func recomputeMetrics() {
        guard !samples.isEmpty else {
            minBPM = nil
            maxBPM = nil
            avgBPM = nil
            return
        }
        let values = samples.map { $0.bpm }
        minBPM = values.min()
        maxBPM = values.max()
        avgBPM = Double(values.reduce(0, +)) / Double(values.count)
    }

    public var duration: TimeInterval {
        let end = endTime ?? Date()
        return end.timeIntervalSince(startTime)
    }

    // File naming helper: 2025-08-05T10-14-00Z__UUID.json
    public func suggestedFilenameJson() -> String {
        let ts = ISO8601DateFormatter.utcFilename.string(from: startTime)
        return "\(ts)__\(id.uuidString).json"
    }

    public func suggestedFilenameTCX() -> String {
        let ts = ISO8601DateFormatter.utcFilename.string(from: startTime)
        return "HR_\(ts)__\(id.uuidString).tcx"
    }
}

// MARK: - ISO8601 Helpers

extension ISO8601DateFormatter {
    static let utcFull: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds, .withColonSeparatorInTime, .withColonSeparatorInTimeZone]
        return f
    }()

    static let utcFilename: ISO8601DateFormatter = {
        // Replace ":" with "-" to be filesystem-friendly
        let f = ISO8601DateFormatter()
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate]
        return f
    }()
}