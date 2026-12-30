import Foundation

enum FetchError: LocalizedError {
    case badStatus(Int), malformed, noVideos, oversized
    var errorDescription: String? {
        switch self {
        case .badStatus(let status): return "站点暂不可用（HTTP \(status)）"
        case .malformed: return "订阅格式已变化或内容不完整"
        case .noVideos: return "暂未取得可核验的视频题录"
        case .oversized: return "响应过大，已停止处理"
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    func capture(_ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: self) else { return nil }
        return String(self[range])
    }

    // Treat feed markup as text. Do not render remote HTML or follow embedded links.
    var plain: String {
        var value = replacingOccurrences(of: #"(?is)<(script|style)\b[^>]*>.*?</\1>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</p>|<br\s*/?>|</li>|</h[1-6]>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]*>"#, with: "", options: .regularExpression)
        for (entity, char) in [("&nbsp;", " "), ("&amp;", "&"), ("&quot;", "\""), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&rsquo;", "’"), ("&ndash;", "–"), ("&mdash;", "—")] {
            value = value.replacingOccurrences(of: entity, with: char)
        }
        if value.contains("&#"), let regex = try? NSRegularExpression(pattern: #"&#(x?[a-fA-F0-9]+);"#) {
            let original = value
            let result = NSMutableString(string: original)
            for match in regex.matches(in: original, range: NSRange(original.startIndex..., in: original)).reversed() {
                guard let range = Range(match.range(at: 1), in: original) else { continue }
                let token = String(original[range])
                let number = token.hasPrefix("x") ? Int(token.dropFirst(), radix: 16) : Int(token)
                if let number, let scalar = Unicode.Scalar(number) {
                    result.replaceCharacters(in: match.range, with: String(scalar))
                }
            }
            value = result as String
        }
        return value.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\n\s*"#, with: "\n", options: .regularExpression).trimmed
    }

    var aiHeadline: Bool {
        range(of: #"(?i)(?<![a-z])ai(?![a-z])|artificial intelligence|machine learning|large language model|openai|gpt|llm\b|人工智能|机器人|智能体|语言模型|大模型|具身智能|深度学习|机器学习|神经网络|大语言|豆包|文心一言|通义千问|千问|智谱|稀宇|小艺伴随|世界模型|视频模型|智能助手|深度求索|深度合成|codex|deepseek|gemini|gemma\b|claude|anthropic|midjourney|perplexity|copilot|chatbot|seedance|comfyui|seedworld|qwen|grok\b|minimax|deepmind|cursor\b|vibe coding"#,
              options: .regularExpression) != nil
    }

    var https: URL? {
        guard let url = URL(string: trimmed), url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil, url.host != nil else { return nil }
        return url
    }
}

enum FeedTools {
    static let rfcDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    static func parseDate(_ text: String) -> Date? {
        var value = text.trimmed
        for (suffix, zone) in [(" PST", " -0800"), (" PDT", " -0700"), (" GMT", " +0000"), (" UTC"," +0000")] {
            if value.hasSuffix(suffix) {
                value = String(value.dropLast(suffix.count)) + zone
                break
            }
        }
        return rfcDate.date(from: value)
    }

}
