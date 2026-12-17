import Foundation

struct CasperHoverPresentation: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case quickLook
        case runCommand(isMultiline: Bool)
        case copyText
        case open
        case confirm
        case blocked
        case invalidAction
    }

    let kind: Kind
    let eyebrow: String
    let detail: String
    let shortcut: String?

    /// Classifies hovered links in the exact dispatch order of `CasperActionDispatcher.openTerminalURL`.
    static func resolve(
        url: String,
        isQuickLookActive: Bool,
        mouseCaptured: Bool = false
    ) -> CasperHoverPresentation {
        if let actionResult = CasperActionURL.parse(url) {
            return resolveAction(actionResult, mouseCaptured: mouseCaptured)
        }

        let target = UntrustedURL(url)
        switch target.decision {
        case .deny(let reason):
            return CasperHoverPresentation(
                kind: .blocked,
                eyebrow: "BLOCKED",
                detail: "\(reason.message) \(target.displayString)",
                shortcut: nil
            )

        case .confirm:
            return CasperHoverPresentation(
                kind: .confirm,
                eyebrow: "CONFIRM LINK",
                detail: target.displayString,
                shortcut: mouseCaptured ? "⇧⌘Click" : "⌘Click"
            )

        case .allow(let resolved):
            if isQuickLookActive && CasperQuickLookPolicy.isPreviewableLocalFile(resolved) {
                return CasperHoverPresentation(
                    kind: .quickLook,
                    eyebrow: "QUICKLOOK",
                    detail: target.displayString,
                    shortcut: mouseCaptured ? "⇧⌥⌘Click" : "⌥⌘Click"
                )
            }
            return CasperHoverPresentation(
                kind: .open,
                eyebrow: "OPEN",
                detail: target.displayString,
                shortcut: mouseCaptured ? "⇧⌘Click" : "⌘Click"
            )
        }
    }

    private static func resolveAction(
        _ result: Result<CasperActionURL, CasperActionURL.ParseError>,
        mouseCaptured: Bool
    ) -> CasperHoverPresentation {
        let clickShortcut = mouseCaptured ? "⇧⌘Click" : "⌘Click"
        switch result {
        case .success(let action):
            switch action {
            case .runCommand(let command, _):
                let isMultiline = command.contains("\n")
                return CasperHoverPresentation(
                    kind: .runCommand(isMultiline: isMultiline),
                    eyebrow: isMultiline ? "RUN MULTILINE IN NEW WINDOW" : "RUN IN NEW WINDOW",
                    detail: action.hoverDetail,
                    shortcut: clickShortcut
                )
            case .copyText:
                return CasperHoverPresentation(
                    kind: .copyText,
                    eyebrow: "COPY",
                    detail: action.hoverDetail,
                    shortcut: clickShortcut
                )
            }

        case .failure(let error):
            return CasperHoverPresentation(
                kind: .invalidAction,
                eyebrow: "INVALID ACTION",
                detail: error.message,
                shortcut: nil
            )
        }
    }
}
