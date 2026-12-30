import Foundation

enum Medium: String, Codable, CaseIterable {
    case news = "资讯", video = "视频"
}

enum Source: String, Codable, CaseIterable, Identifiable {
    case papers, aiTalks, mlTalks, handbook, column, workshop
    static let subscriptions: [Source] = [.papers, .aiTalks, .mlTalks]
    var id: String { rawValue }
    var medium: Medium { self == .workshop || self == .aiTalks || self == .mlTalks ? .video : .news }
    var name: String {
        switch self {
        case .column: return "作者专栏"
        case .workshop: return "拾读微课"
        case .handbook: return "拾读手册"
        case .papers: return "Crossref"
        case .aiTalks: return "人工智能讲座"
        case .mlTalks: return "机器学习讲座"
        }
    }
    var detail: String {
        switch self {
        case .column: return "作者公开订阅 · 原文链接"
        case .workshop: return "本机原创短片"
        case .handbook: return "本机阅读方法"
        case .papers: return "论文题录 · 标题、署名、期刊与 DOI"
        case .aiTalks, .mlTalks: return "DataCite 题录 · 前往 TIB 原站查看"
        }
    }
    var url: URL? {
        switch self {
        case .handbook, .column, .workshop: return nil
        case .papers: return PaperFeed.url(at: Date())
        case .aiTalks: return TalkFeed.url(topic: "artificial%20intelligence")
        case .mlTalks: return TalkFeed.url(topic: "machine%20learning")
        }
    }
}

enum Topic: String, CaseIterable, Identifiable, Codable {
    case models = "大模型", agents = "智能体", code = "编程", tools = "应用", art = "影像创作", robotics = "机器人", research = "前沿研究"
    var id: String { rawValue }
    var terms: [String] {
        switch self {
        case .models: return ["大模型","世界模型","语言模型","llm","gpt","gemini","claude","deepseek","qwen","gemma","llama","minimax","foundation model","开源模型","千问"]
        case .agents: return ["agent","智能体","工作流","自动化","智能助手","mcp","workflow","computer use"]
        case .code: return ["编程","写代码","代码生成","生成代码","coding","codex","claude code","cursor","developer","vibe code","github","开发者","开发工具","软件工程"]
        case .tools: return ["教程","体验","实测","使用","应用","工具","助手","tips","how to","hands-on","app ","features","search","功能"]
        case .art: return ["绘画","图像","绘图","视频","短片","音乐","image","video","animat","audio","多模态","生成式","seedance","comfyui","剪辑"]
        case .robotics: return ["人形","机器人","具身","自动驾驶","机械臂","robot","无人机","embodied"]
        case .research: return ["论文","研究","训练","推理","算法","学术","科学","评测","reasoning","science","scientist","benchmark","research","training","inference"]
        }
    }
}

struct Story: Codable, Identifiable, Equatable {
    let source: Source
    let title: String
    let author: String
    let published: Date
    let link: URL
    var excerpt: String = ""
    var duration: Int?
    var authors: [String] = []
    var journal: String?
    // DataCite gives publication years. Keep them separate from the local
    // date when a video was first discovered for scheduling and pruning.
    var videoYear: Int?
    var videoDOI: String?
    var bundledReference: Bool?

    var id: String { link.absoluteString }
    var kind: Medium { source.medium }
    var isVideo: Bool { kind == .video }
    var channel: String { source == .column ? author : source.name }
    var durationText: String? {
        guard let value = duration, value > 0 else { return nil }
        if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%d:%02d", value / 60, value % 60)
    }
    var isLocal: Bool { source == .handbook || source == .workshop }
    var bylineDate: String { source == .workshop ? "本机短片" : source == .column ? published.display("yyyy/MM/dd") : isLocal ? "随附文章" : videoYear.map { "\($0) 年" + (bundledReference == true ? " · 随附" : "") } ?? published.display("MM/dd") }
    var basis: String { source == .workshop ? "微课讲义" : source == .column ? "作者原题与直链" : isLocal ? "手册正文" : isVideo ? "DataCite 视频题录" : "Crossref 论文题录" }
    var minutes: Int { duration.map { max(1, ($0 + 59) / 60) } ?? (isVideo ? 15 : 5) }
    var timeLabel: String { (duration == nil ? "预留 " : "约 ") + "\(minutes) 分钟" }
    var matchText: String { (title + " " + excerpt.prefix(220) + " " + channel + " " + author).lowercased() }
    func matches(_ topic: Topic) -> Bool {
        let text = matchText
        return topic.terms.contains { text.contains($0) }
    }
    func matchedTopics(_ preferences: Preferences) -> [Topic] {
        Topic.allCases.filter { preferences.topics.contains($0) && matches($0) }
    }

