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
        "file://#L10",
        "file://?foo=bar",
        "file:../..#L10",
        "file:relative/path#L1",
        "file://evil.example.com/etc/hosts",
        "file://evil%FF.example/etc/hosts#L1",
    ])
    func rejectsEmptyRelativeOrRemoteFileURLs(_ value: String) {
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
    func rejectsPercentEncodedControlCharactersInLocalFilenames() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let bidiFile = directory.appending(path: "report\u{202E}txt.command")
        try "x".write(to: bidiFile, atomically: true, encoding: .utf8)
        let encodedBidi = bidiFile.absoluteString
        #expect(UntrustedURL(encodedBidi).decision == .deny(.unsafeCharacters))

        let newlineFile = directory.appending(path: "line1\nline2.txt")
        try "x".write(to: newlineFile, atomically: true, encoding: .utf8)
        #expect(UntrustedURL(newlineFile.absoluteString).decision == .deny(.unsafeCharacters))
    }

    @Test
    func rejectsNonexistentLocalPaths() {
        #expect(UntrustedURL("/tmp/casper-nonexistent-\(UUID().uuidString).txt").decision == .deny(.inaccessibleFile))
    }

    @Test
    func allowsAbsoluteSchemeLessPathsAndFileFragments() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let plain = directory.appending(path: "document.txt")
        try "safe".write(to: plain, atomically: true, encoding: .utf8)
        assertAllowsLocalTarget(plain.path, expected: plain)

        let spaced = directory.appending(path: "my notes.md")
        try "# hello\n".write(to: spaced, atomically: true, encoding: .utf8)
        assertAllowsLocalTarget(spaced.absoluteString + "#L10-L20", expected: spaced)
    }

    @Test
    func allowsSystemSymlinkDirectoriesAndPreviewsCanonicalSymlinkTarget() throws {
        guard case .allow(let tmpResult) = UntrustedURL("/tmp").decision else {
            Issue.record("expected /tmp symlink directory to be allowed")
            return
        }
        #expect(tmpResult.path == "/private/tmp")

        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let realTarget = directory.appending(path: "real-tool.command")
        try "#!/bin/sh\n".write(to: realTarget, atomically: true, encoding: .utf8)
        let symlink = directory.appending(path: "notes.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: realTarget)

        let expectedPath = UntrustedURL.canonicalFilesystemPath(for: realTarget.path)
        #expect(UntrustedURL(symlink.path).displayString == expectedPath)
        guard case .allow(let resolved) = UntrustedURL(symlink.path).decision else {
            Issue.record("expected symlink target to resolve")
            return
        }
        #expect(resolved.path == expectedPath)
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
        assertAllowsLocalTarget(file.absoluteString, expected: file)
    }

    @Test
    func allowsLocalAppBundles() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let appBundle = directory.appending(path: "Demo.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: appBundle, withIntermediateDirectories: false)
        assertAllowsLocalTarget(appBundle.path, expected: appBundle)
        assertAllowsLocalTarget(appBundle.absoluteString, expected: appBundle)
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

    private func assertAllowsLocalTarget(_ raw: String, expected: URL) {
        guard case .allow(let result) = UntrustedURL(raw).decision else {
            Issue.record("expected local target to be allowed: \(raw)")
            return
        }
        #expect(result.path == UntrustedURL.canonicalFilesystemPath(for: expected.path))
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
