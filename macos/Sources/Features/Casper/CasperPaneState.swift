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
        case .error: 2
        case .needsInput: 3
        }
    }
}

struct CasperPaneHeaderState: Equatable, Sendable {
    let title: String
    let subtitle: String?
    let isFocused: Bool
    let attention: CasperAttentionKind?
    let pendingDecisionCount: Int
    let primaryDecisionTitle: String?

    init(
        title: String,
        subtitle: String? = nil,
        isFocused: Bool,
        attention: CasperAttentionKind?,
        pendingDecisionCount: Int = 0,
        primaryDecisionTitle: String? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.isFocused = isFocused
        self.attention = attention
        self.pendingDecisionCount = max(0, pendingDecisionCount)
        self.primaryDecisionTitle = primaryDecisionTitle
    }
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

    static func abbreviatedPath(_ path: String, homeDirectory: String = NSHomeDirectory()) -> String {
        let normalizedHome = homeDirectory.trimmingTrailingSlashes()
        let normalizedPath = path.trimmingTrailingSlashes()
        guard !normalizedPath.isEmpty else { return "/" }
        guard !normalizedHome.isEmpty else { return normalizedPath }
        if normalizedPath == normalizedHome {
            return "~"
        }
        let homePrefix = normalizedHome == "/" ? "/" : normalizedHome + "/"
        if normalizedPath.hasPrefix(homePrefix) {
            return "~/" + normalizedPath.dropFirst(homePrefix.count)
        }
        return normalizedPath
    }

    static func resolveSubtitle(
        title: String,
        pwd: String?,
        homeDirectory: String = NSHomeDirectory()
    ) -> String? {
        guard let cleanPwd = trimmedNonEmpty(pwd) else { return nil }
        let abbreviated = abbreviatedPath(cleanPwd, homeDirectory: homeDirectory)
        return abbreviated == title ? nil : abbreviated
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

    private static let negatedErrorPattern = try! NSRegularExpression(
        pattern: #"\b(?:0|zero|no|without)\s+(?:errors?|failures?|failed|crashes?|exceptions?)\b|\berror[- ]free\b|\b(?:fixed|resolved|prevented)\s+(?:(?:a|an|the)\s+)?(?:errors?|failures?|crash(?:es)?|exceptions?)\b"#,
        options: .caseInsensitive
    )

    private static let inputPhrases = [
        "needs input", "need input", "your input", "waiting for", "action required",
    ]
    private static let inputWords: Set<String> = [
        "approval", "approve", "confirm", "confirmation", "permission",
        "question", "waiting", "prompt", "blocked", "decision",
    ]
    private static let errorWords: Set<String> = [
        "error", "errors", "failed", "failure", "failures",
        "crash", "crashed", "denied", "abort", "aborted", "exception", "fatal", "panic", "panicked",
    ]
    private static let doneWords: Set<String> = [
        "done", "finished", "succeeded", "success", "complete", "completed", "passed", "pass", "ready",
    ]

    static func classifyNotification(title: String, body: String) -> CasperAttentionKind {
        let lowered = "\(title) \(body)".lowercased()
        let fullRange = NSRange(lowered.startIndex..., in: lowered)
        let hadNegatedError = negatedErrorPattern.firstMatch(in: lowered, range: fullRange) != nil
        let sanitized = negatedErrorPattern.stringByReplacingMatches(
            in: lowered,
            range: fullRange,
            withTemplate: " "
        )
        let tokens = wordTokens(in: sanitized)

        if inputPhrases.contains(where: sanitized.contains) || !tokens.isDisjoint(with: inputWords) {
            return .needsInput
        }
        if !tokens.isDisjoint(with: errorWords) {
            return .error
        }
        if !tokens.isDisjoint(with: doneWords) || hadNegatedError {
            return .done
        }
        return .needsInput
    }

    static func classifyCommandFinished(exitCode: Int, durationSeconds: Double) -> CasperAttentionKind? {
        guard durationSeconds >= minimumCommandDurationSeconds else { return nil }
        return exitCode > 0 ? .error : .done
    }

    static func resolvedCommandFinished(
        current: CasperAttentionKind?,
        exitCode: Int,
        durationSeconds: Double
    ) -> CasperAttentionKind? {
        if let incoming = classifyCommandFinished(
            exitCode: exitCode,
            durationSeconds: durationSeconds
        ) {
            if current == .error && exitCode == 0 {
                return .done
            }
            return merged(current: current, incoming: incoming)
        }
        if current == .error && exitCode == 0 {
            return nil
        }
        return current
    }

    static func merged(current: CasperAttentionKind?, incoming: CasperAttentionKind) -> CasperAttentionKind {
        guard let current else { return incoming }
        return incoming.priority >= current.priority ? incoming : current
    }

    private static func wordTokens(in text: String) -> Set<String> {
        var result: Set<String> = []
        var current = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                result.insert(current)
                current.removeAll(keepingCapacity: true)
            }
        }
        if !current.isEmpty {
            result.insert(current)
        }
        return result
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
