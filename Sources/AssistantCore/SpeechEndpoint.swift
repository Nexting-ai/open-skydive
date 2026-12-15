import Foundation

/// One user-approved voice segment, in memory only. The caller decides whether
/// the returned text may become a task or be shared with a different model.
public final class SpeechEndpoint: Sendable {
    public let endpoint: URL
    public let model: String
    private let bearer: String
    private let session: URLSession
    private static let maxPCMBytes = Int(PCMConverter.sampleRate) * 2 * 60
    private static let maxResponseBytes = 65_536

    public init(endpoint: String, model: String, bearer: String = "") throws {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 512,
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              bearer.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw AssistantError("请检查语音模型名称和令牌格式。")
        }
        // Use the same address policy as the vision adapter, without reading any
        // ambient relay keys or sending the model configuration over the wire.
        let validated = try ChatPlanner(endpoint: endpoint, model: name)
        guard (1...65535).contains(validated.endpoint.port ?? 443) else {
            throw AssistantError("语音转写接口端口无效。")
        }
        self.endpoint = validated.endpoint
        self.model = name
        self.bearer = bearer
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 45
        if validated.endpoint.scheme?.lowercased() == "http" { config.connectionProxyDictionary = [:] }
        session = URLSession(configuration: config, delegate: SpeechNetworkPolicy(), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    func request(for pcm: Data) throws -> URLRequest {
        guard pcm.count <= Self.maxPCMBytes else {
            throw AssistantError("单次语音最多 60 秒，请缩短后重试。")
        }
        let wave = try LocalOmni.wave(pcm)
        let boundary = "OpenSkydive-" + UUID().uuidString
        var body = Data(capacity: wave.count + 1024)
        func field(_ name: String, _ value: String) {
            body.append(contentsOf: "--\(boundary)\r\n".utf8)
            body.append(contentsOf: "Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8)
            body.append(contentsOf: value.utf8)
            body.append(contentsOf: "\r\n".utf8)
        }
        field("model", model)
        field("response_format", "json")
        body.append(contentsOf: "--\(boundary)\r\n".utf8)
        body.append(contentsOf: "Content-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\n".utf8)
        body.append(contentsOf: "Content-Type: audio/wav\r\n\r\n".utf8)
        body.append(wave)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)

        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !bearer.isEmpty { request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization") }
        request.httpBody = body
        return request
    }

    static func response(_ data: Data) throws -> String {
        guard data.count <= maxResponseBytes,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["error"] == nil || json["error"] is NSNull,
              let value = json["text"] as? String else {
            throw AssistantError("语音接口没有返回有效的 JSON 转写结果，请检查接口和模型名称。")
        }
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw AssistantError("没有识别到文字，请重新说一次。") }
        guard text.utf16.count <= 1000 else {
            throw AssistantError("转写文字超过任务长度限制，请分段说出指令。")
        }
        return text
    }

    /// Input is 24 kHz mono PCM16 little-endian without a file header.
    public func transcribe(_ pcm: Data) async throws -> String {
        try Task.checkCancellation()
        let request = try request(for: pcm)
        try Task.checkCancellation()
        do {
            let (bytes, response) = try await session.bytes(for: request)
            let upload = bytes.task
            defer { upload.cancel() }
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                throw AssistantError("语音接口返回 HTTP \(code)，请检查地址、模型和访问权限。")
            }
            guard response.expectedContentLength <= Int64(Self.maxResponseBytes) else {
                throw AssistantError("语音接口返回内容过大，已停止接收。")
            }
            let data = try await withTaskCancellationHandler {
                var body = Data()
                for try await byte in bytes {
                    try Task.checkCancellation()
                    guard body.count < Self.maxResponseBytes else {
                        throw AssistantError("语音接口返回内容过大，已停止接收。")
                    }
                    body.append(byte)
                }
                return body
            } onCancel: {
                upload.cancel()
            }
            let text = try Self.response(data)
            try Task.checkCancellation()
            return text
        } catch {
            try Task.checkCancellation()
            if let safe = error as? AssistantError { throw safe }
            if (error as? URLError)?.code == .timedOut {
                throw AssistantError("等待语音转写超时，无法确认服务端是否已收到音频。")
            }
            throw AssistantError("语音转写连接失败，请检查接口地址及网络连接。")
        }
    }
}

private final class SpeechNetworkPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let tls = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        completionHandler(tls ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
    }
}
