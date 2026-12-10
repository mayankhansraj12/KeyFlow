import Foundation

/// Support and privacy links declared in Info.plist; HTTPS only.
enum KeyFlowExternalLinks {
    static var supportURL: URL? { bundleURL(forKey: "KeyFlowSupportURL") }
    static var privacyPolicyURL: URL? { bundleURL(forKey: "KeyFlowPrivacyPolicyURL") }

    private static func bundleURL(forKey key: String) -> URL? {
        guard
            let value = Bundle.main.object(forInfoDictionaryKey: key) as? String,
            let url = URL(string: value),
            url.scheme == "https"
        else { return nil }
        return url
    }
}
