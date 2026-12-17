import AppKit

enum CasperBranding {
    static let appName = "Casper"
    static let githubURL = URL(string: "https://github.com/ulfschulze/casper")
    static let staleGhosttyAppPrefix = "/Applications/Ghostty.app"

    @MainActor
    static var appIconImage: NSImage {
        NSApp?.applicationIconImage ?? NSImage(named: "AppIconImage") ?? NSImage()
    }

    /// Rebrand menu titles loaded from MainMenu.xib at launch without modifying the XIB.
    static func rebrandMenu(_ menu: NSMenu) {
        if menu.title.contains("Ghostty") {
            menu.title = menu.title.replacingOccurrences(of: "Ghostty", with: appName)
        }
        for item in menu.items {
            if item.title.contains("Ghostty") {
                item.title = item.title.replacingOccurrences(of: "Ghostty", with: appName)
            }
            if let submenu = item.submenu {
                rebrandMenu(submenu)
            }
        }
    }

    static func rebrandTitle(_ title: String) -> String {
        switch title {
        case "Ghostty", "👻 Ghostty":
            appName
        default:
            title
        }
    }

    /// Removes colon-separated segments pointing inside `/Applications/Ghostty.app`.
    static func scrubStaleGhosttyPaths(from value: String) -> String? {
        let filtered = value
            .split(separator: ":", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix(staleGhosttyAppPrefix) }
        guard filtered.contains(where: { !$0.isEmpty }) else { return nil }
        return filtered.joined(separator: ":")
    }

    /// Pins Casper's bundled resources and scrubs stale stock-Ghostty paths before `ghostty_init`.
    static func sanitizeInheritedEnvironment(bundleResourceURL: URL? = Bundle.main.resourceURL) {
        if let bundledResources = bundleResourceURL?.appendingPathComponent("ghostty").path,
           FileManager.default.fileExists(atPath: bundledResources) {
            setenv("GHOSTTY_RESOURCES_DIR", bundledResources, 1)
        }
        unsetStaleGhosttyVars(["TERMINFO", "GHOSTTY_BIN_DIR"])
        scrubStaleGhosttyPathVars(["PATH", "MANPATH", "XDG_DATA_DIRS"])
    }

    private static func unsetStaleGhosttyVars(_ keys: [String]) {
        for key in keys {
            if let raw = getenv(key), String(cString: raw).hasPrefix(staleGhosttyAppPrefix) {
                unsetenv(key)
            }
        }
    }

    private static func scrubStaleGhosttyPathVars(_ keys: [String]) {
        for key in keys {
            guard let raw = getenv(key) else { continue }
            let original = String(cString: raw)
            guard original.contains(staleGhosttyAppPrefix) else { continue }
            if let scrubbed = scrubStaleGhosttyPaths(from: original) {
                setenv(key, scrubbed, 1)
            } else if key != "PATH" {
                unsetenv(key)
            }
        }
    }
}
