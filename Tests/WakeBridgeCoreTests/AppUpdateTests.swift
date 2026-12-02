import Foundation
import Testing
@testable import WakeBridgeCore

struct AppUpdateTests {
    @Test func theSameVersionIsNotNewer() {
        #expect(!AppUpdate.isNewer("1.0.0", than: "1.0"))
        #expect(!AppUpdate.isNewer("1.0", than: "1.0.0"))
        #expect(AppUpdate.sameVersion("v1.0.0", "1.0"))
    }

    @Test func aLaterVersionIsNewer() {
        #expect(AppUpdate.isNewer("1.0.1", than: "1.0.0"))
        #expect(AppUpdate.isNewer("1.10", than: "1.2"))
        #expect(!AppUpdate.isNewer("1.2", than: "1.10"))
        #expect(!AppUpdate.isNewer("not-a-version", than: "1.0"))
    }

    @Test func aStableMacReleaseIsAccepted() throws {
        let release = try AppUpdate.macRelease(from: Data(releaseJSON.utf8))
        #expect(release.version == "1.0.1")
        #expect(release.assetURL.absoluteString == "https://github.com/gabeisaac/WakeBridge/releases/download/1.0.1/WakeBridge-mac.zip")
    }

    @Test func aPrereleaseOrForeignDownloadIsRefused() {
        #expect(throws: AppUpdateError.noRelease) {
            try AppUpdate.macRelease(from: Data(releaseJSON.replacingOccurrences(of: "\"prerelease\": false", with: "\"prerelease\": true").utf8))
        }
        let foreign = releaseJSON.replacingOccurrences(
            of: "https://github.com/gabeisaac/WakeBridge/releases/download/1.0.1/WakeBridge-mac.zip",
            with: "https://example.com/WakeBridge-mac.zip"
        )
        #expect(throws: AppUpdateError.noRelease) {
            try AppUpdate.macRelease(from: Data(foreign.utf8))
        }
    }
}

private let releaseJSON = """
{
  "tag_name": "1.0.1",
  "draft": false,
  "prerelease": false,
  "assets": [
    {
      "name": "notes.txt",
      "browser_download_url": "https://github.com/gabeisaac/WakeBridge/releases/download/1.0.1/notes.txt"
    },
    {
      "name": "WakeBridge-mac.zip",
      "browser_download_url": "https://github.com/gabeisaac/WakeBridge/releases/download/1.0.1/WakeBridge-mac.zip"
    }
  ]
}
"""
