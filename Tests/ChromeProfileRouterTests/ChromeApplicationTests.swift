import Foundation
import Testing
@testable import ChromeProfileRouter

@MainActor
struct ChromeApplicationTests {
    private let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")

    @Test func appsNotSignedByGoogleAreRejected() {
        #expect(!ChromeApplication.isSigned(textEdit))
        #expect(!ChromeApplication.isSigned(FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("app")))
    }

    @Test func matchingSignatureIsAccepted() {
        // Proves the check accepts a valid signature, without requiring Chrome on the test Mac.
        #expect(ChromeApplication.isSigned(textEdit, requirement: #"anchor apple and identifier "com.apple.TextEdit""#))
        #expect(!ChromeApplication.isSigned(textEdit, requirement: #"anchor apple and identifier "com.apple.Safari""#))
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: "/Applications/Google Chrome.app")))
    func installedChromeIsAccepted() {
        #expect(ChromeApplication.isSigned(URL(fileURLWithPath: "/Applications/Google Chrome.app")))
    }
}
