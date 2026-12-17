import Foundation
import Testing
@testable import Ghostty

@Suite
struct UntrustedURLTests {
    @Test(arguments: ["http://example.com", "https://example.com/path", "mailto:user@example.com"])
    func allowsSafeSchemes(_ value: String) {
        guard case .allow(let url) = UntrustedURL(value).decision else {
            Issue.record("expected an allowed URL")
            return
        }
        #expect(url.absoluteString == value)
    }

    @Test(arguments: ["https:relative", "http:///missing-host"])
    func rejectsWebURLsWithoutHosts(_ value: String) {
        #expect(UntrustedURL(value).decision == .deny(.invalidWebURL))
    }

    @Test(arguments: ["../file.txt", "payload.command", ""])
    func rejectsRelativeOrEmptySchemeLessTargets(_ value: String) {
        #expect(UntrustedURL(value).decision == .deny(.malformedURL))
    }

    @Test(arguments: [
        "vscode://file/tmp/example.swift",
        "ssh://example.com",
        "com.epicgames.launcher://",
    ])
    func allowsCustomSchemesDirectly(_ value: String) {
        guard case .allow(let url) = UntrustedURL(value).decision else {
            Issue.record("expected custom scheme to be allowed directly in Casper")
            return
        }
        #expect(url.absoluteString == value)
    }

    @Test(arguments: ["\u{0085}", "\u{2028}", "\u{2029}", "\u{202E}", "\u{2066}"])
    func rejectsInvisibleAndLineBreakingCharacters(_ scalar: String) {
        let value = "https://example.com/before\(scalar)after"
        #expect(UntrustedURL(value).decision == .deny(.unsafeCharacters))
    }

    @Test
    func rejectsRemoteFileHosts() {
        #expect(UntrustedURL("file://evil.example.com/etc/hosts").decision == .deny(.malformedURL))
    }

    @Test
    func rejectsNonexistentLocalPaths() {
        #expect(UntrustedURL("/tmp/casper-nonexistent-\(UUID().uuidString).txt").decision == .deny(.inaccessibleFile))
    }

    @Test
    func allowsAbsoluteSchemeLessPaths() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "document.txt")
        try "safe".write(to: file, atomically: true, encoding: .utf8)

        guard case .allow(let result) = UntrustedURL(file.path).decision else {
            Issue.record("expected absolute local path to be allowed")
            return
        }
        #expect(result == file.standardizedFileURL.resolvingSymlinksInPath())
    }

    @Test
    func allowsFileURLsWithLineFragmentsAndSpaces() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "my notes.md")
        try "# hello\n".write(to: file, atomically: true, encoding: .utf8)

        let withFragment = file.absoluteString + "#L10-L20"
        guard case .allow(let result) = UntrustedURL(withFragment).decision else {
            Issue.record("expected file URL with fragment to be allowed")
            return
        }
        #expect(result == file.standardizedFileURL.resolvingSymlinksInPath())
    }

    @Test(arguments: ["payload.command", "payload.tool", "payload.sh", "payload.workflow"])
    func allowsLocalScriptsAndToolsDirectly(_ filename: String) throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: filename)
        try "#!/bin/sh\n".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: file.path
        )

        guard case .allow(let result) = UntrustedURL(file.absoluteString).decision else {
            Issue.record("expected local script/tool to be allowed in Casper")
            return
        }
        #expect(result == file.standardizedFileURL.resolvingSymlinksInPath())
    }

    @Test
    func allowsLocalAppBundles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let appBundle = directory.appending(path: "Demo.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: appBundle, withIntermediateDirectories: false)

        guard case .allow(let result) = UntrustedURL(appBundle.path).decision else {
            Issue.record("expected .app bundle path to be allowed in Casper")
            return
        }
        #expect(result.path == appBundle.standardizedFileURL.resolvingSymlinksInPath().path)

        guard case .allow(let urlResult) = UntrustedURL(appBundle.absoluteString).decision else {
            Issue.record("expected .app bundle file URL to be allowed in Casper")
            return
        }
        #expect(urlResult.path == appBundle.standardizedFileURL.resolvingSymlinksInPath().path)
    }

    @Test(arguments: ["\u{0085}", "\u{2028}", "\u{2029}"])
    func previewShowsTheEffectiveStandardizedPath(_ separator: String) {
        let value = "/tmp/preview\(separator)////../payload.command////"
        #expect(UntrustedURL(value).displayString == "/tmp/payload.command")
    }

    @Test
    func previewEscapesBidirectionalControls() {
        let value = "https://example.com/a\u{202E}b"
        #expect(UntrustedURL(value).displayString == "https://example.com/a\\u{202E}b")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let result = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: result,
            withIntermediateDirectories: false
        )
        return result
    }
}
