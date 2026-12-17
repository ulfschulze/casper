import AppKit

enum CasperBranding {
    static let appName = "Casper"
    static let githubURL = URL(string: "https://github.com/ulfschulze/casper")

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
}
