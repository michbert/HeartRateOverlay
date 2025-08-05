import Foundation

/// Handles Application Support paths and basic file operations for sessions.
enum StorageProvider {
    // App Support base: ~/Library/Application Support/HeartRateOverlay
    static func appSupportDirectory() throws -> URL {
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let app = base.appendingPathComponent("HeartRateOverlay", isDirectory: true)
        if !fm.fileExists(atPath: app.path) {
            try fm.createDirectory(at: app, withIntermediateDirectories: true, attributes: nil)
        }
        return app
    }

    // Sessions directory: .../Application Support/HeartRateOverlay/Sessions
    static func sessionsDirectory() throws -> URL {
        let fm = FileManager.default
        let dir = try appSupportDirectory().appendingPathComponent("Sessions", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        }
        return dir
    }

    // List all JSON session files
    static func listSessionFiles() -> [URL] {
        let fm = FileManager.default
        do {
            let dir = try sessionsDirectory()
            let items = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])
            return items.filter { $0.pathExtension.lowercased() == "json" }
        } catch {
            return []
        }
    }

    // Write JSON atomically
    static func writeJSON(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    // Move file to Trash
    @discardableResult
    static func moveToTrash(_ url: URL) -> Bool {
        var resultingURL: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
            return true
        } catch {
            return false
        }
    }
}