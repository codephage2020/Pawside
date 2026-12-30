import Foundation

struct PetImageEndpoint: Equatable, Codable, Sendable {
    var endpoint: String
    var model: String
    var size: String

    static let apiMart = Self(endpoint: "https://api.apimart.ai/v1/images/generations",
                              model: "gpt-image-2.6-sunburst", size: "1536x1152")
    static let openAI = Self(endpoint: "https://api.openai.com/v1/images/edits",
                             model: "gpt-image-1", size: "1536x1024")

    var url: URL? {
        let address = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.utf8.count <= 1024, !address.contains("\\"),
              !address.contains(where: \.isWhitespace),
              let parts = URLComponents(string: address), let url = parts.url,
              let host = parts.host?.lowercased(), !host.isEmpty, !parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.scheme?.lowercased() == "https" ||
                (parts.scheme?.lowercased() == "http" && Self.isLocal(host)) else { return nil }
        return url
    }

    static func isLocal(_ host: String) -> Bool {
        ["127.0.0.1", "localhost", "[::1]", "::1"].contains(host)
    }

    var isAPIMart: Bool {
        guard let url, let host = url.host?.lowercased() else { return false }
        return (host == "apimart.ai" || host.hasSuffix(".apimart.ai")) && url.path.hasSuffix("/images/generations")
    }

    func validated() throws -> Self {
        guard let url else { throw PetFailure(PawL10n.tr("请填写完整的 HTTPS 接口地址。本机服务可使用 HTTP。", "Enter a full HTTPS endpoint. Local services can use HTTP.")) }
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let size = size.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty, model.utf8.count <= 160,
              model.rangeOfCharacter(from: .controlCharacters) == nil else { throw PetFailure(PawL10n.tr("请填写模型名。", "Enter the image model name.")) }
        guard size == "auto" || size.range(of: #"^[0-9]{3,4}x[0-9]{3,4}$"#, options: .regularExpression) != nil
        else { throw PetFailure(PawL10n.tr("尺寸请填写 1536x1152 这样的宽高值或 auto。", "Use a size such as 1536x1152 or auto.")) }
        return Self(endpoint: url.absoluteString, model: model, size: size)
    }

}

private final class MakerNoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct PetMakerAPI: Sendable {
    let settings: PetImageEndpoint
    private let endpoint: URL
    private let key: String
    private let protocols: [AnyClass]

    init(settings: PetImageEndpoint, key: String, protocols: [AnyClass] = []) throws {
        self.settings = try settings.validated()
        guard let url = self.settings.url else { throw PetFailure(PawL10n.tr("请检查生图接口地址。", "Check the image API endpoint.")) }
        guard !key.isEmpty || PetImageEndpoint.isLocal(url.host?.lowercased() ?? "") else {
            throw PetFailure(PawL10n.tr("这个接口还没有保存密钥，请填写 API 密钥。", "Enter an API key for this endpoint."))
        }
        guard key.utf8.count <= 4096, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw PetFailure(PawL10n.tr("请粘贴完整密钥，去掉空格和换行。", "Paste the complete key without spaces or line breaks."))
        }
        self.endpoint = url
        self.key = key
        self.protocols = protocols
    }

    private struct TaskUnavailable: Error {}

    private func failure(_ status: Int) -> PetFailure {
        switch status {
        case 401: return PetFailure(PawL10n.tr("接口认证失败（401）。请更新密钥后重试。", "Authentication failed (401). Check the API key."))
        case 403: return PetFailure(PawL10n.tr("服务商拒绝访问（403）。请检查账号和模型权限。", "Access denied (403). Check your account and model permissions."))
        case 402: return PetFailure(PawL10n.tr("生图账户余额不足，请在服务商处确认余额。", "Check your balance with the image provider."))
        case 404: return PetFailure(PawL10n.tr("找不到接口或任务（404）。请检查接口路径。", "Endpoint or task not found (404). Check the API path."))
        case 429: return PetFailure(PawL10n.tr("服务商限流或额度已用完，请稍后重试。", "The provider rate limit or quota was reached. Try again later."))
        case 400, 413, 415, 422: return PetFailure(PawL10n.tr("服务商拒绝了请求（\(status)）。请核对模型、尺寸和照片。", "The provider declined this request (\(status)). Check the model, size and photos."))
        default: return PetFailure(PawL10n.tr("生图服务返回错误（\(status)）。请稍后重试。", "The image service returned an error (\(status)). Try again later."))
        }
    }

