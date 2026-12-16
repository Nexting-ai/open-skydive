import Foundation

private final class SocketPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // Keep system TLS certificate checks. Never look up a password, client identity or proxy credential.
        let tls = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(tls ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}

/// Optional local flow control. A request's own frame must stay in order with
/// its text and response.create, even when periodic previews are suppressed.
@MainActor protocol RealtimeFrameTransport: RealtimeTransport {
    var canQueuePreview: Bool { get }
    func sendFrame(_ line: String) throws
}

@MainActor public final class RealtimeSocket: RealtimeFrameTransport {
    public let destination: String
    private let request: URLRequest
    private let session: URLSession
    private var socket: URLSessionWebSocketTask?
    private var receiver: Task<Void, Never>?
    private var sender: Task<Void, Never>?
    private var failure: (@MainActor (String) -> Void)?
    private var queue: [(line: String, at: ContinuousClock.Instant, isFrame: Bool)] = []
    private var pendingBytes = 0

    public init(endpoint: String, model: String, bearer: String = "") throws {
        let url = try Self.url(endpoint: endpoint, model: model)
        guard bearer.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw AssistantError("实时接口令牌格式无效。")
        }
        destination = url.absoluteString
        var request = URLRequest(url: url)
        if !bearer.isEmpty { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        self.request = request
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.waitsForConnectivity = false
        session = URLSession(configuration: config, delegate: SocketPolicy(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    nonisolated static func url(endpoint: String, model: String) throws -> URL {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 512, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw AssistantError("请填写有效的实时模型名称。")
        }
        let address = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let base = URL(string: address, encodingInvalidCharacters: false),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false),
              let host = components.host?.lowercased(), !host.isEmpty,
              components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.port.map({ (1...65535).contains($0) }) ?? true,
              components.scheme?.lowercased() == "wss" ||
                (components.scheme?.lowercased() == "ws" && ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host))
        else {
            throw AssistantError("请输入不含账号、查询参数和片段的 WSS 地址。仅本机回环地址允许 WS。")
        }
        components.queryItems = [URLQueryItem(name: "model", value: name)]
        // Some endpoints decode literal '+' as a space in a query string.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw AssistantError("实时接口地址无效。") }
        return url
    }

    public func open(onEvent: @escaping @MainActor (RealtimeEvent) -> Void,
                     onFailure: @escaping @MainActor (String) -> Void) throws {
        guard socket == nil else { throw AssistantError("实时会话已连接或正在连接。") }
        let connection = session.webSocketTask(with: request)
        connection.maximumMessageSize = 1_048_576
        socket = connection
        failure = onFailure
        connection.resume()
        receiver = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    let message = try await connection.receive()
                    guard self?.socket === connection, !Task.isCancelled else { return }
                    let line: String
                    switch message {
                    case .string(let value): line = value
                    case .data(let bytes):
                        guard let value = String(data: bytes, encoding: .utf8) else {
                            throw AssistantError("实时接口返回了无效的 UTF-8 数据。")
                        }
                        line = value
                    @unknown default: throw AssistantError("实时接口返回了未知消息。")
                    }
                    onEvent(try RealtimeWire.parse(line))
                }
            } catch {
                self?.fail(connection, (error as? AssistantError)?.errorDescription
                           ?? "实时连接已断开。请检查接口地址、模型与访问权限。")
            }
        }
    }

    var canQueuePreview: Bool {
        // The in-flight item remains in queue until the write finishes.
        // Allow short trains of microphone packets; never pile up previews.
        queue.count < 8 && pendingBytes < 256 * 1024 && !queue.contains(where: \.isFrame)
    }

    func sendFrame(_ line: String) throws {
        try enqueue(line, isFrame: true)
    }

    public func send(_ line: String) throws {
        try enqueue(line, isFrame: false)
    }

    private func enqueue(_ line: String, isFrame: Bool) throws {
        guard let connection = socket else { throw AssistantError("实时连接已关闭。") }
        let size = line.utf8.count
        guard size > 0, queue.count < 24, size <= 8 * 1_048_576 - pendingBytes else {
            close()
            throw AssistantError("实时发送队列已满或数据无效，已断开连接。")
        }
        queue.append((line, .now, isFrame))
        pendingBytes += size
        guard sender == nil else { return }

        // A single writer preserves the order of voice, image and response
        // requests. The in-flight item counts towards both queue limits.
        sender = Task { [weak self] in
            while self?.socket === connection, let item = self?.queue.first {
                let deadline = item.at + .seconds(3)
                guard ContinuousClock.now < deadline else {
                    self?.fail(connection, "实时数据积压，已停止发送。")
                    return
                }
                let watchdog = Task { [weak self] in
                    do { try await Task.sleep(until: deadline, clock: .continuous) }
                    catch { return }
                    if !Task.isCancelled { self?.fail(connection, "实时发送超时，已断开连接。") }
                }
                defer { watchdog.cancel() }
                do {
                    try await connection.send(.string(item.line))
                } catch {
                    self?.fail(connection, "实时发送失败，已断开连接。")
                    return
                }
                guard self?.socket === connection else { return }
                self?.queue.removeFirst()
                self?.pendingBytes -= item.line.utf8.count
            }
            if self?.socket === connection { self?.sender = nil }
        }
    }

    public func close() {
        let connection = socket
        socket = nil
        sender?.cancel()
        receiver?.cancel()
        sender = nil
        receiver = nil
        queue.removeAll()
        pendingBytes = 0
        failure = nil
        connection?.cancel()
    }

    private func fail(_ connection: URLSessionWebSocketTask, _ message: String) {
        guard socket === connection else { return }
        let callback = failure
        close()
        callback?(message)
    }
}
