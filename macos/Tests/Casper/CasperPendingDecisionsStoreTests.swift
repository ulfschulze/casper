import AppKit
import Foundation
import Testing
@testable import Ghostty

@Suite
@MainActor
struct CasperPendingDecisionsStoreTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("casper-decisions-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeSnapshot(_ snapshot: CasperPendingDecisionsSnapshot, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    @Test
    func decodesProjectionAndAggregatesAcrossSplitSurfaces() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("pending-decisions.json")

        let launchID = UUID().uuidString.lowercased()
        let surfaceA = UUID()
        let surfaceB = UUID()
        let deck1 = UUID()
        let deck2 = UUID()
        let deck3 = UUID()

        let snapshot = CasperPendingDecisionsSnapshot(
            version: 1,
            updatedAt: Date(),
            igorPID: 4242,
            decks: [
                CasperPendingDecision(
                    deckID: deck1,
                    casperSurfaceID: surfaceA.uuidString.lowercased(),
                    casperLaunchID: launchID,
                    title: "Schema Lock",
                    domain: "database",
                    cardCount: 2,
                    createdAt: Date(timeIntervalSince1970: 1000)
                ),
                CasperPendingDecision(
                    deckID: deck2,
                    casperSurfaceID: surfaceA.uuidString.lowercased(),
                    casperLaunchID: launchID,
                    title: "Private Decision",
                    domain: "life_mail",
                    cardCount: 1,
                    createdAt: Date(timeIntervalSince1970: 1010)
                ),
                CasperPendingDecision(
                    deckID: deck3,
                    casperSurfaceID: surfaceB.uuidString.lowercased(),
                    casperLaunchID: launchID,
                    title: "UI Visual Lock",
                    domain: "ui",
                    cardCount: 3,
                    createdAt: Date(timeIntervalSince1970: 1020)
                ),
            ]
        )
        try writeSnapshot(snapshot, to: fileURL)

        var openedURLs: [URL] = []
        let store = CasperPendingDecisionsStore(
            projectionURL: fileURL,
            currentLaunchID: launchID,
            igorProcessValidator: { $0 == 4242 },
            openURLHandler: { url in
                openedURLs.append(url)
                return true
            }
        )
        store.reload()

        #expect(store.decisions(for: surfaceA).map(\.deckID) == [deck1, deck2])
        #expect(store.decisions(for: surfaceB).map(\.deckID) == [deck3])
        #expect(store.totalCount(for: [surfaceA, surfaceB]) == 3)

        // Primary open launches the newest deck on that surface via strict igor://decision/<uuid>.
        #expect(store.openPrimaryDecision(for: surfaceA) == true)
        #expect(openedURLs == [URL(string: "igor://decision/\(deck2.uuidString.lowercased())")!])
        // Opening never clears the sticky decision marker; only Igor updating the projection clears it.
        #expect(store.decisions(for: surfaceA).count == 2)
    }

    @Test
    func rejectsRestoredSurfaceFromPriorCasperLaunchID() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("pending-decisions.json")

        let currentLaunch = UUID().uuidString.lowercased()
        let priorLaunch = UUID().uuidString.lowercased()
        let restoredSurface = UUID()

        let snapshot = CasperPendingDecisionsSnapshot(
            version: 1,
            updatedAt: Date(),
            igorPID: 4242,
            decks: [
                CasperPendingDecision(
                    deckID: UUID(),
                    casperSurfaceID: restoredSurface.uuidString.lowercased(),
                    casperLaunchID: priorLaunch,
                    title: "Old Session Deck",
                    domain: "backend",
                    cardCount: 1,
                    createdAt: Date()
                ),
            ]
        )
        try writeSnapshot(snapshot, to: fileURL)

        let store = CasperPendingDecisionsStore(
            projectionURL: fileURL,
            currentLaunchID: currentLaunch,
            igorProcessValidator: { $0 == 4242 },
            openURLHandler: { _ in true }
        )
        store.reload()
        #expect(store.decisions(for: restoredSurface).isEmpty)
        #expect(store.openPrimaryDecision(for: restoredSurface) == false)
    }

    @Test
    func clearsStaleProjectionWhenIgorExitsOrFileIsRemovedOrSymlinked() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("pending-decisions.json")
        let launchID = UUID().uuidString.lowercased()
        let surface = UUID()

        let snapshot = CasperPendingDecisionsSnapshot(
            version: 1,
            updatedAt: Date(),
            igorPID: 7777,
            decks: [
                CasperPendingDecision(
                    deckID: UUID(),
                    casperSurfaceID: surface.uuidString.lowercased(),
                    casperLaunchID: launchID,
                    title: "Live Deck",
                    domain: "game",
                    cardCount: 1,
                    createdAt: Date()
                ),
            ]
        )
        try writeSnapshot(snapshot, to: fileURL)

        var igorAlive = true
        let store = CasperPendingDecisionsStore(
            projectionURL: fileURL,
            currentLaunchID: launchID,
            igorProcessValidator: { pid in igorAlive && pid == 7777 },
            openURLHandler: { _ in true }
        )
        store.reload()
        #expect(store.decisions(for: surface).count == 1)

        // Igor exits / downgrades: stale projection clears immediately on reload.
        igorAlive = false
        store.reload()
        #expect(store.decisions(for: surface).isEmpty)

        // Igor restarts with matching PID -> valid again; symlinked projection is rejected.
        igorAlive = true
        store.reload()
        #expect(store.decisions(for: surface).count == 1)

        let realFile = dir.appendingPathComponent("real.json")
        try FileManager.default.moveItem(at: fileURL, to: realFile)
        try FileManager.default.createSymbolicLink(at: fileURL, withDestinationURL: realFile)
        store.reload()
        #expect(store.decisions(for: surface).isEmpty)
    }

    @Test
    func reloadsOnAppActivationAfterMissedDistributedNotification() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("pending-decisions.json")
        let launchID = UUID().uuidString.lowercased()
        let surface = UUID()

        let store = CasperPendingDecisionsStore(
            projectionURL: fileURL,
            currentLaunchID: launchID,
            igorProcessValidator: { $0 == 9001 },
            openURLHandler: { _ in true }
        )
        store.start()
        defer { store.stop() }
        #expect(store.decisions(for: surface).isEmpty)

        // Write projection without firing DistributedNotificationCenter; activation must self-heal.
        let snapshot = CasperPendingDecisionsSnapshot(
            version: 1,
            updatedAt: Date(),
            igorPID: 9001,
            decks: [
                CasperPendingDecision(
                    deckID: UUID(),
                    casperSurfaceID: surface.uuidString.lowercased(),
                    casperLaunchID: launchID,
                    title: "Missed DNC Deck",
                    domain: "api",
                    cardCount: 1,
                    createdAt: Date()
                ),
            ]
        )
        try writeSnapshot(snapshot, to: fileURL)

        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: NSApp)
        // Drain main queue Task scheduled by the observer.
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        #expect(store.decisions(for: surface).count == 1)
    }

    @Test
    func decisionShortcutMatchesExactCommandBackslashOnly() {
        let valid = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\\",
            charactersIgnoringModifiers: "\\",
            isARepeat: false,
            keyCode: 42
        )!
        #expect(CasperDecisionShortcut.isOpenDecisionShortcut(valid) == true)

        let repeatEvent = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "\\",
            charactersIgnoringModifiers: "\\",
            isARepeat: true,
            keyCode: 42
        )!
        #expect(CasperDecisionShortcut.isOpenDecisionShortcut(repeatEvent) == false)

        let shiftVariant = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [.command, .shift],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: "|",
            charactersIgnoringModifiers: "\\",
            isARepeat: false,
            keyCode: 42
        )!
        #expect(CasperDecisionShortcut.isOpenDecisionShortcut(shiftVariant) == false)
    }

    @Test
    func paneHeaderStateKeepsPendingDecisionCountIndependentOfFocusAndAttention() {
        let unfocused = CasperPaneHeaderState(
            title: "roll-a-ball",
            subtitle: "~/repos/roll-a-ball",
            isFocused: false,
            attention: .needsInput,
            pendingDecisionCount: 2,
            primaryDecisionTitle: "Visual Lock"
        )
        let focusedAfterAttentionCleared = CasperPaneHeaderState(
            title: "roll-a-ball",
            subtitle: "~/repos/roll-a-ball",
            isFocused: true,
            attention: nil,
            pendingDecisionCount: 2,
            primaryDecisionTitle: "Visual Lock"
        )
        #expect(unfocused.pendingDecisionCount == 2)
        #expect(focusedAfterAttentionCleared.attention == nil)
        #expect(focusedAfterAttentionCleared.pendingDecisionCount == 2)
        #expect(focusedAfterAttentionCleared.primaryDecisionTitle == "Visual Lock")
    }
}
