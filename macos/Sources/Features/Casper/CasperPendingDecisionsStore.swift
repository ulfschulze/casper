import AppKit
import Combine
import Darwin
import Foundation

/// Per-process identity injected as `CASPER_LAUNCH_ID` into every terminal surface so
/// macOS window-restored surfaces (which reuse saved `SurfaceView.id` UUIDs) never match stale decisions.
enum CasperLaunchIdentity {
    static let current: String = UUID().uuidString.lowercased()
}

struct CasperPendingDecision: Codable, Equatable, Sendable, Identifiable {
    let deckID: UUID
    let casperSurfaceID: String
    let casperLaunchID: String?
    let title: String
    let domain: String
    let cardCount: Int
    let createdAt: Date

    var id: UUID { deckID }

    var surfaceUUID: UUID? {
        UUID(uuidString: casperSurfaceID.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var openURL: URL? {
        URL(string: "igor://decision/\(deckID.uuidString.lowercased())")
    }

    enum CodingKeys: String, CodingKey {
        case deckID = "deck_id"
        case casperSurfaceID = "casper_surface_id"
        case casperLaunchID = "casper_launch_id"
        case title
        case domain
        case cardCount = "card_count"
        case createdAt = "created_at"
    }
}

struct CasperPendingDecisionsSnapshot: Codable, Equatable, Sendable {
    let version: Int
    let updatedAt: Date
    let igorPID: Int32
    let decks: [CasperPendingDecision]

    enum CodingKeys: String, CodingKey {
        case version
        case updatedAt = "updated_at"
        case igorPID = "igor_pid"
        case decks
    }
}

enum CasperDecisionShortcut {
    static let displayLabel = "⌘\\"

    static func isOpenDecisionShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, !event.isARepeat else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers == .command else { return false }
        return event.keyCode == 42 || event.charactersIgnoringModifiers == "\\"
    }
}

/// Observes Igor's atomic `pending-decisions.json` projection without opening SQLite or media files.
/// Never clears on focus, click, keystroke, or bell; only clears when Igor resolves/supersedes the deck or exits.
@MainActor
final class CasperPendingDecisionsStore: ObservableObject {
    static let shared = CasperPendingDecisionsStore()

    nonisolated static let igorBundleID = "com.ulfschulze.igor"
    nonisolated static let pendingDecisionsChangedNotification = Notification.Name("com.ulfschulze.igor.pendingDecisionsChanged")
    nonisolated static let maxProjectionBytes = 262_144

    nonisolated static var defaultProjectionURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Igor", isDirectory: true)
            .appendingPathComponent("pending-decisions.json", isDirectory: false)
    }

    @Published private(set) var decisionsBySurfaceID: [UUID: [CasperPendingDecision]] = [:]

    private let projectionURL: URL
    private let currentLaunchID: String
    private let igorProcessValidator: (Int32) -> Bool
    private let openURLHandler: (URL) -> Bool
    private var distributedObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?
    private var isStarted = false

    init(
        projectionURL: URL = CasperPendingDecisionsStore.defaultProjectionURL,
        currentLaunchID: String = CasperLaunchIdentity.current,
        igorProcessValidator: @escaping (Int32) -> Bool = CasperPendingDecisionsStore.isLiveIgorProcess,
        openURLHandler: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }
    ) {
        self.projectionURL = projectionURL
        self.currentLaunchID = currentLaunchID
        self.igorProcessValidator = igorProcessValidator
        self.openURLHandler = openURLHandler
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        reload()

        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.pendingDecisionsChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reload()
            }
        }

        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reload()
            }
        }

        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.igorBundleID else { return }
            MainActor.assumeIsolated {
                self?.reload()
            }
        }
    }

    func stop() {
        if let distributedObserver {
            DistributedNotificationCenter.default().removeObserver(distributedObserver)
            self.distributedObserver = nil
        }
        if let activationObserver {
            NotificationCenter.default.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
            self.terminationObserver = nil
        }
        isStarted = false
    }

    func reload() {
        guard let data = Self.readRegularFileBounded(at: projectionURL, maxBytes: Self.maxProjectionBytes) else {
            applyGrouped([:])
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let snapshot = try? decoder.decode(CasperPendingDecisionsSnapshot.self, from: data),
              snapshot.version == 1,
              snapshot.igorPID > 0,
              igorProcessValidator(snapshot.igorPID) else {
            applyGrouped([:])
            return
        }

        var grouped: [UUID: [CasperPendingDecision]] = [:]
        for deck in snapshot.decks {
            guard let surfaceUUID = deck.surfaceUUID else { continue }
            // Reject decisions from a prior Casper launch so macOS-restored surfaces never inherit stale badges.
            if let launchID = deck.casperLaunchID?.trimmingCharacters(in: .whitespacesAndNewlines),
               !launchID.isEmpty,
               launchID.caseInsensitiveCompare(currentLaunchID) != .orderedSame {
                continue
            }
            grouped[surfaceUUID, default: []].append(deck)
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.createdAt < $1.createdAt }
        }
        applyGrouped(grouped)
    }

    func decisions(for surfaceID: UUID) -> [CasperPendingDecision] {
        decisionsBySurfaceID[surfaceID] ?? []
    }

    func totalCount(for surfaceIDs: some Sequence<UUID>) -> Int {
        var total = 0
        for id in surfaceIDs {
            total += decisionsBySurfaceID[id]?.count ?? 0
        }
        return total
    }

    @discardableResult
    func openDecision(_ decision: CasperPendingDecision) -> Bool {
        guard let url = decision.openURL else { return false }
        return openURLHandler(url)
    }

    @discardableResult
    func openPrimaryDecision(for surfaceID: UUID) -> Bool {
        guard let latest = decisions(for: surfaceID).last else { return false }
        return openDecision(latest)
    }

    private func applyGrouped(_ next: [UUID: [CasperPendingDecision]]) {
        if decisionsBySurfaceID != next {
            decisionsBySurfaceID = next
        }
    }

    nonisolated static func isLiveIgorProcess(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: igorBundleID).contains {
            $0.processIdentifier == pid && !$0.isTerminated
        }
    }

    private static func readRegularFileBounded(at url: URL, maxBytes: Int) -> Data? {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var st = stat()
        guard Darwin.fstat(fd, &st) == 0,
              (st.st_mode & S_IFMT) == S_IFREG,
              st.st_size > 0,
              st.st_size <= off_t(maxBytes) else {
            return nil
        }
        guard let data = try? handle.read(upToCount: maxBytes + 1),
              !data.isEmpty,
              data.count <= maxBytes else {
            return nil
        }
        return data
    }
}
