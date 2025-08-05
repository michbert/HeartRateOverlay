import Foundation

/// Generates Garmin TCX XML from a RecordingSession.
/// Policy:
/// - Sport = "Other"
/// - UTC timestamps in ISO8601 (Z)
/// - Trackpoints only include Time and HeartRateBpm/Value
enum TCXExporter {
    static func tcxData(for session: RecordingSession) throws -> Data {
        var xml = ""
        xml += "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        xml += "<TrainingCenterDatabase xmlns=\"http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2\" xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\" xsi:schemaLocation=\"http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2 http://www.garmin.com/xmlschemas/TrainingCenterDatabasev2.xsd\">\n"
        xml += "  <Activities>\n"
        xml += "    <Activity Sport=\"Other\">\n"
        xml += "      <Id>\(ISO8601DateFormatter.utcFull.string(from: session.startTime))</Id>\n"
        xml += "      <Lap StartTime=\"\(ISO8601DateFormatter.utcFull.string(from: session.startTime))\">\n"

        // Basic lap stats if available
        if let avg = session.avgBPM {
            xml += "        <AverageHeartRateBpm><Value>\(Int(round(avg)))</Value></AverageHeartRateBpm>\n"
        }
        if let max = session.maxBPM {
            xml += "        <MaximumHeartRateBpm><Value>\(max)</Value></MaximumHeartRateBpm>\n"
        }
        xml += "        <Track>\n"

        for sample in session.samples {
            xml += "          <Trackpoint>\n"
            xml += "            <Time>\(ISO8601DateFormatter.utcFull.string(from: sample.timestamp))</Time>\n"
            xml += "            <HeartRateBpm><Value>\(sample.bpm)</Value></HeartRateBpm>\n"
            xml += "          </Trackpoint>\n"
        }

        xml += "        </Track>\n"
        xml += "      </Lap>\n"
        // Creator metadata (app)
        let appName = "HeartRateOverlay"
        let version = session.appVersion ?? (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0"
        xml += "      <Creator xsi:type=\"Device_t\">\n"
        xml += "        <Name>\(escape(appName))</Name>\n"
        xml += "        <UnitId>0</UnitId>\n"
        xml += "        <ProductID>0</ProductID>\n"
        xml += "        <Version>\n"
        xml += "          <VersionMajor>\(versionMajor(version))</VersionMajor>\n"
        xml += "          <VersionMinor>\(versionMinor(version))</VersionMinor>\n"
        xml += "          <BuildMajor>0</BuildMajor>\n"
        xml += "          <BuildMinor>0</BuildMinor>\n"
        xml += "        </Version>\n"
        xml += "      </Creator>\n"
        xml += "    </Activity>\n"
        xml += "  </Activities>\n"
        xml += "</TrainingCenterDatabase>\n"

        guard let data = xml.data(using: .utf8) else {
            throw NSError(domain: "TCXExporter", code: -1, userInfo: [NSLocalizedDescriptionKey: "UTF-8 encoding failed"])
        }
        return data
    }

    private static func versionMajor(_ version: String) -> Int {
        let comps = version.split(separator: ".")
        return Int(comps.first ?? "1") ?? 1
    }

    private static func versionMinor(_ version: String) -> Int {
        let comps = version.split(separator: ".")
        if comps.count >= 2 {
            return Int(comps[1]) ?? 0
        }
        return 0
    }

    private static func escape(_ s: String) -> String {
        return s
            .replacingOccurrences(of: "&", with: "&")
            .replacingOccurrences(of: "<", with: "<")
            .replacingOccurrences(of: ">", with: ">")
            .replacingOccurrences(of: "\"", with: "\"")
            .replacingOccurrences(of: "'", with: "'")
    }
}
