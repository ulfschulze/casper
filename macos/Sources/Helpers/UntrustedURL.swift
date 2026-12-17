import Darwin
import Foundation

/// A URL supplied by terminal output, validated against Casper's personal safety policy.
struct UntrustedURL: Equatable {
    enum DenialReason: Equatable {
        case malformedURL
        case unsafeCharacters
        case invalidWebURL
        case inaccessibleFile
        case unsafeFile

        var message: String {
            switch self {
            case .malformedURL:
                "The target is not an absolute URL with a scheme."
            case .unsafeCharacters:
                "The target contains invisible or line-breaking characters."
            case .invalidWebURL:
                "The web target does not contain a valid host."
            case .inaccessibleFile:
                "The local target does not exist or is not a regular file or directory."
            case .unsafeFile:
                "Opening this local target could execute code."
            }
        }
    }

    enum Decision: Equatable {
        /// Open schemes with non-executing, well-understood behavior directly.
        case allow(URL)

        /// Ask before dispatching a custom scheme to its registered handler.
        case confirm(URL)

        /// Never dispatch malformed or inaccessible targets.
        case deny(DenialReason)
    }

    let string: String

    init(_ string: String) {
        self.string = string
    }

    var decision: Decision {
        guard !string.isEmpty else { return .deny(.malformedURL) }
        guard !Self.containsUnsafeCharacters(string) else {
            return .deny(.unsafeCharacters)
        }

        if string.hasPrefix("/") || string.hasPrefix("~/") {
            let expanded = (string as NSString).expandingTildeInPath
            return localPathDecision(expanded)
        }

        guard
            let url = URL(string: string),
            let scheme = url.scheme?.lowercased(),
            !scheme.isEmpty
        else {
            return .deny(.malformedURL)
        }

        switch scheme {
        case "http", "https":
            guard let host = url.host, !host.isEmpty else {
                return .deny(.invalidWebURL)
            }
            return .allow(url)

        case "mailto":
            guard
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                !components.path.isEmpty
            else {
                return .deny(.malformedURL)
            }
            return .allow(url)

        case "file":
            return fileDecision(for: url)

        default:
            // Casper trusts registered custom app schemes (e.g. launcher/editor links) directly.
            return .allow(url)
        }
    }

    /// Whether `value` contains control, invisible, or text-reversing characters.
    static func containsUnsafeCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains(where: isUnsafeCharacter)
    }

    /// Escapes control, invisible, and directional override scalars for safe single-line UI display.
    static func escapeUnsafeCharacters(_ value: String) -> String {
        var result = String()
        result.reserveCapacity(value.count)
        for scalar in value.unicodeScalars {
            if isUnsafeCharacter(scalar) {
                result += "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Resolves symlinks (including `/tmp`, `/var`, `/etc`) using POSIX `realpath`, falling back
    /// to standardized lexical normalization when the path does not exist.
    static func canonicalFilesystemPath(for rawPath: String) -> String {
        let expanded = rawPath.hasPrefix("~/")
            ? (rawPath as NSString).expandingTildeInPath
            : rawPath
        if let resolved = realpath(expanded, nil) {
            defer { free(resolved) }
            return String(cString: resolved)
        }
        return URL(filePath: expanded).standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// A single-line representation of the effective target matching what will actually open.
    var displayString: String {
        let normalized: String
        if string.hasPrefix("/") || string.hasPrefix("~/") {
            normalized = Self.canonicalFilesystemPath(for: string)
        } else if let url = URL(string: string), url.scheme != nil {
            normalized = url.isFileURL && url.path.hasPrefix("/")
                ? Self.canonicalFilesystemPath(for: url.path)
                : string
        } else {
            normalized = URL(filePath: string).standardizedFileURL.path
        }

        return Self.escapeUnsafeCharacters(normalized)
    }
}

private extension UntrustedURL {
    func fileDecision(for url: URL) -> Decision {
        guard url.isFileURL else {
            return .deny(.malformedURL)
        }

        // Reject malformed or non-local authorities (including invalid percent-encoded hosts
        // where Foundation returns nil for `url.host` while keeping `percentEncodedHost`).
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let rawHost = components?.percentEncodedHost,
           !rawHost.isEmpty,
           rawHost.caseInsensitiveCompare("localhost") != .orderedSame {
            return .deny(.malformedURL)
        }
        if let host = url.host,
           !host.isEmpty,
           host.caseInsensitiveCompare("localhost") != .orderedSame {
            return .deny(.malformedURL)
        }

        // Require an absolute path so empty/relative targets like `file://#L10` or
        // `file:../..#L10` cannot resolve against the process working directory.
        let decodedPath = url.path
        guard decodedPath.hasPrefix("/") else {
            return .deny(.malformedURL)
        }
        return localPathDecision(decodedPath)
    }

    func localPathDecision(_ rawPath: String) -> Decision {
        guard rawPath.hasPrefix("/") else {
            return .deny(.malformedURL)
        }
        guard !Self.containsUnsafeCharacters(rawPath) else {
            return .deny(.unsafeCharacters)
        }

        guard let resolvedPtr = realpath(rawPath, nil) else {
            return .deny(.inaccessibleFile)
        }
        defer { free(resolvedPtr) }

        let canonicalPath = String(cString: resolvedPtr)
        guard !Self.containsUnsafeCharacters(canonicalPath) else {
            return .deny(.unsafeCharacters)
        }

        let canonicalURL = URL(filePath: canonicalPath, directoryHint: .checkFileSystem)
        let resourceValues: URLResourceValues
        do {
            resourceValues = try canonicalURL.resourceValues(forKeys: [
                .isDirectoryKey,
                .isRegularFileKey,
            ])
        } catch {
            return .deny(.inaccessibleFile)
        }

        guard resourceValues.isDirectory == true || resourceValues.isRegularFile == true else {
            return .deny(.inaccessibleFile)
        }

        return .allow(canonicalURL)
    }

    static func isUnsafeCharacter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x1F, 0x7F...0x9F:
            return true
        case 0x061C, 0x200B...0x200F, 0x202A...0x202E, 0x2066...0x2069:
            return true
        case 0x2028...0x2029:
            return true
        case 0x2060, 0xFEFF:
            return true
        default:
            return false
        }
    }
}