    func isRecent(at date: Date) -> Bool {
        if isLocal { return true }
        if source == .column { return date >= published && date.timeIntervalSince(published) <= 45 * 86_400 }
        let age = date.timeIntervalSince(published)
        return age >= 0 && age <= Double(isVideo ? 14 : 7) * 86_400
    }
}

struct Preferences: Codable, Equatable {
    var disabled: Set<Source> = []
    var topics: Set<Topic> = [.models, .agents, .code]
    var limit = 8
    var enabled: [Source] { Source.subscriptions.filter { !disabled.contains($0) } }
}

struct Mark: Codable, Equatable {
    var queued: Date?
    var autoDay: Date?
    var autoRank: Int?
    // Optional so the original 1.0 snapshot decodes in place.
    var later: Date?
    var read: Date?
    var saved: Date?
    var removed = false
    var inList: Bool { queued != nil && read == nil }
    var untouched: Bool { queued == nil && later == nil && read == nil && saved == nil && !removed && autoDay == nil }
}

struct SourceStatus: Codable {
    var lastSuccess: Date?
    var lastAttempt: Date?
    var count = 0
    var notice: String?
    var failed = false
    var nextCheck: Date?
}

enum RefreshOrigin: String, Codable {
    case automatic, background, subscriptions, button
    case list = "list-pull", discover = "discover-pull", guide = "guide-pull"

    var manual: Bool { [.list, .discover, .button, .guide].contains(self) }
    var title: String {
        switch self {
        case .automatic: return "自动检查"
        case .background: return "后台刷新"
        case .subscriptions: return "启用订阅"
        case .button: return "立即刷新"
        case .list: return "清单下拉"
        case .discover: return "发现下拉"
        case .guide: return "整理下拉"
        }
    }
}

struct RefreshReport: Codable, Equatable {
    let id: UUID
    let origin: RefreshOrigin
    let finished: Date
    let total: Int
    let failed: Int
    let incomplete: Int
    let added: Int
    let hasCache: Bool

    var message: String {
        if failed == total {
            return "\(total) 个源均失败 · " + (hasCache ? "显示缓存" : "请检查网络")
        }
        let change = added > 0 ? "新增 \(added) 条" : "暂无新增"
        if failed > 0 {
            let checked = incomplete > 0 ? "\(total - failed) 个源返回，其中 \(incomplete) 个不完整" : "\(total - failed) 个源成功"
            return "\(checked)，\(failed) 个失败 · \(change)"
        }
        if incomplete > 0 { return "\(total) 个源返回，\(incomplete) 个不完整 · \(change)" }
        return "\(total) 个源成功 · \(change)"
    }
}

struct Library: Codable {
    var stories: [String: Story] = [:]
    var marks: [String: Mark] = [:]
    var preferences = Preferences()
    var status: [String: SourceStatus] = [:]
    var lastAttempt: Date?
    var lastSuccess: Date?
    var lastNew = 0
    var lastReport: RefreshReport?
    var visibleColumns = Set<String>()
    // Old snapshots never opted into a public release's external requests.
    var subscriptionConsent: Bool?
    var subscriptionsActive: Bool { subscriptionConsent == true }

