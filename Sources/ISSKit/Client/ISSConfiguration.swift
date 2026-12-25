import Foundation

/// Settings for an ``ISSClient``.
public struct ISSConfiguration: Sendable {
    /// `https://api.wheretheiss.at/v1`.
    public static let defaultBaseURL = URL(string: "https://api.wheretheiss.at/v1")!

    /// The User-Agent every request sends unless you set your own.
    public static let defaultUserAgent = "ISSKit/1.0"

    /// The API asks clients to stay at or below roughly one request per second.
    public static let defaultMinimumRequestInterval: TimeInterval = 1.0

    public var baseURL: URL
    public var session: URLSession
    /// Sent as `User-Agent`. Use your app's name and version, such as `"MyTracker/2.0"`.
    public var userAgent: String
    /// The least time between the starts of two requests from one client, in seconds.
    /// Every request of the client, the live poller and the ground track included, waits its
    /// turn. Lower it only for a server of your own.
    public var minimumRequestInterval: TimeInterval
    /// How requests answered with HTTP 429 (Too Many Requests) or 5xx are retried.
    public var retryPolicy: RetryPolicy
    /// The timeout of each request, in seconds.
    public var timeout: TimeInterval

    public init(
        baseURL: URL = ISSConfiguration.defaultBaseURL,
        session: URLSession = .shared,
        userAgent: String = ISSConfiguration.defaultUserAgent,
        minimumRequestInterval: TimeInterval = ISSConfiguration.defaultMinimumRequestInterval,
        retryPolicy: RetryPolicy = .standard,
        timeout: TimeInterval = 15
    ) {
        self.baseURL = baseURL
        self.session = session
        self.userAgent = userAgent
        self.minimumRequestInterval = max(0, minimumRequestInterval)
        self.retryPolicy = retryPolicy
        self.timeout = timeout
    }
}

/// How ``ISSClient`` retries a request answered with HTTP 429 or a 5xx status.
public struct RetryPolicy: Sendable, Equatable {
    /// Retries after the first attempt. `0` turns retrying off.
    public var maxRetries: Int
    /// The wait before the first retry when the server sends no `Retry-After`; it doubles on
    /// every further retry.
    public var baseDelay: TimeInterval
    /// The longest wait between two attempts.
    public var maxDelay: TimeInterval

    public init(maxRetries: Int = 2, baseDelay: TimeInterval = 2, maxDelay: TimeInterval = 15) {
        self.maxRetries = max(0, maxRetries)
        self.baseDelay = max(0, baseDelay)
        self.maxDelay = max(0, maxDelay)
    }

    /// Two retries, waiting 2 and 4 seconds unless the server says otherwise.
    public static let standard = RetryPolicy()

    /// Never retry.
    public static let none = RetryPolicy(maxRetries: 0)

    /// The wait before retry number `retry` (1 for the first retry).
    public func delay(forRetry retry: Int, retryAfter: TimeInterval?) -> TimeInterval {
        if let retryAfter {
            return min(max(retryAfter, 0), maxDelay)
        }
        let exponent = Double(max(retry - 1, 0))
        return min(baseDelay * pow(2, exponent), maxDelay)
    }
}

/// Errors thrown by ``ISSClient``.
public enum ISSError: Error, Sendable, Equatable, LocalizedError {
    /// The server answered with a status outside 200–299. `message` is the API's `error` text,
    /// such as `"satellite not found"`, when it sent one.
    case http(status: Int, message: String?)
    /// The response was not the JSON the endpoint returns.
    case decoding(type: String, description: String)
    /// The request did not reach the server or got no answer.
    case transport(URLError)
    /// The response was not an HTTP response.
    case invalidResponse
    /// A parameter was out of range, such as more than 10 timestamps or a latitude above 90°.
    case invalidRequest(String)

    public var errorDescription: String? {
        switch self {
        case let .http(status, message):
            if let message, !message.isEmpty {
                "Where the ISS at? answered HTTP \(status): \(message)."
            } else {
                "Where the ISS at? answered HTTP \(status)."
            }
        case let .decoding(type, description): "Couldn't read the \(type) from Where the ISS at?: \(description)"
        case let .transport(error): error.localizedDescription
        case .invalidResponse: "Where the ISS at? sent an invalid response."
        case let .invalidRequest(detail): "Invalid request: \(detail)"
        }
    }

    /// The status was 429 Too Many Requests.
    public var isRateLimited: Bool {
        if case .http(429, _) = self { return true }
        return false
    }

    /// Worth trying again later: the network failed, the server had a problem or asked to slow down.
    public var isTransient: Bool {
        switch self {
        case let .http(status, _): status == 429 || status >= 500
        case .transport, .invalidResponse: true
        case .decoding, .invalidRequest: false
        }
    }
}
