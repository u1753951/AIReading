import SwiftUI

struct AuthorDirectoryView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var people: PeopleStore
    @State private var term = ""
    @State private var selected: ReaderAuthor?
    @State private var followed = false

    var body: some View {
        NavigationStack {
            List {
                Picker("作者范围", selection: $followed) {
                    Text("全部 \(people.directory.authors.count)").tag(false)
                    Text("已关注 \(people.follows.count)").tag(true)
                }.pickerStyle(.segmented)
                let rows = (followed ? people.follows : people.directory.authors).filter { $0.matches(term) }
                if rows.isEmpty { Text(followed ? "未找到已关注的作者" : "未找到匹配作者").foregroundStyle(.secondary) }
                ForEach(rows) { author in
                    AuthorRow(author: author, people: people) { selected = author }
                        .padding(.vertical, 4)
                }
                Text("名录 v\(String(people.directory.version)) · 核对于 \(people.directory.reviewed)\n点击作者查看署名依据。关注仅筛选本机内容，不会订阅对方账号。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("选择作者").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $term, placement: .navigationBarDrawer(displayMode: .always), prompt: "姓名、别名、账号或机构")
            .navigationDestination(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } })) {
                if let selected { AuthorDetails(people: people, author: selected) }
            }
            .toolbar { Button("完成") { dismiss() }.accessibilityIdentifier("authors.done") }
        }
    }
}

struct AuthorDetails: View {
    @ObservedObject var people: PeopleStore
    let author: ReaderAuthor
    var body: some View {
        List {
            Section("订阅署名") {
                AuthorRow(author: author, people: people) {}
                if people.enabled {
                    Link("核对身份与机构 ↗", destination: author.evidence)
                }
            }
            Section("发布渠道") {
                ForEach(author.sources) { source in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(source.label).font(.headline)
                        if source.kind.social { Text(source.page.absoluteString).font(.footnote) }
                        Text(source.automatic ? (people.canOpen(source) ? "已启用 · 自动更新" : "可自动更新 · 当前关闭") : source.kind.requirement + " · 不自动更新")
                            .font(.footnote).foregroundStyle(.secondary)
                        if people.canOpen(source) {
                            Link("打开主页 ↗", destination: source.page)
                            if source.proof != source.page { Link("核对来源 ↗", destination: source.proof) }
                        } else {
                            Text(source.kind.social ? "需开启联网及成年社交订阅" : "需先开启联网和作者订阅")
                                .foregroundStyle(.secondary).font(.caption)
                        }
                    }.padding(.vertical, 4).buttonStyle(.borderless)
                }
            }
            if people.data.blocked.contains(author.id) {
                Button("解除屏蔽") { people.block(author.id) }
            } else { Button("屏蔽该作者", role: .destructive) { people.block(author.id) } }
        }.navigationTitle(author.name).navigationBarTitleDisplayMode(.inline)
    }
}

