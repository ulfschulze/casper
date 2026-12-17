import Foundation

enum CasperActionURL: Equatable, Sendable {
    static let runScheme = "ghostty-run"
    static let copyScheme = "ghostty-copy"

    case runCommand(command: String, workingDirectory: String?)
    case copyText(String)

    enum ParseError: Equatable, Error {
        case invalidURL
        case missingPayload
        case invalidBase64
        case invalidUTF8
        case emptyPayload
        case unsafeCharacters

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

        var isActionScheme: Bool {
            guard let colon = value.firstIndex(of: ":") else { return false }
            let scheme = value[..<colon].lowercased()
            return scheme == CasperActionURL.runScheme || scheme == CasperActionURL.copyScheme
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
            let components = URLComponents(string: input.value),
            let scheme = components.scheme?.lowercased()
        else {
            return .failure(.invalidURL)
        }

        let items = components.queryItems ?? []

        switch scheme {
        case runScheme:
            return parseRun(items: items)
        case copyScheme:
            return parseCopy(items: items)
        default:
            return nil
        }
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
            let singleLine = command.collapsedToSingleLine()
            if let cwd, !cwd.isEmpty {
                return "Run in new window (\(cwd)): \(singleLine)"
            }
            return "Run in new window: \(singleLine)"
        case .copyText(let text):
            return "Copy: \(text.collapsedToSingleLine())"
        }
    }

    private static func parseRun(items: [URLQueryItem]) -> Result<CasperActionURL, ParseError> {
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
        guard !normalized.containsDisallowedCommandControl() else {
            return .failure(.unsafeCharacters)
        }

        let workingDirectory: String?
        if hasField(.workingDirectory, in: items) {
            switch decodeField(.workingDirectory, from: items) {
            case .success(let value):
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    workingDirectory = nil
                } else if UntrustedURL.containsUnsafeCharacters(trimmed) {
                    return .failure(.unsafeCharacters)
                } else {
                    workingDirectory = trimmed
                }
            case .failure(let error):
                return .failure(error)
            }
        } else {
            workingDirectory = nil
        }

        return .success(.runCommand(command: normalized, workingDirectory: workingDirectory))
    }

    private static func parseCopy(items: [URLQueryItem]) -> Result<CasperActionURL, ParseError> {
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
        guard !rawText.unicodeScalars.contains(where: { $0.value == 0 }) else {
            return .failure(.unsafeCharacters)
        }

        return .success(.copyText(rawText))
    }

    private static func hasField(_ field: PayloadField, in items: [URLQueryItem]) -> Bool {
        items.contains { $0.name == field.plainKey || $0.name == field.base64Key }
    }

    private static func decodeField(
        _ field: PayloadField,
        from items: [URLQueryItem]
    ) -> Result<String, ParseError> {
        if let encoded = items.first(where: { $0.name == field.base64Key })?.value {
            guard !encoded.isEmpty else { return .failure(.emptyPayload) }
            return encoded.decodedBase64UTF8()
        }
        if let plain = items.first(where: { $0.name == field.plainKey })?.value {
            guard !plain.isEmpty else { return .failure(.emptyPayload) }
            return .success(plain)
        }
        return .failure(.missingPayload)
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

    /// Disallow ESC and control/bidi chars so payloads cannot break out of bracketed paste.
    func containsDisallowedCommandControl() -> Bool {
        unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x09, 0x0A:
                return false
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

    func collapsedToSingleLine() -> String {
        replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    func trimmingTrailingNewlines() -> String {
        var result = self
        while result.last == "\n" || result.last == "\r" {
            result.removeLast()
        }
        return result
    }
}
