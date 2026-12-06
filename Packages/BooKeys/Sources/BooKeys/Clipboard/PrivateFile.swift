// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Writes the keyboard's own small files the way the learned words are written: in its private Application Support
/// folder, encrypted until the first unlock, and left out of iCloud and computer backups.
enum PrivateFile {
    static func write(_ data: Data, to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: [.atomic])
            #endif
            var copy = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? copy.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    /// Deletes the file if there is one. Returns false only when it exists and could not be deleted.
    static func remove(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }
}