struct AuthorPanel: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var people: PeopleStore
    var options = false
    @State private var confirmSocial = false

    private func select(_ articles: Bool, social: Bool) {
        people.configure(articles: articles, social: social)
        if articles { Task { await people.refresh() } }
    }

    var body: some View {
        NavigationStack {
            List {
                if options || !people.enabled { settings }
                if !options {
                    Section {
                        ForEach(people.directory.channels) { channel in
                            let source = channel.source
                            let status = people.data.results[channel.id]
                            VStack(alignment: .leading, spacing: 4) {
                                Text(people.directory.author(channel.person)?.name ?? "").font(.headline)
                                Text(source.label + (source.kind.social ? " · 社交原帖" : " · 署名文章")).font(.subheadline)
                                if !people.canOpen(source) { Text("已关闭").foregroundStyle(.secondary) }
                                else {
                                    if let failure = status?.problem { Text(failure).foregroundStyle(.orange) }
                                    if let success = status?.success, let status {
                                        Text("上次成功 \(success.display("MM-dd HH:mm")) · 返回 \(status.examined) 条 · 保留 \(status.posts.count) 条").font(.footnote)
                                        if let note = status.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                                    } else { Text(people.busy ? "核验中" : "尚未成功更新").foregroundStyle(.secondary) }
                                }
                            }.padding(.vertical, 5)
                        }
                    } header: { Text("作者源 · 独立检查") } footer: {
                        Text("前台每 5 分钟检查时效，成功约 1 小时后更新，失败约 10 分钟后重试，遇限流等待恢复。系统决定后台执行时间。下拉可手动刷新。各源仅含近期窗口，可能遗漏、误筛或延迟。")
                    }
                    Section("平台权限") {
                        ForEach(AuthorPlatform.allCases.filter(\.requiresGrant), id: \.self) { kind in
                            let count = people.directory.channels.filter { $0.source.kind == kind }.count
                            VStack(alignment: .leading) {
                                Text(kind.name).bold()
                                Text(count == 0 ? "未接入 · " + kind.requirement : "\(count) 个获准渠道，其他账号仍需授权")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        NavigationLink("作者名录与主页") { AuthorDirectoryView(people: people) }
                    }
                    if people.enabled { settings }
                }
                if !people.data.blocked.isEmpty || !people.data.hidden.isEmpty {
                    Section("内容管理") {
                        ForEach(people.directory.authors.filter { people.data.blocked.contains($0.id) }) { a in
                            Button("解除屏蔽 · " + a.name) { people.block(a.id) }
                        }
                        if !people.data.hidden.isEmpty { Button("恢复已隐藏的动态") { people.resetHidden() } }
                    }
                }
            }.navigationTitle(options ? "人物订阅" : "更新与权限").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() }.accessibilityIdentifier("authors.done") }
                .alert("开启公开社交原帖？", isPresented: $confirmSocial) {
                    Button("我已满 18 岁，开启") { select(true, social: true) }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("将自动读取名录内已接入的公开社交源。已过滤带敏感标记、内容警示及转发的记录，仍可能有不适宜内容。原站可看到 IP 和请求路径。")
                }
        }
    }

    @ViewBuilder private var settings: some View {
        Section("访问设置") {
            if !people.active {
                NavigationLink("打开联网订阅设置") { SubscriptionView() }
            } else {
                Toggle("订阅署名文章", isOn: Binding(get: { people.data.enabled }, set: { select($0, social: false) }))
                    .accessibilityIdentifier("authors.articles")
                Toggle("同时订阅社交原帖 · 18+", isOn: Binding(get: { people.data.allowSocial }, set: { value in
                    if value { confirmSocial = true } else { select(true, social: false) }
                })).disabled(!people.data.enabled).accessibilityIdentifier("authors.social")
            }
            Text("自动访问所选类别的全部已接入源，网站可见 IP 和请求路径。关注、屏蔽和检索均在本机完成。关闭文章也会关闭社交原帖。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct AuthorReport: View {
    let post: AuthorPost
    @ObservedObject var people: PeopleStore
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("原始出处") {
                    Text(people.directory.author(post.authorID)?.name ?? "")
                    Text(post.platform.name + " · " + post.stamp)
                    Text(post.originalID).textSelection(.enabled)
                    Text(post.link.absoluteString).textSelection(.enabled)
                    if people.enabled && (!post.platform.social || people.data.allowSocial) {
                        Link("访问原站 · 可在原帖菜单举报 ↗", destination: post.link)
                    }
                }
                Section("失效或不适宜内容") {
                    Button("隐藏这条内容") { people.hide(post); dismiss() }
                    Button("屏蔽作者", role: .destructive) { people.block(post.authorID); dismiss() }
                    if let address = (Bundle.main.object(forInfoDictionaryKey: "SupportPageURL") as? String)?.https, people.enabled {
                        Link("前往支持页举报", destination: address)
                    } else { Text("个人版未配置开发者举报服务。可复制原帖标识到原平台举报。隐藏和屏蔽仅在本机生效。").font(.footnote) }
                }
            }.navigationTitle("出处与反馈").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() } }
        }
    }
}
