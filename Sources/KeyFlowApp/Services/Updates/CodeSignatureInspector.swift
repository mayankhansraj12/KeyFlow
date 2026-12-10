import Foundation
import Security

enum CodeSignatureError: Error, Equatable, Sendable {
    /// The running copy is unsigned or ad-hoc signed: its designated
    /// requirement names one exact binary, so no update could ever satisfy it.
    case runningCopyNotCertificateSigned
    case unreadable(OSStatus)
    case invalid(OSStatus)

    var userFacingDescription: String {
        switch self {
        case .runningCopyNotCertificateSigned:
            "This copy of KeyFlow is not signed with a release certificate, so it cannot verify updates. Install KeyFlow from its GitHub release to receive updates."
        case .unreadable:
            "KeyFlow could not read a code signature."
        case .invalid:
            "The downloaded update is not signed by the same developer as this copy of KeyFlow and was discarded."
        }
    }
}

/// The code-identity checks the updater relies on. An update must satisfy the
/// running copy's designated requirement: the same bundle identifier signed by
/// the same certificate. That is also what keeps macOS privacy permissions
/// (Accessibility, Input Monitoring, Screen Recording) attached across updates.
protocol CodeSignatureInspecting: Sendable {
    /// The designated requirement of the running application, as text.
    func runningApplicationRequirement() throws -> String
    /// Fails unless the bundle at `url` is validly signed, including nested
    /// code and every architecture, and satisfies `requirement`.
    func validate(bundleAt url: URL, requirement: String) throws
}

struct SecurityCodeSignatureInspector: CodeSignatureInspecting {
    func runningApplicationRequirement() throws -> String {
        var code: SecCode?
        var status = SecCodeCopySelf([], &code)
        guard status == errSecSuccess, let code else { throw CodeSignatureError.unreadable(status) }
        var staticCode: SecStaticCode?
        status = SecCodeCopyStaticCode(code, [], &staticCode)
        guard status == errSecSuccess, let staticCode else { throw CodeSignatureError.unreadable(status) }
        var requirement: SecRequirement?
        status = SecCodeCopyDesignatedRequirement(staticCode, [], &requirement)
        guard status == errSecSuccess, let requirement else {
            throw CodeSignatureError.runningCopyNotCertificateSigned
        }
        var text: CFString?
        status = SecRequirementCopyString(requirement, [], &text)
        guard status == errSecSuccess, let text else { throw CodeSignatureError.unreadable(status) }
        let requirementText = text as String
        guard Self.isCertificateBased(requirementText) else {
            throw CodeSignatureError.runningCopyNotCertificateSigned
        }
        return requirementText
    }

    func validate(bundleAt url: URL, requirement: String) throws {
        var staticCode: SecStaticCode?
        var status = SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode)
        guard status == errSecSuccess, let staticCode else { throw CodeSignatureError.unreadable(status) }
        var compiled: SecRequirement?
        status = SecRequirementCreateWithString(requirement as CFString, [], &compiled)
        guard status == errSecSuccess, let compiled else { throw CodeSignatureError.unreadable(status) }
        let flags = SecCSFlags(
            rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode
        )
        status = SecStaticCodeCheckValidityWithErrors(staticCode, flags, compiled, nil)
        guard status == errSecSuccess else { throw CodeSignatureError.invalid(status) }
    }

    /// An ad-hoc requirement is only `cdhash H"…"`; a certificate-signed one
    /// constrains the signing chain.
    static func isCertificateBased(_ requirement: String) -> Bool {
        requirement.contains("certificate") || requirement.contains("anchor apple")
    }
}
