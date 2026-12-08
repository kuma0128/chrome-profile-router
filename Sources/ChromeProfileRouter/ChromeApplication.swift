import AppKit
import OSLog
import Security

/// Finds copies of Google Chrome whose code signature belongs to Google.
@MainActor
enum ChromeApplication {
    static let bundleIdentifier = "com.google.Chrome"
    // Chrome's own designated requirement, limited to the stable channel: a Developer ID
    // certificate issued by Apple to Google's team.
    static let requirement = #"identifier "com.google.Chrome" and anchor apple generic and "# +
        #"certificate 1[field.1.2.840.113635.100.6.2.6] and "# +
        #"certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = "EQHXZ8M8AV""#
    private static let logger = Logger(subsystem: "local.ChromeProfileRouter", category: "routing")

    /// The oldest running copy owns the browser windows.
    static func running() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .filter { !$0.isTerminated && $0.bundleURL.map { isSigned($0) } == true }
            .min { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
    }

    /// Prefers the copy Launch Services chooses, then any other registered copy.
    static func installed() -> URL? {
        let workspace = NSWorkspace.shared
        let preferred = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier)
        let others = workspace.urlsForApplications(withBundleIdentifier: bundleIdentifier).filter { $0 != preferred }
        return ([preferred].compactMap { $0 } + others).first { isSigned($0) }
    }

    static func isSigned(_ bundleURL: URL, requirement: String = requirement) -> Bool {
        var code: SecStaticCode?
        var compiledRequirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &compiledRequirement) == errSecSuccess
        else { return false }
        // Checking Chrome's resource seals reads its large bundle. The executable and signer
        // identify the app and take only milliseconds.
        let status = SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSDoNotValidateResources),
                                                compiledRequirement)
        if status != errSecSuccess {
            logger.error("Ignored an app whose code signature is not Google Chrome's (status \(status, privacy: .public))")
        }
        return status == errSecSuccess
    }
}
