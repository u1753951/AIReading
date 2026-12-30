import Foundation
import Security

enum AssistantError: LocalizedError {
    case address, model, credential, storage, missingIntro, invalidReply, redirect, unexpected, status(Int)
    var errorDescription: String? {
        switch self {
        case .address: return "请填写以 /chat/completions 结尾的完整 HTTPS 地址，不含密码、参数或片段。"
        case .model: return "请填写有效的模型名称。"
        case .credential: return "密钥含空白或无效字符，请检查后再保存。"
        case .storage: return "无法访问本机钥匙串，请解锁后重试。"
        case .invalidReply: return "导读文件与本次导出不匹配，或文件格式有误。"
        case .missingIntro: return "缺少来源简介，暂不生成导读。"
        case .redirect: return "接口要求重定向。为保护密钥，请填写最终地址。"
        case .unexpected: return "未收到有效文字。请确认服务支持非流式 Chat Completions。"
        case .status(let code): return "接口返回 HTTP \(code)，请检查地址、模型或授权。"
        }
    }

    static func message(_ error: Error) -> String {
        if let error = error as? AssistantError { return error.localizedDescription }
        if let error = error as? URLError, error.code == .timedOut { return "模型请求超时，请稍后重试。" }
        return "连接失败，请检查同网访问、HTTPS 证书与服务状态。"
    }
}

struct Connection: Codable, Equatable {
    let endpoint: String
    let model: String
    var host: String { URL(string: endpoint)?.host ?? "" }

    func validated() throws -> URL {
        guard let target = endpoint.https, !host.isEmpty, target.query == nil, target.fragment == nil,
              endpoint == endpoint.trimmed, !endpoint.contains("\\"),
              target.path.hasSuffix("/chat/completions") else { throw AssistantError.address }
        guard !model.trimmed.isEmpty, model.count < 140, !model.contains(where: { $0.isNewline }) else { throw AssistantError.model }
        return target
    }
}

// An endpoint change can never implicitly reuse a token for another server.
enum Vault {
    static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "app.shidu.digest") + ".chat",
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: false]
    }

    static func read(_ account: String) throws -> String? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var object: CFTypeRef?
        let result = SecItemCopyMatching(request as CFDictionary, &object)
        if result == errSecItemNotFound { return nil }
        guard result == errSecSuccess, let bytes = object as? Data, let token = String(data: bytes, encoding: .utf8) else {
            throw AssistantError.storage
        }
        return token
    }

    static func store(_ token: String, account: String) throws {
        if token.isEmpty { try erase(account); return }
        guard token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw AssistantError.credential }
        let base = query(account)
        let values: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updated = SecItemUpdate(base as CFDictionary, values as CFDictionary)
        if updated == errSecItemNotFound {
            guard SecItemAdd(base.merging(values, uniquingKeysWith: { _, b in b }) as CFDictionary, nil) == errSecSuccess else {
                throw AssistantError.storage
            }
        } else if updated != errSecSuccess { throw AssistantError.storage }
    }

    static func eraseAll() throws {
        var request = query("")
        request.removeValue(forKey: kSecAttrAccount as String)
        let result = SecItemDelete(request as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw AssistantError.storage }
    }

    static func erase(_ account: String) throws {
        let result = SecItemDelete(query(account) as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw AssistantError.storage }
    }
}

final class RejectRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct ChatService {
    struct Message: Codable { let role, content: String }
    struct Request: Encodable { let model: String; let messages: [Message]; let stream = false }
    struct Reply: Decodable {
        struct Choice: Decodable {
            struct Text: Decodable { let content: String }
            let message: Text
        }
        let choices: [Choice]
    }
    let session: URLSession
    init(session: URLSession? = nil) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 35
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        self.session = session ?? URLSession(configuration: config)
    }

    func build(_ connection: Connection, token: String?, item: Story?) throws -> URLRequest {
        var request = URLRequest(url: try connection.validated(), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token, !token.isEmpty {
            guard token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw AssistantError.credential }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let messages: [Message]
        if let item {
            let packet = try GuidePacket(item: item)
            messages = [Message(role: "system", content: GuidePacket.instructions),
                        Message(role: "user", content: try packet.prompt)]
        } else {
            messages = [Message(role: "user", content: "连通性测试。仅回复 OK。")]
        }
        request.httpBody = try JSONEncoder().encode(Request(model: connection.model, messages: messages))
        return request
    }

    func send(_ connection: Connection, token: String?, item: Story?) async throws -> String {
        let request = try build(connection, token: token, item: item)
        let (data, response) = try await session.data(for: request, delegate: RejectRedirect())
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw AssistantError.unexpected }
        if (300..<400).contains(http.statusCode) { throw AssistantError.redirect }
        guard (200..<300).contains(http.statusCode) else { throw AssistantError.status(http.statusCode) }
        guard data.count < 512_000,
              let text = try? JSONDecoder().decode(Reply.self, from: data).choices.first?.message.content.trimmed,
              !text.isEmpty else { throw AssistantError.unexpected }
        return String(text.prefix(2400))
    }
}