    func mark(_ item: Story) -> Mark { marks[item.id] ?? Mark() }
    func statusFor(_ source: Source) -> SourceStatus { status[source.id] ?? SourceStatus() }
    var enabledStories: [Story] {
        stories.values.filter {
            if $0.source == .workshop { return true }
            if $0.source == .column { return subscriptionsActive && visibleColumns.contains($0.id) }
            if $0.isLocal { return subscriptionConsent == false || preferences.enabled.isEmpty }
            return subscriptionsActive && preferences.enabled.contains($0.source)
        }
    }
    var unread: [Story] { stories.values.filter { mark($0).inList } }

    func needsRefresh(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard let last = lastAttempt else { return true }
        if last > date || !calendar.isDate(date, inSameDayAs: last) { return true }
        let minutes: TimeInterval = preferences.enabled.contains { statusFor($0).failed } ? 10 : 60
        return date.timeIntervalSince(last) >= minutes * 60
    }

    mutating func merge(_ incoming: [Story], at now: Date) -> Int {
        var count = 0
        for item in incoming where item.published <= now {
            if stories[item.id] == nil { count += 1 }
            stories[item.id] = item
        }
        return count
    }

    mutating func toggleList(_ item: Story, at now: Date) {
        var state = mark(item)
        state.later = nil
        if state.inList {
            state.queued = nil
            state.removed = true
        } else {
            state.read = nil
            state.queued = now
            state.autoDay = nil
            state.autoRank = nil
            state.removed = false
        }
        marks[item.id] = state
    }

    mutating func toggleLater(_ item: Story, at now: Date) {
        var state = mark(item)
        guard state.read == nil else { return }
        state.queued = nil
        if state.later != nil {
            state.later = nil
            state.removed = true
        } else {
            state.later = now
            state.removed = false
        }
        marks[item.id] = state
    }

    mutating func toggleRead(_ item: Story, at now: Date) {
        var state = mark(item)
        state.later = nil
        if state.read == nil {
            state.read = now
            state.queued = nil
        } else {
            state.read = nil
            state.queued = now
            state.removed = false
            state.autoDay = nil
            state.autoRank = nil
        }
        marks[item.id] = state
    }

    mutating func toggleSave(_ item: Story, at now: Date) {
        var state = mark(item)
        state.saved = state.saved == nil ? now : nil
        marks[item.id] = state
    }

    // In 1.1 the visible order was recomputed on every view update. Capture it
    // once, before any article metadata or interests change during migration.
    mutating func pinExistingPlan(at now: Date, calendar: Calendar = .current) {
        let pending = unread.filter { item in
            guard let day = mark(item).autoDay else { return false }
            return calendar.isDate(day, inSameDayAs: now)
        }
        let unranked = pending.filter { mark($0).autoRank == nil }
        guard !unranked.isEmpty else { return }
        let offset = (pending.compactMap { mark($0).autoRank }.max() ?? -1) + 1
        for (rank, item) in Curator.order(unranked, preferences, now: now, count: unranked.count).enumerated() {
            marks[item.id]?.autoRank = offset + rank
        }
    }

    // By default fill only unallocated slots, appending after today's existing
    // automatic picks. An explicit replan may replace unfinished auto picks.
    mutating func plan(at now: Date, calendar: Calendar = .current, reselect: Bool = false) {
        pinExistingPlan(at: now, calendar: calendar)
        var consumed = 0
        var nextRank = 0
        for (key, state) in marks {
            guard let day = state.autoDay, calendar.isDate(day, inSameDayAs: now) else { continue }
            if reselect && state.inList {
                marks[key]?.queued = nil
                marks[key]?.autoDay = nil
                marks[key]?.autoRank = nil
            } else {
                consumed += 1
                nextRank = max(nextRank, (state.autoRank ?? -1) + 1)
            }
        }
        let pool = enabledStories.filter {
            let state = mark($0)
            return $0.isRecent(at: now) && state.read == nil && state.later == nil && !state.removed && !state.inList
        }
        for item in Curator.order(pool, preferences, now: now, count: max(0, preferences.limit - consumed)) {
            var state = mark(item)
            state.queued = now
            state.autoDay = now
            state.autoRank = nextRank
            nextRank += 1
            marks[item.id] = state
        }
        marks = marks.filter { !$0.value.untouched }
        // Tombstones for dropped items outlive the bounded content cache.
        stories = stories.filter { key, item in
            let state = marks[key]
            return item.isLocal || item.source == .column || state?.saved != nil || state?.later != nil || state?.read != nil || state?.queued != nil || now.timeIntervalSince(item.published) <= 60 * 86_400
        }
    }
}

