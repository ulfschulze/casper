import AppKit
import GhosttyKit
import QuickLookUI

enum CasperQuickLookPolicy {
    static let previewModifiers: NSEvent.ModifierFlags = [.command, .option]
    static let capturedPreviewModifiers: NSEvent.ModifierFlags = [.command, .option, .shift]

    static func isQuickLookModifiers(
        _ flags: NSEvent.ModifierFlags,
        mouseCaptured: Bool = false
    ) -> Bool {
        let relevant = flags.intersection([.command, .option, .control, .shift])
        if mouseCaptured {
            return relevant == previewModifiers || relevant == capturedPreviewModifiers
        }
        return relevant == previewModifiers
    }

    static func shouldPreview(
        url: URL,
        modifiers: NSEvent.ModifierFlags,
        mouseCaptured: Bool = false
    ) -> Bool {
        guard isQuickLookModifiers(modifiers, mouseCaptured: mouseCaptured) else { return false }
        return previewURL(for: url) != nil
    }

    static func isPreviewableLocalFile(_ url: URL) -> Bool {
        previewURL(for: url) != nil
    }

    static func previewURL(for url: URL) -> URL? {
        guard url.isFileURL else { return nil }
        let rawPath = url.path
        guard rawPath.hasPrefix("/") else { return nil }
        let canonicalPath = UntrustedURL.canonicalFilesystemPath(for: rawPath)
        let canonical = URL(filePath: canonicalPath, directoryHint: .checkFileSystem)
        guard canonical.pathExtension.lowercased() != "app" else { return nil }
        let values = try? canonical.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isPackageKey])
        guard values?.isRegularFile == true, values?.isDirectory != true, values?.isPackage != true else {
            return nil
        }
        return canonical
    }

    /// Rewrites Casper's link chords for Ghostty's core mouse handler: strips `.option`
    /// for QuickLook, and injects `.shift` on `⌘` / `⌥⌘` under mouse capture (since SGR
    /// mouse reporting never encodes Command) so link hover and click bypass TUI capture.
    static func coreLinkMouseFlags(
        from flags: NSEvent.ModifierFlags,
        mouseCaptured: Bool = false
    ) -> NSEvent.ModifierFlags {
        let relevant = flags.intersection([.command, .option, .control, .shift])
        if mouseCaptured {
            switch relevant {
            case [.command]:
                return flags.union(.shift)
            case previewModifiers:
                return flags.subtracting(.option).union(.shift)
            case capturedPreviewModifiers:
                return flags.subtracting(.option)
            default:
                return flags
            }
        }
        return relevant == previewModifiers ? flags.subtracting(.option) : flags
    }

    /// Keeps left-click ownership latched to the press decision so chord changes mid-click
    /// cannot split press and release between Casper and a mouse-capturing TUI.
    static func resolvedCoreLinkMouseFlags(
        from flags: NSEvent.ModifierFlags,
        mouseCaptured: Bool,
        leftPressBypassedCapture: Bool?
    ) -> NSEvent.ModifierFlags {
        let coreFlags = coreLinkMouseFlags(from: flags, mouseCaptured: mouseCaptured)
        guard mouseCaptured, let bypassed = leftPressBypassedCapture else { return coreFlags }
        return bypassed ? coreFlags.union(.shift) : flags
    }
}