    private func call(_ session: URLSession, url: URL, body: Data? = nil, mime: String = "application/json") async throws -> [String: Any] {
        try Task.checkCancellation()
        guard (body?.count ?? 0) <= 24 * 1024 * 1024 else { throw PetFailure(PawL10n.tr("照片过大，请减少照片数量。", "The photos are too large. Select fewer photos.")) }
        var request = URLRequest(url: url)
        request.httpMethod = body == nil ? "GET" : "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil { request.setValue(mime, forHTTPHeaderField: "Content-Type") }
        if !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == url else { throw PetFailure(PawL10n.tr("无法确认生图接口地址。", "Check the image API address.")) }
        if body == nil && [404, 410].contains(http.statusCode) { throw TaskUnavailable() }
        guard (200...299).contains(http.statusCode) else { throw failure(http.statusCode) }
        guard data.count <= 24 * 1024 * 1024,
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PetFailure(PawL10n.tr("接口返回的内容无法解析，请检查服务协议。", "Unexpected response. Check the image API format."))
        }
        if let code = value["code"] as? Int, code != 0 && code != 200 {
            if body == nil && [404, 410].contains(code) { throw TaskUnavailable() }
            throw failure(code)
        }
        return value
    }

    private func image(_ source: String, session: URLSession) async throws -> Data {
        try Task.checkCancellation()
        let limit = 16 * 1024 * 1024
        let payload = source.hasPrefix("data:image/") ? String(source.split(separator: ",").last ?? "") : source
        if let bytes = Data(base64Encoded: payload), bytes.count <= limit { return bytes }
        guard let url = URL(string: source), let host = url.host?.lowercased(),
              url.user == nil, url.password == nil, url.fragment == nil,
              url.scheme == "https" || (url.scheme == "http" && PetImageEndpoint.isLocal(host) &&
                host == endpoint.host?.lowercased() && url.port == endpoint.port) else {
            throw PetFailure(PawL10n.tr("图片下载地址不受支持，请使用 HTTPS 或返回 PNG 的 Base64 数据。", "Use an HTTPS download link or Base64 PNG data."))
        }
        if settings.isAPIMart {
            guard url.port == nil, host == "getapib.org" || host == "apimart.ai" || host.hasSuffix(".apimart.ai")
            else { throw PetFailure(PawL10n.tr("请核对 APIMart 返回的图片域名。", "Check the image domain returned by APIMart.")) }
        }
        var download = URLRequest(url: url, timeoutInterval: 90)
        download.setValue("image/png", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: download)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.url == url, data.count <= limit else { throw PetFailure(PawL10n.tr("下载图片失败，请稍后重试。", "The image download failed. Try again later.")) }
        return data
    }

    private func source(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let array = value as? [Any] { return source(array.first) }
        if let object = value as? [String: Any] {
            return source(object["b64_json"] ?? object["url"] ?? object["images"] ?? object["image"])
        }
        return nil
    }

    func generate(guide: Data, references: [Data], prompt: String, existingTask: String?,
                  saveTask: (String?) throws -> Void) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 240
        config.timeoutIntervalForResource = 300
        if !protocols.isEmpty { config.protocolClasses = protocols }
        let session = URLSession(configuration: config, delegate: MakerNoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        if settings.isAPIMart {
            return try await apiMart(session, guide: guide, references: references, prompt: prompt,
                                     existingTask: existingTask, saveTask: saveTask)
        }
        let boundary = "PawBoundary-" + UUID().uuidString
        var body = Data()
        func field(_ name: String, _ value: String) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        func file(_ name: String, _ mime: String, _ data: Data) {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"image[]\"; filename=\"\(name)\"\r\nContent-Type: \(mime)\r\n\r\n".utf8))
            body.append(data)
            body.append(Data("\r\n".utf8))
        }
        field("model", settings.model)
        field("prompt", prompt)
        field("n", "1")
        field("size", settings.size)
        if settings.model.lowercased().hasPrefix("gpt-image") {
            field("background", "transparent")
            field("output_format", "png")
        }
        file("guide.png", "image/png", guide)
        for (position, reference) in references.enumerated() {
            file(String(format: "reference-%02d.jpg", position + 1), "image/jpeg", reference)
        }
        body.append(Data("--\(boundary)--\r\n".utf8))
        let result = try await call(session, url: endpoint, body: body, mime: "multipart/form-data; boundary=\(boundary)")
        guard let value = source(result["data"]) ?? source(result) else { throw PetFailure(PawL10n.tr("生图接口没有返回图片。", "The image API returned no image.")) }
        return try await image(value, session: session)
    }

    private func apiMart(_ session: URLSession, guide: Data, references: [Data], prompt: String,
                         existingTask: String?, saveTask: (String?) throws -> Void) async throws -> Data {
        var taskID = existingTask
        if taskID == nil {
            let inputs = ["data:image/png;base64," + guide.base64EncodedString()] +
                references.map { "data:image/jpeg;base64," + $0.base64EncodedString() }
            let payload: [String: Any] = [
                "model": settings.model, "prompt": prompt, "image_urls": inputs, "size": settings.size,
                "quality": "high", "n": 1, "output_format": "png", "background": "transparent"
            ]
            let response = try await call(session, url: endpoint, body: JSONSerialization.data(withJSONObject: payload))
            let data = response["data"] ?? response
            let first = (data as? [[String: Any]])?.first ?? data as? [String: Any]
            taskID = (first?["task_id"] ?? first?["id"]) as? String
        }
        guard let taskID, taskID.range(of: #"^[A-Za-z0-9_-]{1,256}$"#, options: .regularExpression) != nil,
              var parts = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            throw PetFailure(PawL10n.tr("APIMart 返回了无效的任务编号。", "APIMart returned an invalid task ID."))
        }
        parts.path = endpoint.deletingLastPathComponent().deletingLastPathComponent().path + "/tasks/" + taskID
        parts.queryItems = [URLQueryItem(name: "language", value: "zh")]
        guard let taskURL = parts.url else { throw PetFailure(PawL10n.tr("请检查 APIMart 任务地址。", "Check the APIMart task URL.")) }
        try saveTask(taskID)
        let deadline = ContinuousClock.now.advanced(by: .seconds(1800))
        while ContinuousClock.now < deadline {
            let response: [String: Any]
            do { response = try await call(session, url: taskURL) }
            catch is TaskUnavailable {
                try saveTask(nil)
                throw PetFailure(PawL10n.tr("APIMart 已找不到这项任务。重试会重新提交这一组。", "APIMart task not found. Retrying will submit this group again."))
            }
            let value = (response["data"] as? [String: Any]) ?? response
            switch (value["status"] as? String)?.lowercased() {
            case "queued", "pending", "processing", "rendering", "running":
                try await Task.sleep(for: .seconds(3))
            case "completed":
                guard let address = source(value["result"]) else { throw PetFailure(PawL10n.tr("APIMart 已完成任务，但缺少图片地址。", "APIMart finished the task but returned no image URL.")) }
                return try await image(address, session: session)
            case "failed", "cancelled", "canceled", "expired":
                try saveTask(nil)
                throw PetFailure(PawL10n.tr("APIMart 任务失败或已取消。重试会重新提交这一组。", "The APIMart task failed or was cancelled. Retrying will submit this group again."))
            default:
                throw PetFailure(PawL10n.tr("无法识别 APIMart 任务状态，请稍后重试。", "Unknown APIMart task status. Try again later."))
            }
        }
        throw PetFailure(PawL10n.tr("APIMart 仍在处理。重试会继续查询同一任务。", "APIMart is still processing. Retry to check the same task."))
    }
}
