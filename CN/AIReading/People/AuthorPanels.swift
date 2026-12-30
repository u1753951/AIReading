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
                    AuthorRow(author: author, people: people, directoryEntry: true) { selected = author }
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
            Section("作者与专栏") {
                Text(author.role)
                ForEach(author.sources) { source in
                    Text(source.title + " · " + source.label)
                    Text(source.attribution)
                    if source.byline == nil {
                        Text("按原站公开的专栏归属整理，订阅未另列每篇执笔人。").font(.footnote).foregroundStyle(.secondary)
                    }
                    if people.canOpen(source) {
                        Link("核对原站署名与许可", destination: source.proof).accessibilityIdentifier("authors.proof")
                        Link("查看订阅文件", destination: source.feed)
                        Link(source.licenseName, destination: source.licenseURL)
                    } else { Text(source.licenseName + " · 联网已关闭") }
                }
                Text("仅索引公开原题、日期与直链，未改写原文。来源未为本应用背书。作品许可与特别声明以原站为准。").font(.footnote)
            }
            Section {
                Button(people.data.followed.contains(author.id) ? "取消关注" : "关注作者") { people.follow(author.id) }
                    .disabled(people.data.blocked.contains(author.id))
                Button(people.data.blocked.contains(author.id) ? "解除屏蔽" : "屏蔽作者") { people.block(author.id) }
            }
        }.navigationTitle(author.name).navigationBarTitleDisplayMode(.inline)
    }
}

struct AuthorPanel: View {
    @EnvironmentObject private var store: ReadingStore
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var people: PeopleStore
    var options = false
    @State private var asking = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("作者文章订阅", isOn: Binding(get: { people.enabled }, set: {
                        if $0 { asking = true } else { store.configureAuthors(false) }
                    })).accessibilityIdentifier("authors.online")
                    if !people.active { Text("请先在「设置 → 订阅来源」打开联网订阅。") }
                    if !people.data.hidden.isEmpty { Button("恢复已隐藏的文章") { people.resetHidden() } }
                } footer: {
                    Text("订阅会访问名录中所有已列站点。按人关注和屏蔽只在本机筛选。关闭后停止更新，缓存仍可查看。")
                }
                Section("核验记录 · 名录 v\(people.directory.version)") {
                    ForEach(people.directory.authors) { author in
                        NavigationLink {
                            AuthorDetails(people: people, author: author)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(author.name).font(.headline)
                                ForEach(author.subscriptions) { channel in
                                    let row = people.data.results[channel.id]
                                    Text(channel.source.label + " · " + channel.source.licenseName).font(.caption)
                                    if let warning = row?.problem { Text(warning).foregroundStyle(.orange).font(.footnote) }
                                    if let date = row?.success, let row {
                                        Text("最近成功 " + date.display("MM/dd HH:mm") + " · 核查 \(row.examined) 条 · 缓存 \(row.posts.count) 条")
                                            .font(.caption).foregroundStyle(.secondary)
                                        if let note = row.note { Text(note).font(.caption).foregroundStyle(.secondary) }
                                    } else { Text("尚无成功记录").font(.footnote).foregroundStyle(.secondary) }
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                Text("仅保留近两年内发现的 AI 相关原题，每个来源最多 40 条。无法核对署名或文章地址的记录会跳过。名单随版本复核更新。").font(.footnote)
            }
            .navigationTitle(options ? "人物订阅" : "人物来源").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() }.accessibilityIdentifier("authors.done") }
            .alert("允许联网更新人物文章？", isPresented: $asking) {
                Button("同意并开启") { store.configureAuthors(true) }.accessibilityIdentifier("authors.accept")
                Button("取消", role: .cancel) {}
            } message: {
                Text("将访问下列订阅站点，含系统允许的后台更新。站点及其分发服务可能在境外处理 IP、请求时间和路径并保留日志。关注与搜索不会上传。\n" + people.channels.map(\.source.label).joined(separator:"、"))
            }
        }
    }
}

struct AuthorReport: View {
    @Environment(\.dismiss) private var dismiss
    let post: AuthorPost
    @ObservedObject var people: PeopleStore
    var body: some View {
        NavigationStack {
            List {
                if let author = people.directory.author(post.authorID), let source = author.sources.first {
                    Section("未改写的原题") {
                        Text(verbatim: post.text)
                        Text(author.name + " · " + source.attribution)
                        Text(post.stamp)
                        Text(post.link.absoluteString).textSelection(.enabled).font(.footnote)
                        if people.enabled {
                            Link("查看原文", destination: post.link)
                            Link(source.licenseName, destination: source.licenseURL)
                        } else { Text(source.licenseName) }
                    }
                    Section("内容管理") {
                        Button("隐藏这条内容") { people.hide(post); dismiss() }
                        Text("如有内容或权利问题，请提供上述地址与时间。请勿分享个人资料、密码或凭据。").font(.footnote)
                    }
                }
            }.navigationTitle("出处与许可").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() } }
        }
    }
}
