import Foundation

enum CasperActionURL: Equatable, Sendable {
    static let runScheme = "casper-run"
    static let copyScheme = "casper-copy"
    static let runSchemes: Set<String> = [runScheme, "ghostty-run"]
    static let copySchemes: Set<String> = [copyScheme, "ghostty-copy"]

    case runCommand(command: String, workingDirectory: String?)
    case copyText(String)

    enum ParseError: Equatable, Error {
        case invalidURL
        case missingPayload
        case invalidBase64
        case invalidUTF8
        case emptyPayload
        case unsafeCharacters
        case invalidWorkingDirectory
        case unexpectedParameters

        var message: String {
            switch self {
            case .invalidURL:
                "The Casper action URL is malformed."
            case .missingPayload:
                "The Casper action URL is missing its payload parameter."
            case .invalidBase64:
                "The Casper action payload is not valid base64."
            case .invalidUTF8:
                "The Casper action payload is not valid UTF-8 text."
            case .emptyPayload:
                "The Casper action payload is empty."
            case .unsafeCharacters:
                "The Casper action payload contains disallowed control characters."
            case .invalidWorkingDirectory:
                "The requested working directory must be an absolute or ~/ path."
            case .unexpectedParameters:
                "The Casper action URL contains unexpected parameters or fragments (URL-encode & and # or use *_b64)."
            }
        }
    }

    private enum PayloadField {
        case command
        case workingDirectory
        case copyText

        var plainKey: String {
            switch self {
            case .command: "cmd"
            case .workingDirectory: "cwd"
            case .copyText: "text"
            }
        }

        var base64Key: String {
            switch self {
            case .command: "cmd_b64"
            case .workingDirectory: "cwd_b64"
            case .copyText: "text_b64"
            }
        }
    }

    private struct RawInput {
        let value: String

        /// Match schemes on Unicode scalars so combining marks after `:` cannot bypass detection.
        var isActionScheme: Bool {
            let scalars = value.unicodeScalars
            guard let colon = scalars.firstIndex(of: ":") else { return false }
            let scheme = String(scalars[..<colon]).lowercased()
            return CasperActionURL.runSchemes.contains(scheme)
                || CasperActionURL.copySchemes.contains(scheme)
        }

        var hasDoubleSlashAfterScheme: Bool {
            let scalars = value.unicodeScalars
            guard let colon = scalars.firstIndex(of: ":") else { return false }
            return String(scalars[colon...]).hasPrefix("://")
        }
    }

    /// Returns `nil` when `raw` does not use a Casper action scheme.
    static func parse(_ raw: String) -> Result<CasperActionURL, ParseError>? {
        let input = RawInput(value: raw)
        guard input.isActionScheme else { return nil }
        guard !UntrustedURL.containsUnsafeCharacters(input.value) else {
            return .failure(.unsafeCharacters)
        }
        guard
            let components = Self.strictURLComponents(from: input.value),
            let scheme = components.scheme?.lowercased(),
            input.hasDoubleSlashAfterScheme,
            (components.percentEncodedHost ?? "").isEmpty,
            components.percentEncodedPath.isEmpty,
            components.user == nil,
            components.password == nil,
            components.port == nil
        else {
            return .failure(.invalidURL)
        }
        guard components.percentEncodedFragment == nil else {
            return .failure(.unexpectedParameters)
        }

        let items = components.queryItems ?? []

        if runSchemes.contains(scheme) {
            return parseRun(items: items)
        }
        if copySchemes.contains(scheme) {
            return parseCopy(items: items)
        }
        return nil
    }

    static func previewText(for raw: String) -> String? {
        guard let result = parse(raw) else { return nil }
        switch result {
        case .success(let action):
            return action.hoverPreview
        case .failure(let error):
            return error.message
        }
    }

    var hoverPreview: String {
        switch self {
        case .runCommand(let command, let cwd):
            let visible = command.visibleSingleLinePreview()
            let label = command.contains("\n") ? "Run multiline in new window" : "Run in new window"
            if let cwd, !cwd.isEmpty {
                return "\(label) (\(UntrustedURL.escapeUnsafeCharacters(cwd))): \(visible)"
            }
            return "\(label): \(visible)"
        case .copyText(let text):
            return "Copy: \(text.visibleSingleLinePreview())"
        }
    }

    var hoverDetail: String {
        switch self {
        case .runCommand(let command, let cwd):
            let visible = command.visibleSingleLinePreview()
            if let cwd, !cwd.isEmpty {
                return "\(UntrustedURL.escapeUnsafeCharacters(cwd)) · \(visible)"
            }
            return visible
        case .copyText(let text):
            return text.visibleSingleLinePreview()
        }
    }

