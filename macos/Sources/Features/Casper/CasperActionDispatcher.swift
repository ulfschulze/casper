import AppKit
import GhosttyKit
import SwiftUI

enum CasperActionDispatcher {
    static func openTerminalURL(_ value: String) -> Bool {
        if handleIfActionURL(value) { return true }
        let target = UntrustedURL(value)
        switch target.decision {
        case .allow(let url):
            if CasperQuickLookController.handleIfRequested(url) { return true }
            _ = NSWorkspace.shared.open(url)

        case .confirm(let url):
            UntrustedURLAlert.presentConfirmation(for: url, displayString: target.displayString)

        case .deny(let reason):
            UntrustedURLAlert.presentBlock(reason: reason, displayString: target.displayString)
        }
        return true
    }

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
                presentInvalidActionAlert(message: error.message, details: UntrustedURL(rawURL).displayString)
            }
        }

        return true
    }

    @MainActor
    private static func openRunWindow(command: String, workingDirectory: String?) {
        guard let appDelegate = NSApplication.shared.delegate as? AppDelegate else { return }

        var resolvedWorkingDirectory: String?
        if let workingDirectory {
            guard let existingDir = resolveExistingDirectory(workingDirectory) else {
                presentInvalidActionAlert(
                    message: "The requested working directory does not exist or is not a directory.",
                    details: UntrustedURL.escapeUnsafeCharacters(workingDirectory)
                )
                return
            }
            resolvedWorkingDirectory = existingDir
        }

        let requiresPasteProtection = command.contains("\n") || command.contains("\t")
        if requiresPasteProtection && !isClipboardPasteProtectionEnabled(appDelegate.ghostty.config) {
            presentCommandFallbackAlert(
                message: "Multiline command pre-fill requires clipboard-paste-protection to be enabled.",
                command: command
            )
            return
        }

        var config = Ghostty.SurfaceConfiguration()
        config.workingDirectory = resolvedWorkingDirectory

        let controller = TerminalController.newWindow(
            appDelegate.ghostty,
            withBaseConfig: config
        )

        guard let surfaceView = controller.surfaceTree.root?.leftmostLeaf() else { return }

        Task { @MainActor [weak surfaceView] in
            await deliverPrefilledCommand(
                command,
                expectedWorkingDirectory: resolvedWorkingDirectory,
                to: surfaceView
            )
        }
    }

    @MainActor
    private static func waitForShellPwd(on surfaceView: Ghostty.SurfaceView?) async -> String? {
        // Wait for shell integration (OSC 7 pwd) rather than title, since Ghostty assigns a
        // fallback emoji title after 500 ms before the shell is ready.
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            guard let surfaceView else { return nil }
            if let pwd = surfaceView.pwd, !pwd.isEmpty {
                return pwd
            }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return nil
    }

    @MainActor
    private static func deliverPrefilledCommand(
        _ command: String,
        expectedWorkingDirectory: String?,
        to surfaceView: Ghostty.SurfaceView?
    ) async {
        let observedPwd = await waitForShellPwd(on: surfaceView)
        guard let surfaceView, surfaceView.window != nil else { return }

        guard let observedPwd else {
            presentCommandFallbackAlert(
                message: "The new shell did not report readiness in time, so Casper did not inject the command.",
                command: command
            )
            return
        }

        if let expectedWorkingDirectory {
            let actualCanonical = UntrustedURL.canonicalFilesystemPath(for: observedPwd)
            let expectedCanonical = UntrustedURL.canonicalFilesystemPath(for: expectedWorkingDirectory)
            guard actualCanonical == expectedCanonical else {
                presentCommandFallbackAlert(
                    message: "The new window opened in \(actualCanonical) instead of \(expectedCanonical), so Casper did not inject the command.",
                    command: command
                )
                return
            }
        }

        // Brief settle after OSC 7 so zle finishes enabling bracketed paste; pasteText then
        // enforces Ghostty's core bracketed-paste check atomically under the terminal mutex.
        try? await Task.sleep(for: .milliseconds(150))
        guard surfaceView.window != nil else { return }
        surfaceView.surfaceModel?.pasteText(command)
    }

    private static func isClipboardPasteProtectionEnabled(_ config: Ghostty.Config) -> Bool {
        guard let cfg = config.config else { return true }
        var enabled = true
        let key = "clipboard-paste-protection"
        _ = ghostty_config_get(cfg, &enabled, key, UInt(key.utf8.count))
        return enabled
    }

    @MainActor
    private static func copyToClipboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        CasperToastPresenter.show(message: "Copied to clipboard")
    }

    @MainActor
    private static func presentInvalidActionAlert(message: String, details: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Invalid Casper Action Link"
        alert.informativeText = "\(message)\n\n\(details)"
        alert.addButton(withTitle: "OK")
        presentAlert(alert) { _ in }
    }

    @MainActor
    private static func presentCommandFallbackAlert(message: String, command: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Command Not Pre-Filled"
        alert.informativeText = "\(message)\n\n\(command)"
        alert.addButton(withTitle: "Copy Command")
        alert.addButton(withTitle: "Close")
        presentAlert(alert) { response in
            if response == .alertFirstButtonReturn {
                copyToClipboard(command)
            }
        }
    }

    @MainActor
    private static func presentAlert(
        _ alert: NSAlert,
        completion: @escaping (NSApplication.ModalResponse) -> Void
    ) {
        if let window = NSApp.keyWindow {
            alert.beginSheetModal(for: window, completionHandler: completion)
        } else {
            completion(alert.runModal())
        }
    }

    private static func resolveExistingDirectory(_ rawPath: String) -> String? {
        guard rawPath.hasPrefix("/") || rawPath.hasPrefix("~/") else { return nil }
        let expanded = (rawPath as NSString).expandingTildeInPath
        let canonical = UntrustedURL.canonicalFilesystemPath(for: expanded)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: canonical, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        return canonical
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
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.contentView = hosting

        let hostFrame = hostWindow.frame
        let origin = NSPoint(
            x: hostFrame.midX - size.width / 2,
            y: hostFrame.minY + 32 - CasperTokens.toastBottomBleed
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

struct CasperToastView: View {
    let message: String
    var reduceTransparencyOverride: Bool?

    var body: some View {
        HStack(spacing: 10) {
            CRTCasperBadgeView(mood: .done, size: .toast)

            VStack(alignment: .leading, spacing: 1.5) {
                CasperEyebrow(text: "COPIED", tone: .accent(.emerald))
                Text(verbatim: message)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 18)
        .padding(.vertical, 8)
        .modifier(
            CasperGlassSurface(
                isCapsule: true,
                tint: .emerald,
                shadowRadius: 16,
                shadowY: 8,
                reduceTransparencyOverride: reduceTransparencyOverride
            )
        )
        .padding(.horizontal, CasperTokens.toastHorizontalBleed)
        .padding(.top, CasperTokens.toastTopBleed)
        .padding(.bottom, CasperTokens.toastBottomBleed)
    }
}
