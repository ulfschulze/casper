import AppKit
import QuickLookUI

enum CasperQuickLookPolicy {
    static let previewModifiers: NSEvent.ModifierFlags = [.command, .option]

    static func isQuickLookModifiers(_ flags: NSEvent.ModifierFlags) -> Bool {
        let relevant = flags.intersection([.command, .option, .control, .shift])
        return relevant == previewModifiers
    }

    static func shouldPreview(url: URL, modifiers: NSEvent.ModifierFlags) -> Bool {
        guard isQuickLookModifiers(modifiers) else { return false }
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

    /// Strips `.option` when Option+Cmd is held on mouse link actions so Ghostty's core
    /// (which checks exact `Cmd` equality) still resolves both OSC 8 and bare links.
    static func coreLinkMouseFlags(from flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        isQuickLookModifiers(flags) ? flags.subtracting(.option) : flags
    }
}

@MainActor
final class CasperQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = CasperQuickLookController()

    private var previewItem: URL?

    nonisolated static func handleIfRequested(_ url: URL) -> Bool {
        guard CasperQuickLookPolicy.isQuickLookModifiers(NSEvent.modifierFlags),
              let canonical = CasperQuickLookPolicy.previewURL(for: url) else {
            return false
        }

        // Open-URL callbacks hold Ghostty's renderer mutex; defer QuickLook UI to main loop.
        DispatchQueue.main.async {
            Self.shared.preview(canonical)
        }
        return true
    }

    func preview(_ url: URL) {
        guard let canonical = CasperQuickLookPolicy.previewURL(for: url) else { return }
        previewItem = canonical
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func beginControl(of panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
    }

    func endControl(of panel: QLPreviewPanel) {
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
            }
            return true
        }
        return false
    }
}

extension BaseTerminalController {
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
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
        casperQuickLookModifierActive = CasperQuickLookPolicy.isQuickLookModifiers(modifierFlags)
        guard let surfaceModel else { return }
        let coreFlags = CasperQuickLookPolicy.coreLinkMouseFlags(from: modifierFlags)
        let mouseEvent = Ghostty.Input.MousePosEvent(
            x: pos.x,
            y: frame.height - pos.y,
            mods: .init(nsFlags: coreFlags)
        )
        surfaceModel.sendMousePos(mouseEvent)
    }

    func casperPrepareMouseDown(_ event: NSEvent) {
        casperAttention = nil
        guard CasperQuickLookPolicy.isQuickLookModifiers(event.modifierFlags) else { return }
        let pos = convert(event.locationInWindow, from: nil)
        casperSendMousePos(pos, modifierFlags: event.modifierFlags)
    }

    func casperSyncQuickLookModifiers(_ flags: NSEvent.ModifierFlags) {
        let active = CasperQuickLookPolicy.isQuickLookModifiers(flags)
        casperQuickLookModifierActive = active
        guard active, mouseOverSurface, let pos = mouseLocationInSurface else { return }
        casperSendMousePos(pos, modifierFlags: flags)
    }
}
