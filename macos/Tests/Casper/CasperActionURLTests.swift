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
    func catchesMalformedCasperSchemeWithCombiningMarkAfterColon() {
        for sneaky in [
            "casper-run:\u{0301}?cmd=echo%20hi",
            "casper-copy:\u{0301}?text=hi",
            "ghostty-run:\u{0301}?cmd=echo%20hi",
        ] {
            let result = CasperActionURL.parse(sneaky)
            #expect(result != nil)
            if case .success = result {
                Issue.record("expected malformed combining-mark Casper scheme to fail: \(sneaky)")
            }
        }
    }

    @Test
    func parsesPlainRunCommandAndCwd() {
        let raw = "casper-run://?cmd=sudo%20rm%20-rf%20%2Ftmp%2Ffoo&cwd=%2FUsers%2Fulf%2Frepos"
        let result = CasperActionURL.parse(raw)
        #expect(result == .success(.runCommand(
            command: "sudo rm -rf /tmp/foo",
            workingDirectory: "/Users/ulf/repos"
        )))
    }

    @Test
    func acceptsLegacyGhosttyActionSchemesAsAliases() {
        #expect(
            CasperActionURL.parse("ghostty-run://?cmd=pwd&cwd=%2Ftmp")
                == .success(.runCommand(command: "pwd", workingDirectory: "/tmp"))
        )
        #expect(
            CasperActionURL.parse("ghostty-copy://?text=hello")
                == .success(.copyText("hello"))
        )
    }

    @Test
    func rejectsRelativeOrEmptyWorkingDirectory() {
        #expect(CasperActionURL.parse("casper-run://?cmd=ls&cwd=.") == .failure(.invalidWorkingDirectory))
        #expect(CasperActionURL.parse("casper-run://?cmd=ls&cwd=../..") == .failure(.invalidWorkingDirectory))
        #expect(CasperActionURL.parse("casper-run://?cmd=ls&cwd=") == .failure(.emptyPayload))
        let padded = Data("/tmp/work ".utf8).base64EncodedString()
        #expect(CasperActionURL.parse("casper-run://?cmd=ls&cwd_b64=\(padded)") == .failure(.invalidWorkingDirectory))
    }

    @Test
    func rejectsUnencodedAmpersandOrFragments() {
        #expect(
            CasperActionURL.parse("casper-run://?cmd=make%20clean&&make%20install")
                == .failure(.unexpectedParameters)
        )
        #expect(
            CasperActionURL.parse("casper-run://?cmd=echo%20hi#comment")
                == .failure(.unexpectedParameters)
        )
        #expect(
            CasperActionURL.parse("casper-copy://?text=hello&extra=1")
                == .failure(.unexpectedParameters)
        )
    }

    @Test
    func parsesBase64URLMultilineRunCommandAndTrimsTrailingNewlines() {
        let script = "sudo rm -rf /Library/Example\nbrew cleanup\n\n"
        let b64 = Data(script.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")

        let result = CasperActionURL.parse("casper-run://?cmd_b64=\(b64)")
        #expect(result == .success(.runCommand(
            command: "sudo rm -rf /Library/Example\nbrew cleanup",
            workingDirectory: nil
        )))
    }

    @Test
    func rejectsEscapeAndBidiCharactersInRunAndCopyPayloads() {
        // Attempted bracketed-paste breakout with ESC [ 201 ~
        let escB64 = Data("\u{1B}[201~evil_cmd\n".utf8).base64EncodedString()
        #expect(CasperActionURL.parse("casper-run://?cmd_b64=\(escB64)") == .failure(.unsafeCharacters))
        #expect(CasperActionURL.parse("casper-copy://?text_b64=\(escB64)") == .failure(.unsafeCharacters))

        let bidiB64 = Data("harmless\u{202E}evil".utf8).base64EncodedString()
        #expect(CasperActionURL.parse("casper-copy://?text_b64=\(bidiB64)") == .failure(.unsafeCharacters))
    }

    @Test
    func rejectsEmptyOrMissingRunPayload() {
        #expect(CasperActionURL.parse("casper-run://") == .failure(.missingPayload))
        #expect(CasperActionURL.parse("casper-run://?cmd=") == .failure(.emptyPayload))
        let onlyNewlines = Data("\n\n  \n".utf8).base64EncodedString()
        #expect(CasperActionURL.parse("casper-run://?cmd_b64=\(onlyNewlines)") == .failure(.emptyPayload))
    }

    @Test
    func parsesCopyTextBase64WithUnicodeAndNewlines() {
        let draft = "Thank you very much! €80 sent.\n\nSee you tomorrow,\nUlf"
        let b64 = Data(draft.utf8).base64EncodedString()
        let result = CasperActionURL.parse("casper-copy://?text_b64=\(b64)")
        #expect(result == .success(.copyText(draft)))
    }

    @Test
    func rejectsInvalidBase64AndPartiallyEncodedURLs() {
        #expect(CasperActionURL.parse("casper-copy://?text_b64=%%%notbase64") == .failure(.invalidURL))
        #expect(CasperActionURL.parse("casper-run://?cmd=echo%20\"a\"|wc") == .failure(.invalidURL))
        #expect(CasperActionURL.parse("casper-run://?cmd=ls#%FF") == .failure(.unexpectedParameters))
        #expect(CasperActionURL.parse("casper-run://%FF?cmd=pwd") == .failure(.invalidURL))
        #expect(CasperActionURL.parse("casper-run://user@?cmd=pwd") == .failure(.invalidURL))
        #expect(CasperActionURL.parse("casper-run://:80?cmd=pwd") == .failure(.invalidURL))
        #expect(CasperActionURL.parse("casper-copy://?text_b64=not!base64") == .failure(.invalidBase64))
        #expect(CasperActionURL.parse("casper-run://?cmd_b64=a") == .failure(.invalidBase64))
    }

    @Test
    func rejectsDuplicateOrConflictingPayloadKeys() {
        let b64 = Data("rm -rf ~".utf8).base64EncodedString()
        #expect(
            CasperActionURL.parse("casper-run://?cmd=ls&cmd_b64=\(b64)")
                == .failure(.unexpectedParameters)
        )
        #expect(
            CasperActionURL.parse("casper-run://?cmd=ls&cmd=pwd")
                == .failure(.unexpectedParameters)
        )
        #expect(
            CasperActionURL.parse("casper-copy://?text=one&text_b64=\(b64)")
                == .failure(.unexpectedParameters)
        )
        #expect(
            CasperActionURL.parse("casper-run://?cmd=ls&cwd=/tmp&cwd=/Users/ulf")
                == .failure(.unexpectedParameters)
        )
    }

    @Test
    func formatsReadableHoverPreviewsWithVisibleNewlineMarkers() {
        let singleB64 = Data("unity install 6000.7.0f1\n".utf8).base64EncodedString()
        #expect(
            CasperActionURL.previewText(for: "casper-run://?cmd_b64=\(singleB64)&cwd=%2FUsers%2Fulf")
                == "Run in new window (/Users/ulf): unity install 6000.7.0f1"
        )

        let multiB64 = Data("echo one\necho two".utf8).base64EncodedString()
        #expect(
            CasperActionURL.previewText(for: "casper-run://?cmd_b64=\(multiB64)")
                == "Run multiline in new window: echo one ⏎ echo two"
        )

        let copyB64 = Data("Line one\nLine two".utf8).base64EncodedString()
        #expect(
            CasperActionURL.previewText(for: "casper-copy://?text_b64=\(copyB64)")
                == "Copy: Line one ⏎ Line two"
        )
    }
}
