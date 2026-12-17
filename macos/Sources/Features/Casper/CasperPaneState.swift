import Foundation

enum CasperAttentionKind: Equatable, Sendable {
    case needsInput
    case done
    case error

    var label: String {
        switch self {
        case .needsInput: "Needs input"
        case .done: "Done"
        case .error: "Error"
        }
    }

    var symbolName: String {
        switch self {
        case .needsInput: "circle.fill"
        case .done: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    /// Higher priority states are not silently downgraded by lower ones while unfocused.
    var priority: Int {
        switch self {
        case .done: 1
        case .needsInput: 2
        case .error: 3
        }
    }
}

struct CasperPaneHeaderState: Equatable, Sendable {
    let title: String
    let isFocused: Bool
    let attention: CasperAttentionKind?
}

enum CasperPaneTitle {
    static func resolve(
        titleOverride: String?,
        pwd: String?,
        terminalTitle: String?,
        homeDirectory: String = NSHomeDirectory()
    ) -> String {
        if let override = trimmedNonEmpty(titleOverride) {
            return override
        }
        if let cleanPwd = trimmedNonEmpty(pwd) {
            return shortDirectoryName(cleanPwd, homeDirectory: homeDirectory)
        }
        if let termTitle = trimmedNonEmpty(terminalTitle), termTitle != "👻" {
            return termTitle
        }
        return "Casper"
    }

    static func shortDirectoryName(_ path: String, homeDirectory: String) -> String {
        let normalizedHome = homeDirectory.trimmingTrailingSlashes()
        let normalizedPath = path.trimmingTrailingSlashes()
        if normalizedPath.isEmpty {
            return "/"
        }
        if !normalizedHome.isEmpty && normalizedPath == normalizedHome {
            return "~"
        }
        let last = URL(filePath: normalizedPath).lastPathComponent
        return last.isEmpty ? normalizedPath : last
    }

    private static func trimmedNonEmpty(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }
}

enum CasperAttentionClassifier {
    static let minimumCommandDurationSeconds: Double = 3.0

    private static let errorTerms = [
        "error", "failed", "failure", "crash", "crashed", "denied", "abort", "exception", "fatal",
    ]
    private static let inputTerms = [
        "input", "approv", "confirm", "permission", "question", "waiting", "prompt", "blocked", "decision",
    ]
    private static let doneTerms = [
        "done", "finished", "succeeded", "complete", "completed", "passed", "ready",
    ]

    static func classifyNotification(title: String, body: String) -> CasperAttentionKind {
        let combined = "\(title) \(body)".lowercased()
        if errorTerms.contains(where: combined.contains) {
            return .error
        }
        if inputTerms.contains(where: combined.contains) {
            return .needsInput
        }
        if doneTerms.contains(where: combined.contains) {
            return .done
        }
        return .needsInput
    }

    static func classifyCommandFinished(exitCode: Int, durationSeconds: Double) -> CasperAttentionKind? {
        guard durationSeconds >= minimumCommandDurationSeconds else { return nil }
        return exitCode > 0 ? .error : .done
    }

    static func merged(current: CasperAttentionKind?, incoming: CasperAttentionKind) -> CasperAttentionKind {
        guard let current else { return incoming }
        return incoming.priority >= current.priority ? incoming : current
    }
}

private extension String {
    func trimmingTrailingSlashes() -> String {
        var result = self
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }
}
