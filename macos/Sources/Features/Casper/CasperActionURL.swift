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

    static func isActionScheme(_ raw: String) -> Bool {
        guard let colon = raw.firstIndex(of: ":") else { return false }
        let scheme = raw[..<colon].lowercased()
        return scheme == runScheme || scheme == copyScheme
    }

    /// Returns `nil` when `raw` does not use a Casper action scheme.
    static func parse(_ raw: String) -> Result<CasperActionURL, ParseError>? {
        guard isActionScheme(raw) else { return nil }
        guard !UntrustedURL.containsUnsafeCharacters(raw) else {
            return .failure(.unsafeCharacters)
        }
        guard
            let components = URLComponents(string: raw),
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
        case .success(.runCommand(let command, let cwd)):
            let singleLine = singleLineSummary(command)
            if let cwd, !cwd.isEmpty {
                return "Run in new window (\(cwd)): \(singleLine)"
            }
            return "Run in new window: \(singleLine)"
        case .success(.copyText(let text)):
            return "Copy: \(singleLineSummary(text))"
        case .failure(let error):
            return error.message
        }
    }

    private static func parseRun(items: [URLQueryItem]) -> Result<CasperActionURL, ParseError> {
        let rawCommand: String
        switch decodeParameter(plainKey: "cmd", base64Key: "cmd_b64", from: items) {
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
        guard !containsDisallowedCommandControl(normalized) else {
            return .failure(.unsafeCharacters)
        }

        let workingDirectory: String?
        if hasParameter(plainKey: "cwd", base64Key: "cwd_b64", in: items) {
            switch decodeParameter(plainKey: "cwd", base64Key: "cwd_b64", from: items) {
            case .success(let value):
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    workingDirectory = nil
                    break
                }
                guard !UntrustedURL.containsUnsafeCharacters(trimmed) else {
                    return .failure(.unsafeCharacters)
                }
                workingDirectory = trimmed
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
        switch decodeParameter(plainKey: "text", base64Key: "text_b64", from: items) {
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

    private static func hasParameter(plainKey: String, base64Key: String, in items: [URLQueryItem]) -> Bool {
        items.contains { $0.name == plainKey || $0.name == base64Key }
    }

    private static func decodeParameter(
        plainKey: String,
        base64Key: String,
        from items: [URLQueryItem]
    ) -> Result<String, ParseError> {
        if let encoded = items.first(where: { $0.name == base64Key })?.value {
            guard !encoded.isEmpty else { return .failure(.emptyPayload) }
            return decodeBase64UTF8(encoded)
        }
        if let plain = items.first(where: { $0.name == plainKey })?.value {
            guard !plain.isEmpty else { return .failure(.emptyPayload) }
            return .success(plain)
        }
        return .failure(.missingPayload)
    }

    private static func decodeBase64UTF8(_ value: String) -> Result<String, ParseError> {
        // Accept both standard base64 and URL-safe base64 without mandatory padding.
        var standard = value
            .replacingOccurrences(of: "-", with: "+")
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
    private static func containsDisallowedCommandControl(_ value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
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

    private static func singleLineSummary(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}

private extension String {
    func trimmingTrailingNewlines() -> String {
        var result = self
        while result.last == "\n" || result.last == "\r" {
            result.removeLast()
        }
        return result
    }
}
