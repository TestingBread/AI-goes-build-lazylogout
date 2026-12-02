import Foundation
import XCTest
@testable import LazyLogoutCore

final class BrowserDataCleanerTests: XCTestCase {
    private var fixtureRoot: URL!
    private var fileManager: FileManager!
    private var cleaner: BrowserDataCleaner!

    override func setUpWithError() throws {
        fileManager = .default
        fixtureRoot = fileManager.temporaryDirectory
            .appendingPathComponent("LazyLogoutTests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)
        cleaner = BrowserDataCleaner(fileManager: fileManager)
    }

    override func tearDownWithError() throws {
        if fileManager.fileExists(atPath: fixtureRoot.path) {
            try fileManager.removeItem(at: fixtureRoot)
        }
    }

    func testRemovesPasswordsSessionsHistoryAndProfileStateButKeepsBookmarks() throws {
        let userData = fixtureRoot.appendingPathComponent("Chrome/User Data", isDirectory: true)
        let profile = userData.appendingPathComponent("Default", isDirectory: true)
        let extensions = profile.appendingPathComponent("Extensions/sample", isDirectory: true)
        let localStorage = profile.appendingPathComponent("Local Storage", isDirectory: true)
        let cache = fixtureRoot.appendingPathComponent("Chrome Cache", isDirectory: true)

        try fileManager.createDirectory(at: extensions, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: localStorage, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: cache, withIntermediateDirectories: true)

        try write("encrypted password fixture", to: profile.appendingPathComponent("Login Data"))
        try write("sqlite wal fixture", to: profile.appendingPathComponent("Login Data-wal"))
        try write("cookie fixture", to: profile.appendingPathComponent("Cookies"))
        try write("history fixture", to: profile.appendingPathComponent("History"))
        try write("autofill fixture", to: profile.appendingPathComponent("Web Data"))
        try write("profile account tokens", to: profile.appendingPathComponent("Preferences"))
        try write("extension token", to: extensions.appendingPathComponent("state.json"))
        try write("origin data", to: localStorage.appendingPathComponent("leveldb"))
        try write("{\"roots\":{}}", to: profile.appendingPathComponent("Bookmarks"))
        try write("{\"roots\":{}}", to: profile.appendingPathComponent("Bookmarks.bak"))
        try write(
            "{\"client_id\":\"private-tracking-id\",\"profile\":{\"last_used\":\"Default\",\"info_cache\":{\"Default\":{\"name\":\"Alice\",\"user_name\":\"alice@example.com\",\"gaia_id\":\"private-gaia-id\"}}}}",
            to: userData.appendingPathComponent("Local State")
        )
        try write("cache fixture", to: cache.appendingPathComponent("cache.bin"))

        let result = try cleaner.clean(userDataDirectory: userData, cacheDirectory: cache)

        XCTAssertTrue(result.userDataDirectoryFound)
        XCTAssertEqual(result.profilesReset, 1)
        XCTAssertEqual(result.bookmarkFilesPreserved, 2)
        XCTAssertTrue(result.warnings.isEmpty, result.warnings.joined(separator: "\n"))

        XCTAssertTrue(fileManager.fileExists(atPath: profile.appendingPathComponent("Bookmarks").path))
        XCTAssertTrue(fileManager.fileExists(atPath: profile.appendingPathComponent("Bookmarks.bak").path))
        XCTAssertFalse(fileManager.fileExists(atPath: profile.appendingPathComponent("Login Data").path))
        XCTAssertFalse(fileManager.fileExists(atPath: profile.appendingPathComponent("Login Data-wal").path))
        XCTAssertFalse(fileManager.fileExists(atPath: profile.appendingPathComponent("Cookies").path))
        XCTAssertFalse(fileManager.fileExists(atPath: profile.appendingPathComponent("History").path))
        XCTAssertFalse(fileManager.fileExists(atPath: profile.appendingPathComponent("Web Data").path))
        XCTAssertFalse(fileManager.fileExists(atPath: profile.appendingPathComponent("Preferences").path))
        XCTAssertFalse(fileManager.fileExists(atPath: extensions.path))
        XCTAssertFalse(fileManager.fileExists(atPath: localStorage.path))
        let localStateURL = userData.appendingPathComponent("Local State")
        XCTAssertTrue(fileManager.fileExists(atPath: localStateURL.path))
        let localStateData = try Data(contentsOf: localStateURL)
        let localState = try XCTUnwrap(JSONSerialization.jsonObject(with: localStateData) as? [String: Any])
        XCTAssertEqual(Set(localState.keys), Set(["profile"]))
        let profileState = try XCTUnwrap(localState["profile"] as? [String: Any])
        let infoCache = try XCTUnwrap(profileState["info_cache"] as? [String: [String: Any]])
        let defaultInfo = try XCTUnwrap(infoCache["Default"])
        XCTAssertEqual(defaultInfo["name"] as? String, "Default")
        XCTAssertEqual(defaultInfo["user_name"] as? String, "")
        XCTAssertNil(defaultInfo["gaia_id"])
        XCTAssertEqual(profileState["last_used"] as? String, "Default")
        XCTAssertEqual(try fileManager.contentsOfDirectory(atPath: cache.path), [])
    }

    func testResetsEveryRecognizedProfileAndKeepsEachProfilesBookmarks() throws {
        let userData = fixtureRoot.appendingPathComponent("Edge/User Data", isDirectory: true)
        let defaultProfile = userData.appendingPathComponent("Default", isDirectory: true)
        let secondProfile = userData.appendingPathComponent("Profile 1", isDirectory: true)

        try write("default preference", to: defaultProfile.appendingPathComponent("Preferences"))
        try write("default bookmarks", to: defaultProfile.appendingPathComponent("Bookmarks"))
        try write("second preference", to: secondProfile.appendingPathComponent("Preferences"))
        try write("second bookmarks", to: secondProfile.appendingPathComponent("Bookmarks"))
        try write("second password", to: secondProfile.appendingPathComponent("Login Data"))

        let result = try cleaner.clean(userDataDirectory: userData)

        XCTAssertEqual(result.profilesReset, 2)
        XCTAssertEqual(result.bookmarkFilesPreserved, 2)
        XCTAssertFalse(fileManager.fileExists(atPath: defaultProfile.appendingPathComponent("Preferences").path))
        XCTAssertFalse(fileManager.fileExists(atPath: secondProfile.appendingPathComponent("Preferences").path))
        XCTAssertFalse(fileManager.fileExists(atPath: secondProfile.appendingPathComponent("Login Data").path))
        XCTAssertTrue(fileManager.fileExists(atPath: defaultProfile.appendingPathComponent("Bookmarks").path))
        XCTAssertTrue(fileManager.fileExists(atPath: secondProfile.appendingPathComponent("Bookmarks").path))

        let stateURL = userData.appendingPathComponent("Local State")
        let stateData = try Data(contentsOf: stateURL)
        let state = try XCTUnwrap(JSONSerialization.jsonObject(with: stateData) as? [String: Any])
        let profileState = try XCTUnwrap(state["profile"] as? [String: Any])
        let infoCache = try XCTUnwrap(profileState["info_cache"] as? [String: [String: Any]])
        XCTAssertEqual(Set(infoCache.keys), Set(["Default", "Profile 1"]))
        XCTAssertTrue(["Default", "Profile 1"].contains(profileState["last_used"] as? String ?? ""))
    }

    func testUnknownLayoutFailsClosedWithoutDeletingFiles() throws {
        let userData = fixtureRoot.appendingPathComponent("Unusual Browser Data", isDirectory: true)
        try write("do not delete", to: userData.appendingPathComponent("unrecognized.dat"))

        XCTAssertThrowsError(try cleaner.clean(userDataDirectory: userData))
        XCTAssertTrue(fileManager.fileExists(atPath: userData.appendingPathComponent("unrecognized.dat").path))
    }

    func testMissingUserDataStillClearsExistingCache() throws {
        let missingRoot = fixtureRoot.appendingPathComponent("Not Installed", isDirectory: true)
        let cache = fixtureRoot.appendingPathComponent("Cache", isDirectory: true)
        try write("temporary cache", to: cache.appendingPathComponent("cache.bin"))

        let result = try cleaner.clean(userDataDirectory: missingRoot, cacheDirectory: cache)

        XCTAssertFalse(result.userDataDirectoryFound)
        XCTAssertEqual(result.profilesReset, 0)
        XCTAssertEqual(try fileManager.contentsOfDirectory(atPath: cache.path), [])
    }

    private func write(_ contents: String, to url: URL) throws {
        try fileManager.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(contents.utf8).write(to: url)
    }
}