@MainActor
final class CasperQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    struct ClickContext {
        let modifierFlags: NSEvent.ModifierFlags
        let mouseCaptured: Bool
        weak var controller: BaseTerminalController?
    }

    static let shared = CasperQuickLookController()

    private static var activeClickContext: ClickContext?

    private var previewItem: URL?
    private weak var activeController: BaseTerminalController?
    private weak var controllingPanel: QLPreviewPanel?
    private var isPresentingPanel = false

    static func withClickContext<T>(
        modifiers: NSEvent.ModifierFlags,
        mouseCaptured: Bool = false,
        controller: BaseTerminalController? = nil,
        _ body: () -> T
    ) -> T {
        let previous = activeClickContext
        activeClickContext = ClickContext(
            modifierFlags: modifiers,
            mouseCaptured: mouseCaptured,
            controller: controller
        )
        defer { activeClickContext = previous }
        return body()
    }

    static func resolvedClickPreview(for url: URL) -> (url: URL, controller: BaseTerminalController?)? {
        guard let context = activeClickContext,
              CasperQuickLookPolicy.shouldPreview(
                  url: url,
                  modifiers: context.modifierFlags,
                  mouseCaptured: context.mouseCaptured
              ),
              let canonical = CasperQuickLookPolicy.previewURL(for: url) else {
            return nil
        }
        return (canonical, context.controller)
    }

    /// Evaluates whether the active click context should route `url` to QuickLook.
    nonisolated static func handleIfRequested(_ url: URL) -> Bool {
        guard Thread.isMainThread else { return false }
        return MainActor.assumeIsolated {
            guard let target = resolvedClickPreview(for: url) else {
                return false
            }

            // Open-URL callbacks hold Ghostty's renderer mutex; defer QuickLook UI to main loop.
            DispatchQueue.main.async {
                Self.shared.preview(target.url, from: target.controller)
            }
            return true
        }
    }

    func preview(_ url: URL, from controller: BaseTerminalController? = nil) {
        guard let canonical = CasperQuickLookPolicy.previewURL(for: url) else { return }
        previewItem = canonical
        activeController = controller
        guard let panel = QLPreviewPanel.shared() else { return }

        isPresentingPanel = true
        defer { isPresentingPanel = false }

        if controllingPanel === panel {
            panel.reloadData()
            panel.makeKeyAndOrderFront(nil)
            return
        }

        // Only mutate dataSource/delegate inside beginPreviewPanelControl per QLPreviewPanel contract.
        controller?.window?.makeKeyAndOrderFront(nil)
        panel.makeKeyAndOrderFront(nil)
        if controllingPanel !== panel {
            panel.updateController()
        }
    }

    func shouldAcceptControl(for controller: BaseTerminalController) -> Bool {
        guard previewItem != nil else { return false }
        return activeController == nil || activeController === controller
    }

    func ownsPreview(for controller: BaseTerminalController) -> Bool {
        guard activeController === controller else { return false }
        return isPresentingPanel || controllingPanel != nil
    }

    func beginControl(of panel: QLPreviewPanel) {
        controllingPanel = panel
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func endControl(of panel: QLPreviewPanel) {
        if controllingPanel === panel {
            controllingPanel = nil
        }
        if panel.dataSource === self {
            panel.dataSource = nil
        }
        if panel.delegate === self {
            panel.delegate = nil
        }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            previewItem == nil ? 0 : 1
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            previewItem as NSURL?
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else {
            return false
        }
        if event.keyCode == 49 || event.keyCode == 53 {
            MainActor.assumeIsolated {
                panel.orderOut(nil)
                activeController?.window?.makeKeyAndOrderFront(nil)
            }
            return true
        }
        return false
    }
}

extension BaseTerminalController {
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        CasperQuickLookController.shared.shouldAcceptControl(for: self)
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        CasperQuickLookController.shared.beginControl(of: panel)
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        CasperQuickLookController.shared.endControl(of: panel)
    }
}

extension Ghostty.SurfaceView {
    func casperSendMousePos(_ pos: CGPoint, modifierFlags: NSEvent.ModifierFlags) {
        let captured = surfaceModel?.mouseCaptured ?? false
        casperQuickLookModifierActive = CasperQuickLookPolicy.isQuickLookModifiers(
            modifierFlags,
            mouseCaptured: captured
        )
        guard let surfaceModel else { return }
        let coreFlags = casperCoreFlags(from: modifierFlags, mouseCaptured: captured)
        if captured, hoverUrl != nil, !coreFlags.contains(.shift), NSEvent.pressedMouseButtons == 0 {
            // Core skips link refresh under capture without shift, so it never clears stale hover itself.
            casperResendMousePos(pos, coreFlags: coreFlags)
            return
        }
        let mouseEvent = Ghostty.Input.MousePosEvent(
            x: pos.x,
            y: frame.height - pos.y,
            mods: .init(nsFlags: coreFlags)
        )
        surfaceModel.sendMousePos(mouseEvent)
    }

    func casperSendRawMousePos(_ pos: CGPoint, modifierFlags: NSEvent.ModifierFlags) {
        guard let surfaceModel else { return }
        surfaceModel.sendMousePos(.init(
            x: pos.x,
            y: frame.height - pos.y,
            mods: .init(nsFlags: modifierFlags)
        ))
    }

