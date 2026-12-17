import Foundation
import Testing
@testable import Ghostty

@Suite
struct CasperPaneStateTests {
    @Test
    func resolvesPaneTitlePriority() {
        #expect(
            CasperPaneTitle.resolve(
                titleOverride: "Custom Tab",
                pwd: "/Users/ulf/repos/igor",
                terminalTitle: "zsh",
                homeDirectory: "/Users/ulf"
            ) == "Custom Tab"
        )
        #expect(
            CasperPaneTitle.resolve(
                titleOverride: nil,
                pwd: "/Users/ulf/repos/get-money-roll-a-ball.feat-lan-multiplayer",
                terminalTitle: "agy",
                homeDirectory: "/Users/ulf"
            ) == "get-money-roll-a-ball.feat-lan-multiplayer"
        )
        #expect(
            CasperPaneTitle.resolve(
                titleOverride: nil,
                pwd: "/Users/ulf/",
                terminalTitle: "zsh",
                homeDirectory: "/Users/ulf"
            ) == "~"
        )
        #expect(
            CasperPaneTitle.resolve(
                titleOverride: nil,
                pwd: nil,
                terminalTitle: "ssh prod",
                homeDirectory: "/Users/ulf"
            ) == "ssh prod"
        )
        #expect(
            CasperPaneTitle.resolve(
                titleOverride: nil,
                pwd: nil,
                terminalTitle: "👻",
                homeDirectory: "/Users/ulf"
            ) == "Casper"
        )
    }

    @Test
    func classifiesNotificationsBySeverityAndIntent() {
        #expect(CasperAttentionClassifier.classifyNotification(title: "Build Failed", body: "exit 1") == .error)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Approval needed", body: "Run command?") == .needsInput)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Approval needed", body: "Run rg error?") == .needsInput)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Claude", body: "Waiting for your input") == .needsInput)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Claude", body: "Needs your permission to use Bash") == .needsInput)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Command Succeeded", body: "Tests passed") == .done)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Build complete", body: "0 errors") == .done)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Tests", body: "All tests passed, 0 failed") == .done)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Build", body: "Compiled with no errors") == .done)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Update", body: "Fixed the crash on startup; tests pass") == .done)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Status", body: "Finished; input validation added") == .done)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Status", body: "Task incomplete") == .needsInput)
        #expect(CasperAttentionClassifier.classifyNotification(title: "Notice", body: "Check window") == .needsInput)
    }

    @Test
    func classifiesCommandFinishedWithDurationThreshold() {
        #expect(CasperAttentionClassifier.classifyCommandFinished(exitCode: 0, durationSeconds: 0.4) == nil)
        #expect(CasperAttentionClassifier.classifyCommandFinished(exitCode: 1, durationSeconds: 2.9) == nil)
        #expect(CasperAttentionClassifier.classifyCommandFinished(exitCode: 0, durationSeconds: 3.0) == .done)
        #expect(CasperAttentionClassifier.classifyCommandFinished(exitCode: -1, durationSeconds: 3.5) == .done)
        #expect(CasperAttentionClassifier.classifyCommandFinished(exitCode: 1, durationSeconds: 5.2) == .error)
    }

    @Test
    func mergesAttentionWithoutDowngradingHigherPriority() {
        #expect(CasperAttentionClassifier.merged(current: nil, incoming: .done) == .done)
        #expect(CasperAttentionClassifier.merged(current: .done, incoming: .error) == .error)
        #expect(CasperAttentionClassifier.merged(current: .done, incoming: .needsInput) == .needsInput)
        #expect(CasperAttentionClassifier.merged(current: .error, incoming: .needsInput) == .needsInput)
        #expect(CasperAttentionClassifier.merged(current: .error, incoming: .done) == .error)
        #expect(CasperAttentionClassifier.merged(current: .needsInput, incoming: .done) == .needsInput)
        #expect(CasperAttentionClassifier.merged(current: .needsInput, incoming: .error) == .needsInput)
    }

    @Test
    func resolvesCommandFinishedClearingStaleErrorOnZeroExit() {
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: .error,
                exitCode: 0,
                durationSeconds: 5.0
            ) == .done
        )
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: .error,
                exitCode: 0,
                durationSeconds: 0.4
            ) == nil
        )
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: .error,
                exitCode: -1,
                durationSeconds: 5.0
            ) == .error
        )
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: .error,
                exitCode: 1,
                durationSeconds: 0.4
            ) == .error
        )
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: .needsInput,
                exitCode: 0,
                durationSeconds: 5.0
            ) == .needsInput
        )
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: .done,
                exitCode: 1,
                durationSeconds: 4.0
            ) == .error
        )
        #expect(
            CasperAttentionClassifier.resolvedCommandFinished(
                current: nil,
                exitCode: 0,
                durationSeconds: 0.4
            ) == nil
        )
    }

    @Test
    func abbreviatesPathRespectingHomeComponentBoundary() {
        #expect(CasperPaneTitle.abbreviatedPath("/Users/ulf", homeDirectory: "/Users/ulf") == "~")
        #expect(CasperPaneTitle.abbreviatedPath("/Users/ulf/", homeDirectory: "/Users/ulf") == "~")
        #expect(
            CasperPaneTitle.abbreviatedPath(
                "/Users/ulf/repos/steuererklaerung-unterlagen-2026",
                homeDirectory: "/Users/ulf"
            ) == "~/repos/steuererklaerung-unterlagen-2026"
        )
        // Must not treat /Users/ulf2 as under /Users/ulf.
        #expect(
            CasperPaneTitle.abbreviatedPath("/Users/ulf2/repos/casper", homeDirectory: "/Users/ulf")
                == "/Users/ulf2/repos/casper"
        )
        #expect(CasperPaneTitle.abbreviatedPath("/", homeDirectory: "/Users/ulf") == "/")
    }

    @Test
    func resolvesSubtitleOnlyWhenDistinctFromTitle() {
        #expect(
            CasperPaneTitle.resolveSubtitle(
                title: "casper",
                pwd: "/Users/ulf/repos/casper",
                homeDirectory: "/Users/ulf"
            ) == "~/repos/casper"
        )
        #expect(
            CasperPaneTitle.resolveSubtitle(
                title: "~",
                pwd: "/Users/ulf",
                homeDirectory: "/Users/ulf"
            ) == nil
        )
        #expect(
            CasperPaneTitle.resolveSubtitle(
                title: "/",
                pwd: "/",
                homeDirectory: "/Users/ulf"
            ) == nil
        )
        #expect(
            CasperPaneTitle.resolveSubtitle(
                title: "Casper",
                pwd: nil,
                homeDirectory: "/Users/ulf"
            ) == nil
        )
    }
}