enum Curator {
    struct Pick: Identifiable {
        let story: Story
        let reason: String
        var id: String { story.id }
    }

    // Interest and freshness determine the first score. A source penalty and
    // regular video slots keep a fast publisher from filling the entire list.
    static func order(_ items: [Story], _ preferences: Preferences, now: Date,
                      count: Int, budget: Int? = nil) -> [Story] {
        var remaining = budget ?? Int.max
        let ranked = items.map { story -> (Story, Double) in
            let hours = max(0, now.timeIntervalSince(story.published) / 3600)
            let recency = 52 * exp(-hours / (story.isVideo ? 88 : 48)) - min(40, hours / 30)
            let headline = story.title.lowercased()
            let topics = story.matchedTopics(preferences)
            let headlineMatches = topics.filter { topic in topic.terms.contains(where: headline.contains) }.count
            let interests = Double(min(2, topics.count)) * 4 + Double(min(2, headlineMatches)) * 8
            let handsOn = ["发布", "实测", "开源", "教程", "体验", "how to", "introducing"].contains(where: headline.contains) ? 6.0 : 0.0
            let quality = story.source == .column ? (hours < 45 * 24 ? 113.0 : 28.0) : story.isLocal ? 9.0 : 0
            return (story, recency + interests + quality + handsOn)
        }.sorted { left, right in
            if left.1 != right.1 { return left.1 > right.1 }
            if left.0.published != right.0.published { return left.0.published > right.0.published }
            return left.0.id < right.0.id
        }
        var results: [Story] = []
        var used = Set<String>()
        var channels: [String: Int] = [:]
        for slot in 0..<min(items.count, count) {
            let desired: Medium = slot % 3 == 1 ? .video : .news
            var best: Story?
            var high = -Double.infinity
            for (item, score) in ranked where !used.contains(item.id) && item.minutes <= remaining {
                let penalty = Double(channels[item.channel, default: 0]) * 22
                let boost = item.kind == desired ? (item.isRecent(at: now) ? 65.0 : 5.0) : 0
                let value = score - penalty + boost
                if value > high { best = item; high = value }
            }
            guard let choice = best else { break }
            results.append(choice)
            channels[choice.channel, default: 0] += 1
            used.insert(choice.id)
            remaining -= choice.minutes
        }
        return results
    }

    static func guide(_ library: Library, now: Date, minutes: Int) -> [Pick] {
        let pool = library.unread.filter { item in
            guard let queued = library.mark(item).queued else { return false }
            return Calendar.current.isDate(queued, inSameDayAs: now)
        }
        return order(pool, library.preferences, now: now, count: 5, budget: minutes).map { item in
            let topics = item.matchedTopics(library.preferences).prefix(2).map(\.rawValue)
            let age = now.timeIntervalSince(item.published)
            let freshness = item.isLocal ? item.channel : item.videoYear.map { "\($0) 年讲座" } ?? (age < 86_400 ? "近 24 小时发布" : item.published.display("M 月 d 日发布"))
            let reason = topics.isEmpty ? "补充\(item.isVideo ? "视频" : "资讯")视角" : "匹配" + topics.joined(separator: "、")
            return Pick(story: item, reason: reason + " · " + freshness)
        }
    }
}

private let displayCache = NSCache<NSString, DateFormatter>()

extension Date {
    func display(_ format: String) -> String {
        let key = format as NSString
        if let cached = displayCache.object(forKey: key) { return cached.string(from: self) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        displayCache.setObject(formatter, forKey: key)
        return formatter.string(from: self)
    }
    func brief(now: Date = Date()) -> String {
        if Calendar.current.isDate(self, inSameDayAs: now) { return display("HH:mm") }
        return display(Calendar.current.isDate(self, equalTo: now, toGranularity: .year) ? "MM/dd" : "yy/MM/dd")
    }
}
