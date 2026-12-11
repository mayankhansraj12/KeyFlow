import Foundation

/// A `keyflow://` link. Exactly three forms are accepted, with no query,
/// fragment, user, or port: `run/<sequence id>`, `pause`, and `resume`.
public enum ExternalTriggerCommand: Equatable, Sendable {
    case run(UUID)
    case pause
    case resume

    public static let scheme = "keyflow"

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme,
            url.query == nil, url.fragment == nil, url.user == nil, url.password == nil, url.port == nil,
            let host = url.host()?.lowercased()
        else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        switch (host, path.count) {
        case ("pause", 0): self = .pause
        case ("resume", 0): self = .resume
        case ("run", 1):
            guard let id = UUID(uuidString: path[0]) else { return nil }
            self = .run(id)
        default: return nil
        }
    }

    public static func runURL(for id: UUID) -> String {
        "\(scheme)://run/\(id.uuidString)"
    }
}

/// Accepts at most `limit` commands per rolling second.
public struct ExternalTriggerRateLimiter: Sendable {
    public let limit: Int
    private var accepted: [Double] = []

    public init(limit: Int = 5) {
        self.limit = limit
    }

    public mutating func accept(at time: Double) -> Bool {
        accepted.removeAll { time - $0 >= 1 || time < $0 }
        guard accepted.count < limit else { return false }
        accepted.append(time)
        return true
    }
}
