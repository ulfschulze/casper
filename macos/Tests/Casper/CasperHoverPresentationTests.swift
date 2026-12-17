import Foundation
import Testing
@testable import Ghostty

@Suite
struct CasperHoverPresentationTests {
    @Test
    func classifiesActionURLsInDispatchOrder() {
        let runSingle = CasperHoverPresentation.resolve(
            url: "casper-run://?cmd=git%20status&cwd=~%2Frepos%2Fcasper",
            isQuickLookActive: true
        )
        #expect(runSingle.kind == .runCommand(isMultiline: false))
        #expect(runSingle.eyebrow == "RUN IN NEW WINDOW")
        #expect(runSingle.detail == "~/repos/casper · git status")
        #expect(runSingle.shortcut == "⌘ Click")

        let runMulti = CasperHoverPresentation.resolve(
            url: "casper-run://?cmd=echo%20one%0Aecho%20two",
            isQuickLookActive: false,
            mouseCaptured: true
        )
        #expect(runMulti.kind == .runCommand(isMultiline: true))
        #expect(runMulti.eyebrow == "RUN MULTILINE IN NEW WINDOW")
        #expect(runMulti.detail == "echo one ⏎ echo two")
        #expect(runMulti.shortcut == "⇧\u{2009}⌘ Click")

        let copy = CasperHoverPresentation.resolve(
            url: "casper-copy://?text=swift%20test",
            isQuickLookActive: false
        )
        #expect(copy.kind == .copyText)
        #expect(copy.eyebrow == "COPY")
        #expect(copy.detail == "swift test")
        #expect(copy.shortcut == "⌘ Click")

        let legacyRun = CasperHoverPresentation.resolve(
            url: "ghostty-run://?cmd=pwd",
            isQuickLookActive: false
        )
        #expect(legacyRun.kind == .runCommand(isMultiline: false))

        let invalid = CasperHoverPresentation.resolve(
            url: "casper-run://?cmd=echo&extra=1",
            isQuickLookActive: false
        )
        #expect(invalid.kind == .invalidAction)
        #expect(invalid.eyebrow == "INVALID ACTION")
        #expect(invalid.shortcut == nil)
    }

    @Test
    func marksDeniedLinksBlockedWithSpecificEyebrowAndCleanTarget() {
        let missing = CasperHoverPresentation.resolve(
            url: "file:///Users/ulf/this-file-should-never-exist-casper-test",
            isQuickLookActive: true
        )
        #expect(missing.kind == .blocked)
        #expect(missing.eyebrow == "BLOCKED · NOT FOUND")
        #expect(missing.detail == "/Users/ulf/this-file-should-never-exist-casper-test")
        #expect(missing.shortcut == nil)

        let bidi = CasperHoverPresentation.resolve(
            url: "https://example.com/\u{202E}txt.exe",
            isQuickLookActive: false
        )
        #expect(bidi.kind == .blocked)
        #expect(bidi.eyebrow == "BLOCKED · UNSAFE LINK")
        #expect(bidi.shortcut == nil)

        let noHost = CasperHoverPresentation.resolve(
            url: "https://",
            isQuickLookActive: false
        )
        #expect(noHost.kind == .blocked)
        #expect(noHost.eyebrow == "BLOCKED · INVALID HOST")
        #expect(noHost.shortcut == nil)
    }

    @Test
    func classifiesQuickLookAndOpenWithMouseCaptureAwareness() throws {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("casper-hover-\(UUID().uuidString).txt")
        try "hello".write(to: tempFile, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let quickLook = CasperHoverPresentation.resolve(
            url: tempFile.absoluteString,
            isQuickLookActive: true,
            mouseCaptured: false
        )
        #expect(quickLook.kind == .quickLook)
        #expect(quickLook.eyebrow == "QUICKLOOK")
        #expect(quickLook.shortcut == "⌥\u{2009}⌘ Click")

        let quickLookCaptured = CasperHoverPresentation.resolve(
            url: tempFile.absoluteString,
            isQuickLookActive: true,
            mouseCaptured: true
        )
        #expect(quickLookCaptured.kind == .quickLook)
        #expect(quickLookCaptured.shortcut == "⇧\u{2009}⌥\u{2009}⌘ Click")

        let openDir = CasperHoverPresentation.resolve(
            url: FileManager.default.temporaryDirectory.absoluteString,
            isQuickLookActive: true,
            mouseCaptured: false
        )
        #expect(openDir.kind == .open)
        #expect(openDir.eyebrow == "OPEN")
        #expect(openDir.shortcut == "⌘ Click")

        let web = CasperHoverPresentation.resolve(
            url: "https://ghostty.org/docs",
            isQuickLookActive: false
        )
        #expect(web.kind == .open)
        #expect(web.eyebrow == "OPEN")
        #expect(web.detail == "https://ghostty.org/docs")
        #expect(web.shortcut == "⌘ Click")
    }

    @Test
    func resolvesExistingRelativeFilesAgainstWorkingDirectory() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("casper-rel-hover-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let subDir = tempDir.appendingPathComponent("src/config")
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        let file = subDir.appendingPathComponent("url.zig")
        try "// test".write(to: file, atomically: true, encoding: .utf8)

        let openRel = CasperHoverPresentation.resolve(
            url: "src/config/url.zig",
            workingDirectory: tempDir.path,
            isQuickLookActive: false
        )
        #expect(openRel.kind == .open)
        #expect(openRel.eyebrow == "OPEN")
        #expect(openRel.shortcut == "⌘ Click")
        #expect(openRel.detail.hasSuffix("/src/config/url.zig"))

        let quickLookRel = CasperHoverPresentation.resolve(
            url: "src/config/url.zig",
            workingDirectory: tempDir.path,
            isQuickLookActive: true
        )
        #expect(quickLookRel.kind == .quickLook)
        #expect(quickLookRel.eyebrow == "QUICKLOOK")
        #expect(quickLookRel.shortcut == "⌥\u{2009}⌘ Click")

        let missingRel = CasperHoverPresentation.resolve(
            url: "src/config/does-not-exist.zig",
            workingDirectory: tempDir.path,
            isQuickLookActive: true
        )
        #expect(missingRel.kind == .blocked)
        #expect(missingRel.eyebrow == "BLOCKED · INVALID URL")

        let bidiRel = CasperHoverPresentation.resolve(
            url: "src/config/\u{202E}url.zig",
            workingDirectory: tempDir.path,
            isQuickLookActive: true
        )
        #expect(bidiRel.kind == .blocked)
        #expect(bidiRel.eyebrow == "BLOCKED · UNSAFE LINK")
    }
}
