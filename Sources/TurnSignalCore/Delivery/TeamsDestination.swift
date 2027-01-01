import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Posts to a Teams chat or channel through a webhook made in the Workflows app.
public struct TeamsDestination: Destination {
    public enum AddressProblem: Error, Equatable {
        case empty
        case notAnAddress
        case notSecure
        /// Not a host Microsoft uses for these webhooks.
        case unknownHost
        /// The signature at the end is missing, which happens when only part of the address is copied.
        case cutOff
    }

    public let name = "Microsoft Teams"
    private let address: URL
    private let session: URLSession

    static let hosts = [
        ".logic.azure.com", ".logic.azure.us", ".api.powerplatform.com", ".api.powerplatform.us", ".webhook.office.com",
    ]

    /// Checks an address the person pasted.
    public init(address text: String) throws(AddressProblem) {
        self.init(unchecked: try Self.check(text))
    }

    init(unchecked address: URL, timeout: Double = 20) {
        self.address = address
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    static func check(_ text: String) throws(AddressProblem) -> URL {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw .empty }
        guard let parts = URLComponents(string: text), let host = parts.host?.lowercased(), let url = parts.url else {
            throw .notAnAddress
        }
        guard parts.scheme?.lowercased() == "https" else { throw .notSecure }
        guard parts.user == nil, parts.password == nil, hosts.contains(where: host.hasSuffix) else { throw .unknownHost }
        let isWorkflow = !host.hasSuffix(".webhook.office.com")
        if isWorkflow, !(parts.queryItems ?? []).contains(where: { $0.name == "sig" && !($0.value ?? "").isEmpty }) {
            throw .cutOff
        }
        return url
    }

    public func send(_ text: String) async -> DeliveryResult {
        var request = URLRequest(url: address)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.body(text)
        // The error is dropped on purpose: its text can hold the address.
        guard let (_, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else {
            return .tryLater(after: nil)
        }
        switch http.statusCode {
        case 200..<300: return .delivered
        case 429: return .tryLater(after: http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
        case 408, 500...: return .tryLater(after: nil)
        default: return .refused(status: http.statusCode)
        }
    }

    static func body(_ text: String) -> Data {
        let block: [String: Any] = ["type": "TextBlock", "text": text, "wrap": true, "weight": "Bolder"]
        let card: [String: Any] = [
            "$schema": "http://adaptivecards.io/schemas/adaptive-card.json", "type": "AdaptiveCard", "version": "1.4",
            "fallbackText": text, "body": [block],
        ]
        let message: [String: Any] = [
            "type": "message", "summary": text,
            "attachments": [
                ["contentType": "application/vnd.microsoft.card.adaptive", "contentUrl": NSNull(), "content": card]
            ],
        ]
        // Only strings and NSNull in there, so this can't fail.
        return try! JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])
    }
}

/// A webhook has no reason to send us elsewhere, so a redirect counts as a refusal.
private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}
