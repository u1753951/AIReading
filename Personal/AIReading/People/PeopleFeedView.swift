import SwiftUI

private enum AuthorScope: String, CaseIterable {
    case all = "全部动态 · AI", social = "社交原帖 · AI", essays = "署名文章", mirror = "X 镜像 · AI", full = "X 镜像 · 含短帖"
    func includes(_ platform: AuthorPlatform) -> Bool {
        if self == .mirror || self == .full { return platform == .mirror }
        return self == .all || (self == .social) == platform.social
    }
}

struct PeopleFeedView: View {
    @EnvironmentObject private var store: ReadingStore
    @Environment(\.dynamicTypeSize) private var size
    @ObservedObject var people: PeopleStore
    @Binding var query: String
    @State private var following = false
    @State private var scope = AuthorScope.all
    @State private var showDirectory = false
    @State private var showStatus = false
    @State private var showOptions = false
    @State private var person: ReaderAuthor?
    @State private var reporting: AuthorPost?
    @State private var reading: AuthorPost?
    @State private var confirmMirror = false

    private var matching: [ReaderAuthor] {
        (following ? people.follows : people.directory.authors).filter { $0.matches(query) }
    }

    private var content: [AuthorPost] {
        let ids = Set(matching.map(\.id))
        return people.posts.filter { ids.contains($0.authorID) && scope.includes($0.platform) && (scope == .full || $0.relevant) }
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    controls.id("start")
                    if let problem = people.problem { Text(problem).foregroundStyle(.orange).font(.footnote) }
                    if !query.trimmed.isEmpty {
                        ForEach(matching) { author in
                            AuthorRow(author: author, people: people) { person = author }
                                .padding(12).background(Color.card, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    if !people.active || !people.data.enabled {
                        setup
                    } else if !people.data.allowSocial && scope != .essays {
                        Button { showOptions = true } label: {
                            Label("开启 Mastodon 原帖 · 18+", systemImage: "bubble.left.and.text.bubble.right")
                                .font(.footnote.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12).background(Color.jade.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        }.accessibilityIdentifier("authors.enableSocial")
                    }
                    if people.enabled && !people.mirrorEnabled && scope != .essays && people.mirrorCount > 0 {
                        Button { confirmMirror = true } label: {
                            HStack {
                                Image(systemName: "antenna.radiowaves.left.and.right")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("开启 X 镜像 · 18+").font(.subheadline.bold())
                                    Text("nitter.gq · \(people.mirrorCount) 位作者 · 第三方 RSS").font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption.bold())
                            }.padding(12).background(Color.jade.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                        }.accessibilityIdentifier("mirror.enable")
                    }
                    let posts = content
                    if posts.isEmpty {
                        if people.busy && matching.contains(where: { $0.subscriptions.contains { people.canOpen($0.source) && scope.includes($0.source.kind) } }) { ProgressView("正在核对作者和原帖…").frame(maxWidth: .infinity).padding(.vertical, 30) }
                        else { empty }
                    } else {
                        if !people.enabled { Text("本机缓存 · 联网已关闭").font(.footnote).foregroundStyle(.secondary) }
                        ForEach(posts) { post in
                            if let author = people.directory.author(post.authorID),
                               let source = author.sources.first(where: { $0.kind == post.platform }) {
                                postCard(post, author, source)
                            }
                        }
                    }
                }.padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable { await people.refresh(manual: true) }
            .onChange(of: following) { reader.scrollTo("start", anchor: .top) }
            .onChange(of: scope) { reader.scrollTo("start", anchor: .top) }
            .onChange(of: query) { reader.scrollTo("start", anchor: .top) }
        }
        .sheet(isPresented: $showDirectory) { AuthorDirectoryView(people: people) }
        .sheet(isPresented: $showStatus) { AuthorPanel(people: people) }
        .sheet(isPresented: $showOptions) { AuthorPanel(people: people, options: true) }
        .sheet(item: $person) { author in
            NavigationStack {
                AuthorDetails(people: people, author: author)
                    .toolbar { Button("完成") { person = nil } }
            }
        }
        .mirrorConsent($confirmMirror, people: people)
        .sheet(item: $reading) { post in
            NavigationStack {
                MirrorReader(people: people, post: post).toolbar { Button("完成") { reading = nil }.accessibilityIdentifier("mirror.done") }
            }
        }
        .sheet(item: $reporting) { post in AuthorReport(post: post, people: people) }
    }

    @ViewBuilder private var controls: some View {
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Picker("查看范围", selection: $following) {
                Text("全部").tag(false)
                Text("已关注").tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("authors.scope")
            Button { showDirectory = true } label: {
                Label("作者 \(people.directory.authors.count)", systemImage: "person.2")
                    .font(.subheadline.bold()).padding(.horizontal, 8).frame(minHeight: 38)
            }.accessibilityIdentifier("authors.directory")
        }
        layout {
            Menu {
                Picker("内容类型", selection: $scope) {
                    ForEach(AuthorScope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(scope.rawValue).font(.headline)
                    Image(systemName: "chevron.down").font(.caption.bold())
                }.foregroundStyle(Color.primary).frame(minHeight: 36)
            }.accessibilityIdentifier("authors.kind")
            if size < .xxLarge { Spacer(minLength: 0) }
            HStack(spacing: 10) {
                Button { showStatus = true } label: {
                    HStack(spacing: 4) {
                        Circle().fill(people.failedCount > 0 ? Color.orange : people.enabled ? Color.jade : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(people.enabled ? "来源状态" : "联网设置").font(.footnote)
                        Image(systemName: "chevron.right").font(.caption2.bold())
                    }.foregroundStyle(.secondary).frame(minHeight: 38)
                }.buttonStyle(.plain).accessibilityIdentifier("authors.status")
                Button {
                    Task { await people.refresh(manual: true) }
                } label: {
                    Group { if people.busy { ProgressView() } else { Image(systemName: "arrow.clockwise").font(.body.bold()) } }
                        .frame(width: 38, height: 38).background(Color.card, in: Circle())
                }.disabled(people.busy || !people.canRefresh)
                    .accessibilityLabel("刷新人物动态").accessibilityIdentifier("authors.refresh")
            }
        }
        if let message = people.message, !people.busy {
            Text(message).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("authors.result")
        } else if people.failedCount > 0 && !people.busy {
            Text("\(people.failedCount) 个来源上次检查失败 · 可查看缓存").font(.caption).foregroundStyle(.orange)
        }
        if people.mirrorEnabled && scope != .essays {
            let available = people.channels.filter { $0.source.kind == .mirror && people.data.results[$0.id]?.success != nil }
            let failures = people.channels.filter { $0.source.kind == .mirror && people.data.results[$0.id]?.problem != nil }
            Text(scope == .full ? "含短帖与回复 · 仅镜像近期窗口" : "已筛选 AI 内容 · 切换「X 镜像 · 含短帖」可看更多")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if !people.active { Text("当前离线 · 已关闭原帖和镜像外链").font(.caption).foregroundStyle(.secondary) }
            else if available.isEmpty && !people.busy {
                Text("镜像尚未成功更新，请查看来源状态。").font(.caption).foregroundStyle(.orange)
            } else if !failures.isEmpty && !people.busy {
                Text("镜像有 \(failures.count) 个频道更新失败，保留可用缓存。").font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(people.active ? "订阅作者的 AI 文章" : "联网订阅已关闭", systemImage: "antenna.radiowaves.left.and.right.slash")
                .font(.headline)
            Text(people.active ? "选择要开启的发布渠道，关注偏好只保存在本机。" : "仍可浏览名录和调整关注。开启联网订阅后再查看原帖。")
                .font(.subheadline).foregroundStyle(.secondary)
            Button(people.active ? "配置人物订阅" : "查看联网设置") { showOptions = true }
                .buttonStyle(.bordered).accessibilityIdentifier("authors.setup")
        }.frame(maxWidth: .infinity, alignment: .leading).padding().background(Color.card, in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var empty: some View {
        VStack(spacing: 12) {
            Image(systemName: "person.2").font(.title).foregroundStyle(Color.jade)
            if people.directory.authors.isEmpty {
                Text("名录暂不可用，已保留关注").font(.headline)
            } else if following && people.follows.isEmpty {
                Text("还没有关注作者").font(.headline)
                Button("选择想关注的人") { showDirectory = true }.buttonStyle(.bordered)
            } else if matching.isEmpty {
                Text(following ? "已关注中没有匹配的作者" : "没有匹配的作者")
                Button("显示全部作者") { following = false; query = ""; showDirectory = true }
            } else if people.enabled {
                let live = matching.filter { !people.data.blocked.contains($0.id) }.flatMap(\.subscriptions)
                    .filter { people.canOpen($0.source) && scope.includes($0.source.kind) }
                if live.isEmpty { Text("所选范围尚未接入自动来源，或作者已屏蔽。") }
                else if live.contains(where: { people.data.results[$0.id]?.success == nil || people.data.results[$0.id]?.problem != nil }) {
                    Text("仍有来源未成功更新，当前没有可用缓存。")
                } else { Text(scope == .full ? "当前范围没有缓存的镜像动态。" : "本轮来源中没有符合筛选的 AI 内容。") }
                if people.mirrorEnabled && scope != .full { Button("查看 X 镜像近期动态，含短帖") { scope = .full } }
                Button("查看来源和权限") { showStatus = true }
            }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 30)
    }

    private func postCard(_ post: AuthorPost, _ author: ReaderAuthor, _ source: AuthorSource) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            AuthorRow(author: author, people: people, subtitle: source.label) { person = author }
            let social = post.platform.social
            if post.platform == .mirror {
                Text(verbatim: post.mirrorBody).lineSpacing(4).lineLimit(5).fixedSize(horizontal: false, vertical: true)
                Text(post.mirrorCaption + " · " + post.stamp).font(.caption).foregroundStyle(.secondary)
                Button { reading = post } label: {
                    Label(post.text.isEmpty ? "查看出处" : "全文、翻译与摘要", systemImage: "text.alignleft")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 32)
                }.accessibilityIdentifier("mirror.read")
            } else {
                Text(verbatim: post.text).font(social ? .body : .headline).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                Text((social ? "社交原帖 · 原文片段" : "署名文章 · 原标题") + "  ·  " + post.stamp)
                    .font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                if post.platform == .mirror {
                    MirrorLinks(post: post, people: people)
                } else if people.canOpen(source) {
                    Link(destination: post.link) {
                        Label(social ? "查看原帖" : "阅读原文", systemImage: "arrow.up.right")
                            .font(.subheadline.weight(.semibold)).frame(minHeight: 36)
                    }.accessibilityIdentifier(social ? "authors.original.social" : "authors.original.article")
                } else { Label("联网关闭", systemImage: "lock").font(.caption) }
                Spacer()
                Menu {
                    Button("出处与标识") { reporting = post }
                    Button("隐藏这条内容") { people.hide(post) }
                    Button("屏蔽这位作者", role: .destructive) { people.block(author.id) }
                    Button("举报或反馈", role: .destructive) { reporting = post }
                } label: { Image(systemName: "ellipsis").frame(width: 42, height: 36) }
                    .accessibilityLabel("出处和更多操作").accessibilityIdentifier("authors.more")
            }
        }.padding(.horizontal, 15).padding(.top, 14).padding(.bottom, 7)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

struct AuthorRow: View {
    @Environment(\.dynamicTypeSize) private var size
    let author: ReaderAuthor
    @ObservedObject var people: PeopleStore
    var subtitle: String?
    let open: () -> Void

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Button(action: open) {
                HStack(spacing: 10) {
                    if !size.isAccessibilitySize {
                        Text(author.initials).font(.system(.subheadline, design: .rounded, weight: .bold))
                            .foregroundStyle(Color.jade).frame(width: 40, height: 40)
                            .background(Color.jade.opacity(0.1), in: Circle())
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(author.name).font(.subheadline.bold())
                        Text(subtitle ?? author.role).font(.caption).foregroundStyle(.secondary)
                        if subtitle == nil {
                            let label = author.subscriptions.isEmpty ?
                                (author.sources.contains { $0.kind.requiresGrant } ? "需授权 · 仅主页" : "仅主页") :
                                (author.subscriptions.contains { people.canOpen($0.source) } ? "已接入" : "可开启订阅")
                            Text(people.data.blocked.contains(author.id) ? "已屏蔽" : label)
                                .foregroundStyle(Color.jade).font(.caption2.bold())
                        }
                    }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("author." + author.id)
            let selected = people.data.followed.contains(author.id)
            Button(selected ? "已关注" : "＋ 关注") { people.follow(author.id) }
                .font(.footnote.bold()).buttonStyle(.bordered).buttonBorderShape(.capsule)
                .tint(selected ? Color.secondary : Color.jade).fixedSize()
                .disabled(people.data.blocked.contains(author.id))
                .accessibilityIdentifier("follow." + author.id).accessibilityValue(selected ? "已关注" : "未关注")
        }
    }
}