    func casperHandleLeftMouseDown(_ event: NSEvent) {
        casperAttention = nil
        guard let surface = self.surface else { return }
        let captured = surfaceModel?.mouseCaptured ?? false
        let coreFlags = CasperQuickLookPolicy.coreLinkMouseFlags(
            from: event.modifierFlags,
            mouseCaptured: captured
        )
        let bypassesCapture = captured && coreFlags != event.modifierFlags
        casperLeftPressBypassedCapture = captured ? bypassesCapture : nil
        casperPrepareLeftMouseDown(
            event: event,
            captured: captured,
            bypassesCapture: bypassesCapture,
            coreFlags: coreFlags
        )
        let mods = Ghostty.ghosttyMods(coreFlags)
        ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_LEFT, mods)
    }

    func casperHandleLeftMouseUp(_ event: NSEvent) {
        guard let surface = self.surface else { return }
        let captured = surfaceModel?.mouseCaptured ?? false
        let coreFlags = casperCoreFlags(from: event.modifierFlags, mouseCaptured: captured)
        defer { casperLeftPressBypassedCapture = nil }
        let mods = Ghostty.ghosttyMods(coreFlags)
        let controller = BaseTerminalController.controller(owning: self)
        CasperQuickLookController.withClickContext(
            modifiers: event.modifierFlags,
            mouseCaptured: captured,
            controller: controller
        ) {
            ghostty_surface_mouse_button(surface, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_LEFT, mods)
        }
    }

    func casperSyncQuickLookModifiers(_ flags: NSEvent.ModifierFlags) {
        let captured = surfaceModel?.mouseCaptured ?? false
        casperQuickLookModifierActive = CasperQuickLookPolicy.isQuickLookModifiers(
            flags,
            mouseCaptured: captured
        )
        guard mouseOverSurface,
              NSEvent.pressedMouseButtons == 0,
              let pos = mouseLocationInSurface else {
            return
        }
        let coreFlags = CasperQuickLookPolicy.coreLinkMouseFlags(from: flags, mouseCaptured: captured)
        if coreFlags != flags {
            casperForceLinkRefresh(at: pos, modifierFlags: flags, mouseCaptured: captured)
        }
    }

    func casperSendMouseScroll(_ event: Ghostty.Input.MouseScrollEvent, modifierFlags: NSEvent.ModifierFlags) {
        guard let surfaceModel else { return }
        let captured = surfaceModel.mouseCaptured
        guard captured,
              NSEvent.pressedMouseButtons == 0,
              let pos = mouseLocationInSurface,
              CasperQuickLookPolicy.coreLinkMouseFlags(from: modifierFlags, mouseCaptured: captured) != modifierFlags
        else {
            surfaceModel.sendMouseScroll(event)
            return
        }
        // Core reports scroll with its last mouse mods; hide synthesized shift from the TUI.
        casperResendMousePos(pos, coreFlags: modifierFlags)
        surfaceModel.sendMouseScroll(event)
        casperForceLinkRefresh(at: pos, modifierFlags: modifierFlags, mouseCaptured: captured)
    }

    private func casperPrepareLeftMouseDown(
        event: NSEvent,
        captured: Bool,
        bypassesCapture: Bool,
        coreFlags: NSEvent.ModifierFlags
    ) {
        if bypassesCapture, !event.modifierFlags.contains(.shift) {
            // A zero-delta scroll drops any active selection unreported so core does not shift-extend it.
            surfaceModel?.sendMouseScroll(.init(x: 0, y: 0, mods: .init(precision: false, momentum: .none)))
        }
        let pos = convert(event.locationInWindow, from: nil)
        if coreFlags != event.modifierFlags {
            if hoverUrl == nil {
                casperForceLinkRefresh(at: pos, modifierFlags: event.modifierFlags, mouseCaptured: captured)
            } else {
                casperSendMousePos(pos, modifierFlags: event.modifierFlags)
            }
        } else if captured, hoverUrl != nil, !coreFlags.contains(.shift) {
            // Clear stale hover before a plain press so (-1, -1) never reaches the TUI mid-drag.
            casperResendMousePos(pos, coreFlags: coreFlags)
        }
    }

    private func casperCoreFlags(
        from flags: NSEvent.ModifierFlags,
        mouseCaptured: Bool
    ) -> NSEvent.ModifierFlags {
        CasperQuickLookPolicy.resolvedCoreLinkMouseFlags(
            from: flags,
            mouseCaptured: mouseCaptured,
            leftPressBypassedCapture: casperLeftPressBypassedCapture
        )
    }

    private func casperForceLinkRefresh(
        at pos: CGPoint,
        modifierFlags: NSEvent.ModifierFlags,
        mouseCaptured: Bool
    ) {
        let coreFlags = CasperQuickLookPolicy.coreLinkMouseFlags(
            from: modifierFlags,
            mouseCaptured: mouseCaptured
        )
        casperResendMousePos(pos, coreFlags: coreFlags)
    }

    private func casperResendMousePos(_ pos: CGPoint, coreFlags: NSEvent.ModifierFlags) {
        guard let surfaceModel else { return }
        // Reset core cursor_pos (<1px dedup in embedded.zig) and cached link_point before re-sending.
        surfaceModel.sendMousePos(.init(x: -1, y: -1, mods: .init(nsFlags: coreFlags)))
        surfaceModel.sendMousePos(.init(x: pos.x, y: frame.height - pos.y, mods: .init(nsFlags: coreFlags)))
    }
}