    private static func parseRun(items: [URLQueryItem]) -> Result<CasperActionURL, ParseError> {
        let allowedKeys: Set<String> = ["cmd", "cmd_b64", "cwd", "cwd_b64"]
        guard items.allSatisfy({ allowedKeys.contains($0.name) }) else {
            return .failure(.unexpectedParameters)
        }

        let rawCommand: String
        switch decodeField(.command, from: items) {
        case .success(let value):
            rawCommand = value
        case .failure(let error):
            return .failure(error)
        }

        let normalized = rawCommand
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingTrailingNewlines()

        guard !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.emptyPayload)
        }
        guard !normalized.containsDisallowedActionControl(allowCarriageReturn: false) else {
            return .failure(.unsafeCharacters)
        }

        let workingDirectory: String?
        if hasField(.workingDirectory, in: items) {
            switch decodeWorkingDirectory(from: items) {
            case .success(let dir):
                workingDirectory = dir
            case .failure(let error):
                return .failure(error)
            }
        } else {
            workingDirectory = nil
        }

        return .success(.runCommand(command: normalized, workingDirectory: workingDirectory))
    }

    private static func decodeWorkingDirectory(from items: [URLQueryItem]) -> Result<String, ParseError> {
        switch decodeField(.workingDirectory, from: items) {
        case .success(let value):
            guard !UntrustedURL.containsUnsafeCharacters(value) else {
                return .failure(.unsafeCharacters)
            }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed == value else {
                return .failure(.invalidWorkingDirectory)
            }
            guard value.hasPrefix("/") || value.hasPrefix("~/") else {
                return .failure(.invalidWorkingDirectory)
            }
            return .success(value)
        case .failure(let error):
            return .failure(error)
        }
    }

    private static func parseCopy(items: [URLQueryItem]) -> Result<CasperActionURL, ParseError> {
        let allowedKeys: Set<String> = ["text", "text_b64"]
        guard items.allSatisfy({ allowedKeys.contains($0.name) }) else {
            return .failure(.unexpectedParameters)
        }

        let rawText: String
        switch decodeField(.copyText, from: items) {
        case .success(let value):
            rawText = value
        case .failure(let error):
            return .failure(error)
        }

        guard !rawText.isEmpty else {
            return .failure(.emptyPayload)
        }
        guard !rawText.containsDisallowedActionControl(allowCarriageReturn: true) else {
            return .failure(.unsafeCharacters)
        }

        return .success(.copyText(rawText))
    }

    private static func hasField(_ field: PayloadField, in items: [URLQueryItem]) -> Bool {
        items.contains { $0.name == field.plainKey || $0.name == field.base64Key }
    }

    private static func strictURLComponents(from raw: String) -> URLComponents? {
        if #available(macOS 14.0, *) {
            return URLComponents(string: raw, encodingInvalidCharacters: false)
        }
        return URLComponents(string: raw)
    }

    private static func decodeField(
        _ field: PayloadField,
        from items: [URLQueryItem]
    ) -> Result<String, ParseError> {
        let matches = items.filter { $0.name == field.plainKey || $0.name == field.base64Key }
        guard let item = matches.first else {
            return .failure(.missingPayload)
        }
        guard matches.count == 1 else {
            return .failure(.unexpectedParameters)
        }
        guard let value = item.value, !value.isEmpty else {
            return .failure(.emptyPayload)
        }
        return item.name == field.base64Key ? value.decodedBase64UTF8() : .success(value)
    }
}

private extension String {
    func decodedBase64UTF8() -> Result<String, CasperActionURL.ParseError> {
        // Accept both standard base64 and URL-safe base64 without mandatory padding.
        var standard = replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = standard.count % 4
        if remainder == 1 {
            return .failure(.invalidBase64)
        }
        if remainder > 0 {
            standard.append(String(repeating: "=", count: 4 - remainder))
        }
        guard let data = Data(base64Encoded: standard) else {
            return .failure(.invalidBase64)
        }
        guard let decoded = String(data: data, encoding: .utf8) else {
            return .failure(.invalidUTF8)
        }
        return .success(decoded)
    }

    /// Reject ESC, C0/C1 controls (except ordinary whitespace), and invisible/bidi overrides.
    func containsDisallowedActionControl(allowCarriageReturn: Bool) -> Bool {
        unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x09, 0x0A:
                return false
            case 0x0D:
                return !allowCarriageReturn
            case 0x00...0x1F, 0x7F...0x9F:
                return true
            case 0x061C, 0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069:
                return true
            case 0x2028...0x2029, 0x2060, 0xFEFF:
                return true
            default:
                return false
            }
        }
    }

    func visibleSingleLinePreview() -> String {
        let withVisibleBreaks = replacingOccurrences(of: "\r\n", with: " ⏎ ")
            .replacingOccurrences(of: "\n", with: " ⏎ ")
            .replacingOccurrences(of: "\r", with: " ⏎ ")
            .replacingOccurrences(of: "\t", with: " ⇥ ")
            .trimmingCharacters(in: .whitespaces)
        return UntrustedURL.escapeUnsafeCharacters(withVisibleBreaks)
    }

    func trimmingTrailingNewlines() -> String {
        var result = self
        while result.last == "\n" || result.last == "\r" {
            result.removeLast()
        }
        return result
    }
}
