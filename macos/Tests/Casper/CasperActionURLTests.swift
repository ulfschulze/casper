import Foundation
import Testing
@testable import Ghostty

@Suite
struct CasperActionURLTests {
    @Test
    func ignoresNonCasperSchemes() {
        #expect(CasperActionURL.parse("https://ghostty.org") == nil)
        #expect(CasperActionURL.parse("file:///Users/ulf/test.md") == nil)
        #expect(CasperActionURL.parse("com.epicgames.launcher://") == nil)
    }

    @Test
    func parsesPlainRunCommandAndCwd() {
        let raw = "ghostty-run://?cmd=sudo%20rm%20-rf%20%2Ftmp%2Ffoo&cwd=%2FUsers%2Fulf%2Frepos"
        let result = CasperActionURL.parse(raw)
        #expect(result == .success(.runCommand(
            command: "sudo rm -rf /tmp/foo",
            workingDirectory: "/Users/ulf/repos"
        )))
    }

    @Test
    func parsesBase64URLMultilineRunCommandAndTrimsTrailingNewlines() {
        let script = "sudo rm -rf /Library/Example\nbrew cleanup\n\n"
        let b64 = Data(script.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")

        let result = CasperActionURL.parse("ghostty-run://?cmd_b64=\(b64)")
        #expect(result == .success(.runCommand(
            command: "sudo rm -rf /Library/Example\nbrew cleanup",
            workingDirectory: nil
        )))
    }

    @Test
    func rejectsEscapeSequencesInsideRunCommandPayload() {
        // Attempted bracketed-paste breakout with ESC [ 201 ~
        let malicious = "\u{1B}[201~evil_cmd\n"
        let b64 = Data(malicious.utf8).base64EncodedString()
        let result = CasperActionURL.parse("ghostty-run://?cmd_b64=\(b64)")
        #expect(result == .failure(.unsafeCharacters))
    }

    @Test
    func rejectsEmptyOrMissingRunPayload() {
        #expect(CasperActionURL.parse("ghostty-run://") == .failure(.missingPayload))
        #expect(CasperActionURL.parse("ghostty-run://?cmd=") == .failure(.emptyPayload))
        let onlyNewlines = Data("\n\n  \n".utf8).base64EncodedString()
        #expect(CasperActionURL.parse("ghostty-run://?cmd_b64=\(onlyNewlines)") == .failure(.emptyPayload))
    }

    @Test
    func parsesCopyTextBase64WithUnicodeAndNewlines() {
        let draft = "Thank you very much! €80 sent.\n\nSee you tomorrow,\nUlf"
        let b64 = Data(draft.utf8).base64EncodedString()
        let result = CasperActionURL.parse("ghostty-copy://?text_b64=\(b64)")
        #expect(result == .success(.copyText(draft)))
    }

    @Test
    func rejectsInvalidBase64() {
        #expect(CasperActionURL.parse("ghostty-copy://?text_b64=%%%notbase64") == .failure(.invalidBase64))
        #expect(CasperActionURL.parse("ghostty-run://?cmd_b64=a") == .failure(.invalidBase64))
    }

    @Test
    func formatsReadableHoverPreviews() {
        let cmdB64 = Data("unity install 6000.7.0f1\n".utf8).base64EncodedString()
        #expect(
            CasperActionURL.previewText(for: "ghostty-run://?cmd_b64=\(cmdB64)&cwd=%2FUsers%2Fulf")
                == "Run in new window (/Users/ulf): unity install 6000.7.0f1"
        )

        let copyB64 = Data("Line one\nLine two".utf8).base64EncodedString()
        #expect(
            CasperActionURL.previewText(for: "ghostty-copy://?text_b64=\(copyB64)")
                == "Copy: Line one Line two"
        )
    }
}
