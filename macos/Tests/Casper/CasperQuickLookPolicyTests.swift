import AppKit
import Foundation
import Testing
@testable import Ghostty

@Suite
struct CasperQuickLookPolicyTests {
    @Test
    func requiresExactOptionCommandModifiersForRegularFiles() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appending(path: "preview.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: file)

        #expect(CasperQuickLookPolicy.shouldPreview(url: file, modifiers: [.command, .option]))
        #expect(!CasperQuickLookPolicy.shouldPreview(url: file, modifiers: [.command]))
        #expect(!CasperQuickLookPolicy.shouldPreview(url: file, modifiers: [.option]))
        #expect(!CasperQuickLookPolicy.shouldPreview(url: file, modifiers: [.command, .option, .shift]))
        #expect(!CasperQuickLookPolicy.shouldPreview(url: file, modifiers: [.command, .option, .control]))
    }

    @Test
    func skipsWebURLsDirectoriesAndAppBundles() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        let appBundle = dir.appending(path: "Demo.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: appBundle, withIntermediateDirectories: false)

        let web = URL(string: "https://ghostty.org")!
        #expect(!CasperQuickLookPolicy.shouldPreview(url: web, modifiers: [.command, .option]))
        #expect(!CasperQuickLookPolicy.shouldPreview(url: dir, modifiers: [.command, .option]))
        #expect(!CasperQuickLookPolicy.shouldPreview(url: appBundle, modifiers: [.command, .option]))
    }

    @Test
    func resolvesSymlinksAndStripsFragmentsSafely() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetFile = dir.appending(path: "notes.md")
        try Data("# Casper".utf8).write(to: targetFile)

        let symlinkToFile = dir.appending(path: "latest.md")
        try FileManager.default.createSymbolicLink(at: symlinkToFile, withDestinationURL: targetFile)

        let appBundle = dir.appending(path: "Demo.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: appBundle, withIntermediateDirectories: false)
        let symlinkToApp = dir.appending(path: "link-app")
        try FileManager.default.createSymbolicLink(at: symlinkToApp, withDestinationURL: appBundle)

        let fragmentURL = URL(string: "\(targetFile.absoluteString)#L10-L20")!
        let canonicalTarget = UntrustedURL.canonicalFilesystemPath(for: targetFile.path)

        #expect(CasperQuickLookPolicy.previewURL(for: symlinkToFile)?.path == canonicalTarget)
        #expect(CasperQuickLookPolicy.previewURL(for: fragmentURL)?.path == canonicalTarget)
        #expect(CasperQuickLookPolicy.previewURL(for: fragmentURL)?.fragment == nil)
        #expect(CasperQuickLookPolicy.previewURL(for: symlinkToApp) == nil)
        #expect(CasperQuickLookPolicy.previewURL(for: dir.appending(path: "missing.png")) == nil)
    }

    @Test
    func stripsOptionOnlyForExactOptionCommandMouseFlags() {
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command, .option]) == [.command])
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [.option]) == [.option])
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command]) == [.command])
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command, .option, .shift]) == [.command, .option, .shift])
    }

    @Test
    func bypassesMouseCaptureForCommandAndOptionCommandChordsWithoutAffectingPlainOrOtherTuiClicks() {
        #expect(
            CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command], mouseCaptured: true)
                == [.command, .shift]
        )
        #expect(
            CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command, .option], mouseCaptured: true)
                == [.command, .shift]
        )
        #expect(
            CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command, .option, .shift], mouseCaptured: true)
                == [.command, .shift]
        )
        #expect(
            CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command, .shift], mouseCaptured: true)
                == [.command, .shift]
        )
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [], mouseCaptured: true) == [])
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [.option], mouseCaptured: true) == [.option])
        #expect(CasperQuickLookPolicy.coreLinkMouseFlags(from: [.control], mouseCaptured: true) == [.control])
        #expect(
            CasperQuickLookPolicy.coreLinkMouseFlags(from: [.command, .control], mouseCaptured: true)
                == [.command, .control]
        )
        #expect(CasperQuickLookPolicy.isQuickLookModifiers([.command, .option], mouseCaptured: true))
        #expect(CasperQuickLookPolicy.isQuickLookModifiers([.command, .option, .shift], mouseCaptured: true))
        #expect(!CasperQuickLookPolicy.isQuickLookModifiers([.command], mouseCaptured: true))
    }

    @Test
    func latchesLeftClickBypassDecisionAcrossChordChangesMidGesture() {
        // Plain press in captured TUI followed by Cmd added mid-drag stays raw so release reaches the TUI.
        #expect(
            CasperQuickLookPolicy.resolvedCoreLinkMouseFlags(
                from: [.command],
                mouseCaptured: true,
                leftPressBypassedCapture: false
            ) == [.command]
        )
        #expect(
            CasperQuickLookPolicy.resolvedCoreLinkMouseFlags(
                from: [.command, .option],
                mouseCaptured: true,
                leftPressBypassedCapture: false
            ) == [.command, .option]
        )

        // Cmd press in captured TUI followed by Cmd released before mouse-up retains Shift bypass.
        #expect(
            CasperQuickLookPolicy.resolvedCoreLinkMouseFlags(
                from: [],
                mouseCaptured: true,
                leftPressBypassedCapture: true
            ) == [.shift]
        )
        #expect(
            CasperQuickLookPolicy.resolvedCoreLinkMouseFlags(
                from: [.command],
                mouseCaptured: true,
                leftPressBypassedCapture: true
            ) == [.command, .shift]
        )

        // Outside mouse capture, latching does not alter modifier rewriting.
        #expect(
            CasperQuickLookPolicy.resolvedCoreLinkMouseFlags(
                from: [.command, .option],
                mouseCaptured: false,
                leftPressBypassedCapture: false
            ) == [.command]
        )
    }

    @Test @MainActor
    func bindsQuickLookDecisionToClickContextIndependentOfGlobalFlags() throws {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appending(path: "doc.md")
        try Data("hello".utf8).write(to: file)
        let canonical = UntrustedURL.canonicalFilesystemPath(for: file.path)

        #expect(CasperQuickLookController.resolvedClickPreview(for: file) == nil)

        let matched = CasperQuickLookController.withClickContext(modifiers: [.command, .option]) {
            CasperQuickLookController.resolvedClickPreview(for: file)
        }
        #expect(matched?.url.path == canonical)

        let cmdOnly = CasperQuickLookController.withClickContext(modifiers: [.command]) {
            CasperQuickLookController.resolvedClickPreview(for: file)
        }
        #expect(cmdOnly == nil)

        #expect(CasperQuickLookController.resolvedClickPreview(for: file) == nil)
    }
}
