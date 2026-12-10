import Foundation

/// Network access for the updater. Every request is HTTPS, carries no cookies
/// or credentials, and is bounded in size.
protocol UpdateTransport: Sendable {
    /// Returns the body of `url`, failing if it exceeds `maximumBytes`.
    func fetch(_ url: URL, maximumBytes: Int) async throws -> Data
    /// Streams `url` into `destination`, which must not exist, failing unless
    /// exactly `expectedBytes` arrive. `progress` receives fractions in 0...1.
    func download(
        _ url: URL,
        expectedBytes: Int,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws
}

enum UpdateTransportError: Error, Equatable, Sendable {
    case insecureURL
    case httpStatus(Int)
    case tooLarge
    case sizeMismatch(expected: Int, actual: Int)
    case offline
    case failed(String)

    var userFacingDescription: String {
        switch self {
        case .insecureURL:
            "The update location is not secure (HTTPS is required)."
        case let .httpStatus(status) where status == 404:
            "No published KeyFlow update information was found on GitHub (HTTP 404)."
        case let .httpStatus(status):
            "GitHub answered the update request with HTTP \(status). Try again later."
        case .tooLarge, .sizeMismatch:
            "The download did not match the published update and was discarded."
        case .offline:
            "KeyFlow couldn't reach GitHub. Check your internet connection and try again."
        case let .failed(reason):
            "The update request failed: \(reason)"
        }
    }
}

final class URLSessionUpdateTransport: UpdateTransport {
    private let session: URLSession
    private let userAgent: String
    private let redirectGuard = HTTPSRedirectGuard()

    init(applicationVersion: String) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 15 * 60
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        // Identifies the app version only, so GitHub can serve the request;
        // nothing about the user or the Mac is sent.
        userAgent = "KeyFlow/\(applicationVersion) (macOS; in-app updater)"
    }

    func fetch(_ url: URL, maximumBytes: Int) async throws -> Data {
        var data = Data()
        try await stream(url, limit: maximumBytes, expectedBytes: nil) { chunk, _ in data.append(chunk) }
        return data
    }

    func download(
        _ url: URL,
        expectedBytes: Int,
        to destination: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw UpdateTransportError.failed("could not create \(destination.lastPathComponent)")
        }
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        var reported = -1
        let received = try await stream(url, limit: expectedBytes, expectedBytes: expectedBytes) { chunk, total in
            try handle.write(contentsOf: chunk)
            let percent = Int(Double(total) / Double(max(expectedBytes, 1)) * 100)
            if percent != reported {
                reported = percent
                progress(Double(percent) / 100)
            }
        }
        guard received == expectedBytes else {
            throw UpdateTransportError.sizeMismatch(expected: expectedBytes, actual: received)
        }
    }

    /// Delivers the body in 64 KB chunks and returns the number of bytes read.
    @discardableResult
    private func stream(
        _ url: URL,
        limit: Int,
        expectedBytes: Int?,
        chunk handle: (Data, Int) throws -> Void
    ) async throws -> Int {
        guard url.scheme?.lowercased() == "https" else { throw UpdateTransportError.insecureURL }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request, delegate: redirectGuard)
        } catch {
            throw Self.transportError(error)
        }
        guard let http = response as? HTTPURLResponse else { throw UpdateTransportError.failed("no HTTP response") }
        guard http.statusCode == 200 else { throw UpdateTransportError.httpStatus(http.statusCode) }
        if let expectedBytes, http.expectedContentLength > 0, http.expectedContentLength != Int64(expectedBytes) {
            throw UpdateTransportError.sizeMismatch(expected: expectedBytes, actual: Int(http.expectedContentLength))
        }
        if http.expectedContentLength > Int64(limit) { throw UpdateTransportError.tooLarge }

        let chunkSize = 64 * 1024
        var buffer = Data()
        buffer.reserveCapacity(chunkSize)
        var total = 0
        do {
            for try await byte in bytes {
                total += 1
                guard total <= limit else { throw UpdateTransportError.tooLarge }
                buffer.append(byte)
                if buffer.count == chunkSize {
                    try handle(buffer, total)
                    buffer.removeAll(keepingCapacity: true)
                }
            }
        } catch let error as UpdateTransportError {
            throw error
        } catch {
            throw Self.transportError(error)
        }
        if !buffer.isEmpty || total == 0 { try handle(buffer, total) }
        return total
    }

    private static func transportError(_ error: any Error) -> any Error {
        if error is CancellationError { return error }
        guard let urlError = error as? URLError else {
            return UpdateTransportError.failed(error.localizedDescription)
        }
        switch urlError.code {
        case .cancelled:
            return CancellationError()
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost,
            .dnsLookupFailed, .timedOut, .dataNotAllowed, .internationalRoamingOff:
            return UpdateTransportError.offline
        default:
            return UpdateTransportError.failed(urlError.localizedDescription)
        }
    }
}

/// Follows a redirect only to another HTTPS URL; GitHub release downloads
/// redirect to its asset storage.
private final class HTTPSRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        request.url?.scheme?.lowercased() == "https" ? request : nil
    }
}
