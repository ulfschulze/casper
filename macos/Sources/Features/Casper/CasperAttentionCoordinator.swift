import AppKit
import GhosttyKit

enum CasperAttentionCoordinator {
    static func recordNotification(title: String, body: String, on surfaceView: Ghostty.SurfaceView) {
        let kind = CasperAttentionClassifier.classifyNotification(title: title, body: body)
        record(kind, on: surfaceView)
    }

    static func recordBell(on surfaceView: Ghostty.SurfaceView) {
        record(.needsInput, on: surfaceView)
    }

    static func recordCommandFinished(
        _ command: ghostty_action_command_finished_s,
        on surfaceView: Ghostty.SurfaceView
    ) {
        recordCommandFinished(
            exitCode: Int(command.exit_code),
            duration: Duration.nanoseconds(command.duration),
            on: surfaceView
        )
    }

    static func recordCommandFinished(
        exitCode: Int,
        duration: Duration,
        on surfaceView: Ghostty.SurfaceView
    ) {
        let seconds = Double(duration.components.seconds)
            + Double(duration.components.attoseconds) / 1e18
        DispatchQueue.main.async { [weak surfaceView] in
            guard let surfaceView, !isActivelyFocused(surfaceView) else { return }
            let next = CasperAttentionClassifier.resolvedCommandFinished(
                current: surfaceView.casperAttention,
                exitCode: exitCode,
                durationSeconds: seconds
            )
            if surfaceView.casperAttention != next {
                surfaceView.casperAttention = next
            }
        }
    }

    private static func record(_ kind: CasperAttentionKind, on surfaceView: Ghostty.SurfaceView) {
        // Core callbacks run on renderer/io threads; update @Published UI state on main actor.
        DispatchQueue.main.async { [weak surfaceView] in
            guard let surfaceView, !isActivelyFocused(surfaceView) else { return }
            surfaceView.casperAttention = CasperAttentionClassifier.merged(
                current: surfaceView.casperAttention,
                incoming: kind
            )
        }
    }

    @MainActor
    private static func isActivelyFocused(_ surfaceView: Ghostty.SurfaceView) -> Bool {
        guard NSApp.isActive else { return false }
        guard let window = surfaceView.window, window.isKeyWindow else { return false }
        return surfaceView.focused
    }
}
