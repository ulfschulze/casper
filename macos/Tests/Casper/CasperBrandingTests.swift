import AppKit
import Testing
@testable import Ghostty

@Suite
struct CasperBrandingTests {
    @Test
    @MainActor
    func rebrandsMainMenuHierarchyWithoutTouchingUnrelatedItems() {
        let mainMenu = NSMenu(title: "Main Menu")

        let appItem = NSMenuItem(title: "Ghostty", action: nil, keyEquivalent: "")
        let appSubmenu = NSMenu(title: "Ghostty")
        appSubmenu.addItem(NSMenuItem(title: "About Ghostty", action: nil, keyEquivalent: ""))
        appSubmenu.addItem(NSMenuItem(title: "Make Ghostty the Default Terminal", action: nil, keyEquivalent: ""))
        appSubmenu.addItem(NSMenuItem(title: "Hide Ghostty", action: nil, keyEquivalent: "h"))
        appSubmenu.addItem(NSMenuItem(title: "Quit Ghostty", action: nil, keyEquivalent: "q"))
        appItem.submenu = appSubmenu
        mainMenu.addItem(appItem)

        let viewItem = NSMenuItem(title: "View", action: nil, keyEquivalent: "")
        let viewSubmenu = NSMenu(title: "View")
        viewSubmenu.addItem(NSMenuItem(title: "Command Palette...", action: nil, keyEquivalent: "P"))
        viewItem.submenu = viewSubmenu
        mainMenu.addItem(viewItem)

        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        let helpSubmenu = NSMenu(title: "Help")
        helpSubmenu.addItem(NSMenuItem(title: "Ghostty Help", action: nil, keyEquivalent: "?"))
        helpItem.submenu = helpSubmenu
        mainMenu.addItem(helpItem)

        CasperBranding.rebrandMenu(mainMenu)

        #expect(appItem.title == "Casper")
        #expect(appSubmenu.title == "Casper")
        #expect(appSubmenu.items.map(\.title) == [
            "About Casper",
            "Make Casper the Default Terminal",
            "Hide Casper",
            "Quit Casper",
        ])
        #expect(viewSubmenu.items.map(\.title) == ["Command Palette..."])
        #expect(helpSubmenu.items.map(\.title) == ["Casper Help"])
    }

    @Test
    func rebrandsOnlyDefaultNibWindowTitles() {
        #expect(CasperBranding.rebrandTitle("👻 Ghostty") == "Casper")
        #expect(CasperBranding.rebrandTitle("Ghostty") == "Casper")
        #expect(CasperBranding.rebrandTitle("~/repos/ghostty") == "~/repos/ghostty")
    }

    @Test
    func scrubsStaleStockGhosttyPathsWithoutTouchingCasperOrUserEntries() {
        #expect(
            CasperBranding.scrubStaleGhosttyPaths(
                from: "/opt/homebrew/bin:/Applications/Ghostty.app/Contents/MacOS:/Applications/Casper.app/Contents/MacOS"
            ) == "/opt/homebrew/bin:/Applications/Casper.app/Contents/MacOS"
        )
        #expect(
            CasperBranding.scrubStaleGhosttyPaths(
                from: ":/Applications/Ghostty.app/Contents/Resources/man"
            ) == nil
        )
        #expect(
            CasperBranding.scrubStaleGhosttyPaths(
                from: ":/opt/homebrew/share/man:/Applications/Ghostty.app/Contents/Resources/man"
            ) == ":/opt/homebrew/share/man"
        )
    }

    @Test
    func normalizesCommandPaletteEntriesForCasper() {
        let update = Ghostty.Command(
            title: "Check for Updates",
            description: "Check for updates to the application.",
            action: "check_for_updates",
            actionKey: "check_for_updates"
        )
        #expect(update.casperNormalized(updatesDisabled: true) == nil)
        #expect(update.casperNormalized(updatesDisabled: false)?.actionKey == "check_for_updates")

        let mascot = Ghostty.Command(
            title: "Ghostty",
            description: "Put a little Ghostty in your terminal.",
            action: "text:👻",
            actionKey: "text"
        )
        let normalized = mascot.casperNormalized(updatesDisabled: true)
        #expect(normalized?.title == "Casper")
        #expect(normalized?.description == "Put a little Casper in your terminal.")
        #expect(normalized?.action == "text:👻")
    }
}
