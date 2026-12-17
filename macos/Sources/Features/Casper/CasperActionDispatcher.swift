import AppKit
import SwiftUI

enum CasperActionDispatcher {
    /// Returns `true` if `rawURL` uses a Casper action scheme (valid or invalid) so
    /// Ghostty never forwards Casper action links to macOS Launch Services.
    static func handleIfActionURL(_ rawURL: String) -> Bool {
        guard let result = CasperActionURL.parse(rawURL) else {
            return false
        }

        // Open-URL callbacks run under Ghostty's renderer mutex; defer AppKit work.
        DispatchQueue.main.async {
            switch result {
            case .success(.runCommand(let command, let workingDirectory)):
                openRunWindow(command: command, workingDirectory: workingDirectory)
            case .success(.copyText(let text)):
                copyToClipboard(text)
            case .failure(let error):
                presentInvalidActionAlert(message: error.message, rawURL: rawURL)
            }
        }

        return true
    }

    @MainActor
    private static func openRunWindow(command: String, workingDirectory: String?) {
        guard let appDelegate = NSApplication.shared.delegate as? AppDelegate else { return }

        var config = Ghostty.SurfaceConfiguration()
        if let resolvedDir = resolveExistingDirectory(workingDirectory) {
            config.workingDirectory = resolvedDir
        }

        let controller = TerminalController.newWindow(
            appDelegate.ghostty,
            withBaseConfig: config
        )

        guard let surfaceView = controller.surfaceTree.root?.leftmostLeaf() else { return }

        Task { @MainActor [weak surfaceView] in
            await deliverPrefilledCommand(command, to: surfaceView)
        }
    }

    @MainActor
    private static func deliverPrefilledCommand(
        _ command: String,
        to surfaceView: Ghostty.SurfaceView?
    ) async {
        // Wait for shell integration (OSC 7 pwd or title) so zle enables bracketed paste
        // before sending multi-line commands, with a bounded fallback timeout.
        let deadline = Date().addingTimeInterval(1.5)
        while Date() < deadline {
            guard let surfaceView, surfaceView.window != nil else { return }
            if surfaceView.pwd != nil || !surfaceView.title.isEmpty {
                break
            }
            try? await Task.sleep(for: .milliseconds(25))
        }

        try? await Task.sleep(for: .milliseconds(150))
        guard let surfaceView, surfaceView.window != nil else { return }
        surfaceView.surfaceModel?.sendText(command)
    }

    @MainActor
    private static func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        CasperToastPresenter.show(message: "Copied to clipboard")
    }

    @MainActor
    private static func presentInvalidActionAlert(message: String, rawURL: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Invalid Casper Action Link"
        alert.informativeText = "\(message)\n\n\(UntrustedURL(rawURL).displayString)"
        alert.addButton(withTitle: "OK")
        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            _ = alert.runModal()
        }
    }

    private static func resolveExistingDirectory(_ rawPath: String?) -> String? {
        guard let rawPath, !rawPath.isEmpty else { return nil }
        let expanded = (rawPath as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return expanded
    }
}

@MainActor
private enum CasperToastPresenter {
    private static var activePanel: NSPanel?
    private static var dismissTask: Task<Void, Never>?

    static func show(message: String) {
        dismissTask?.cancel()
        activePanel?.orderOut(nil)

        guard let hostWindow = NSApp.keyWindow ?? NSApp.mainWindow else { return }

        let view = CasperToastView(message: message)
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.contentView = hosting

        let hostFrame = hostWindow.frame
        let origin = NSPoint(
            x: hostFrame.midX - size.width / 2,
            y: hostFrame.minY + 32
        )
        panel.setFrameOrigin(origin)
        panel.alphaValue = 0
        panel.orderFront(nil)
        activePanel = panel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1
        }

        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1150))
            guard !Task.isCancelled, activePanel === panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    if activePanel === panel {
                        panel.orderOut(nil)
                        activePanel = nil
                    }
                }
            })
        }
    }
}

private struct CasperToastView: View {
    @Environment(\.colorScheme) private var colorScheme
    let message: String

    private var accentColor: Color {
        colorScheme == .dark
            ? Color(red: 0.46, green: 0.88, blue: 0.92)
            : Color(red: 0.16, green: 0.56, blue: 0.62)
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(accentColor)
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(accentColor.opacity(0.45), lineWidth: 1)
        )
        .padding(4)
    }
}
