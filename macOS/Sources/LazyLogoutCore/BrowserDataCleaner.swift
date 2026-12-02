import Foundation

public struct BrowserCleanupResult: Equatable {
    public let userDataDirectoryFound: Bool
    public let profilesReset: Int
    public let bookmarkFilesPreserved: Int
    public let itemsRemoved: Int
    public let warnings: [String]

    public init(
        userDataDirectoryFound: Bool,
        profilesReset: Int,
        bookmarkFilesPreserved: Int,
        itemsRemoved: Int,
        warnings: [String]
    ) {
        self.userDataDirectoryFound = userDataDirectoryFound
        self.profilesReset = profilesReset
        self.bookmarkFilesPreserved = bookmarkFilesPreserved
        self.itemsRemoved = itemsRemoved
        self.warnings = warnings
    }
}

public enum BrowserDataCleanerError: Error, CustomStringConvertible {
    case userDataPathIsNotDirectory
    case userDataPathIsSymbolicLink
    case noRecognizedProfiles

    public var description: String {
        switch self {
        case .userDataPathIsNotDirectory:
            return "The browser user-data path is not a directory."
        case .userDataPathIsSymbolicLink:
            return "The browser user-data path is a symbolic link; cleanup was stopped."
        case .noRecognizedProfiles:
            return "No recognized browser profiles were found; cleanup was stopped to avoid deleting unrelated files."
        }
    }
}

/// Resets Chromium profiles while retaining bookmark files and a sanitized
/// profile index. Credentials, account state, extensions and site data are removed.
public struct BrowserDataCleaner {
    private let fileManager: FileManager
    private let preservedBookmarkNames: Set<String> = ["Bookmarks", "Bookmarks.bak"]

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    public func clean(
        userDataDirectory root: URL,
        cacheDirectory: URL? = nil
    ) throws -> BrowserCleanupResult {
        var rootFound = false
        var profileCount = 0
        var bookmarksPreserved = 0
        var removedCount = 0
        var warnings: [String] = []

        if fileManager.fileExists(atPath: root.path) {
            rootFound = true
            let rootValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard rootValues.isSymbolicLink != true else {
                throw BrowserDataCleanerError.userDataPathIsSymbolicLink
            }
            guard rootValues.isDirectory == true else {
                throw BrowserDataCleanerError.userDataPathIsNotDirectory
            }

            let rootEntries = try fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            )
            let profiles = rootEntries.filter(isRecognizedProfile)
            guard !profiles.isEmpty else {
                throw BrowserDataCleanerError.noRecognizedProfiles
            }

            profileCount = profiles.count
            let profileNames = Set(profiles.map(\.lastPathComponent))

            // Clear every profile except the two bookmark files.
            for profile in profiles {
                let entries: [URL]
                do {
                    entries = try fileManager.contentsOfDirectory(
                        at: profile,
                        includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                        options: []
                    )
                } catch {
                    warnings.append("Could not inspect profile \(profile.lastPathComponent): \(error.localizedDescription)")
                    continue
                }

                for entry in entries {
                    if shouldPreserveBookmark(entry) {
                        bookmarksPreserved += 1
                        continue
                    }
                    remove(entry, warnings: &warnings, removedCount: &removedCount)
                }
            }

            // Remove browser-wide data, but retain Local State long enough to
            // rebuild its profile index without account identifiers.
            for entry in rootEntries where
                !profileNames.contains(entry.lastPathComponent) &&
                entry.lastPathComponent != "Local State" {
                remove(entry, warnings: &warnings, removedCount: &removedCount)
            }

            do {
                try writeSanitizedLocalState(
                    at: root.appendingPathComponent("Local State"),
                    profileNames: profiles.map(\.lastPathComponent)
                        .filter { $0 != "Guest Profile" && $0 != "System Profile" }
                )
            } catch {
                warnings.append("Could not rebuild the browser profile index: \(error.localizedDescription)")
            }
        }

        if let cacheDirectory {
            clearCacheDirectory(
                cacheDirectory,
                warnings: &warnings,
                removedCount: &removedCount
            )
        }

        return BrowserCleanupResult(
            userDataDirectoryFound: rootFound,
            profilesReset: profileCount,
            bookmarkFilesPreserved: bookmarksPreserved,
            itemsRemoved: removedCount,
            warnings: warnings
        )
    }

    private func isRecognizedProfile(_ url: URL) -> Bool {
        guard
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
            values.isDirectory == true,
            values.isSymbolicLink != true
        else {
            return false
        }

        let name = url.lastPathComponent
        if name == "Default" || name == "Guest Profile" || name == "System Profile" {
            return true
        }
        if name.hasPrefix("Profile ") {
            return true
        }

        let markers = ["Preferences", "Bookmarks", "Login Data", "History"]
        return markers.contains {
            fileManager.fileExists(atPath: url.appendingPathComponent($0).path)
        }
    }

    private func shouldPreserveBookmark(_ url: URL) -> Bool {
        guard preservedBookmarkNames.contains(url.lastPathComponent) else {
            return false
        }
        guard
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        else {
            return false
        }
        return values.isRegularFile == true && values.isSymbolicLink != true
    }

    private func writeSanitizedLocalState(at url: URL, profileNames: [String]) throws {
        var previousLastUsed: String?
        if
            let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey]),
            values.isSymbolicLink != true,
            let data = try? Data(contentsOf: url),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let profile = json["profile"] as? [String: Any]
        {
            previousLastUsed = profile["last_used"] as? String
        }

        var infoCache: [String: Any] = [:]
        for name in profileNames {
            infoCache[name] = [
                "name": name,
                "user_name": "",
                "avatar_icon": "chrome://theme/IDR_PROFILE_AVATAR_0",
                "background_apps": false
            ]
        }

        let lastUsed = previousLastUsed.flatMap { profileNames.contains($0) ? $0 : nil }
            ?? profileNames.first
            ?? "Default"

        let safeState: [String: Any] = [
            "profile": [
                "info_cache": infoCache,
                "last_used": lastUsed,
                "last_active_profiles": profileNames
            ]
        ]

        let data = try JSONSerialization.data(
            withJSONObject: safeState,
            options: [.prettyPrinted, .sortedKeys]
        )

        if fileManager.fileExists(atPath: url.path) {
            let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
            if values.isSymbolicLink == true || values.isDirectory == true {
                try fileManager.removeItem(at: url)
            }
        }
        try data.write(to: url, options: .atomic)
    }

    private func clearCacheDirectory(
        _ directory: URL,
        warnings: inout [String],
        removedCount: inout Int
    ) {
        guard fileManager.fileExists(atPath: directory.path) else { return }

        do {
            let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isSymbolicLink != true, values.isDirectory == true else {
                warnings.append("Skipped unsafe or invalid cache path: \(directory.lastPathComponent)")
                return
            }

            let entries = try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            for entry in entries {
                remove(entry, warnings: &warnings, removedCount: &removedCount)
            }
        } catch {
            warnings.append("Could not clear cache \(directory.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private func remove(
        _ url: URL,
        warnings: inout [String],
        removedCount: inout Int
    ) {
        do {
            try fileManager.removeItem(at: url)
            removedCount += 1
        } catch {
            warnings.append("Could not remove \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}
