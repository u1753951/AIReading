import SwiftUI

struct SettingsView: View {
    @State private var showAuthors = false
    @EnvironmentObject private var store: ReadingStore

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { PreferencesView() } label: {
                        Label("兴趣与每日数量", systemImage: "slider.horizontal.3")
                        Spacer()
                        Text("\(store.library.preferences.limit) 条").foregroundStyle(.secondary)
                    }.accessibilityIdentifier("settings.preferences")
                    NavigationLink { SubscriptionView() } label: {
                        Label("订阅来源", systemImage: "dot.radiowaves.left.and.right")
                        Spacer()
                        Text(store.library.subscriptionsActive ? "\(store.library.preferences.enabled.count) 个" : "已关闭").foregroundStyle(.secondary)
                    }.accessibilityIdentifier("settings.sources")
                    Button { showAuthors = true } label: {
                        Label("人物订阅与出处", systemImage: "person.2").foregroundStyle(.primary)
                    }.accessibilityIdentifier("settings.authors")
                    NavigationLink { SyncDetails() } label: {
                        Label("更新与缓存", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        Text(store.statusTitle).foregroundStyle(.secondary).font(.footnote)
                    }.accessibilityIdentifier("settings.updates")
                } footer: {
                    Text("开启订阅后，启动和跨日自动更新。停留在前台时每小时补刷，失败后约 10 分钟重试。发现和清单都可下拉刷新，后台更新由 iOS 酌情安排。")
                }
                Section {
                    NavigationLink { PrivacyView() } label: {
                        Label("隐私政策与数据管理", systemImage: "hand.raised")
                    }.accessibilityIdentifier("settings.privacy")
                }
                Section {
                    HStack(spacing: 12) {
                        Image("Mark").resizable().frame(width: 45, height: 45).clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("AI 拾读·国区").font(.headline)
                            Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")  ·  免费 · 无广告 · 无内购").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("发现页的朱红色勾表示已在清单，点加号即可加入。开启订阅后直接访问内容提供方。清单和偏好保存在本机，打开原文或视频将访问相应平台。内容归原作者所有。")
                }
            }.navigationTitle("设置").sheet(isPresented: $showAuthors) { AuthorPanel(people: store.people, options: true) }
        }
    }
}

struct PreferencesView: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var confirmReplan = false
    private var prefs: Preferences { store.library.preferences }
    var body: some View {
        Form {
            Section {
                Stepper("每日精选 \(prefs.limit) 条", value: Binding(get: { prefs.limit }, set: { count in
                    var new = prefs; new.limit = count; store.update(new)
                }), in: 3...15)
            } footer: {
                Text("自动清单从近 45 天的作者文章、近 7 天的论文、14 天内首次收录的讲座及可见的本机内容中选择。已读、移到稍后或移除的自动条目仍占当日名额。手动加入不占名额。")
            }
            Section {
                Button("清除兴趣，关闭个性化排序") {
                    var new = prefs
                    new.topics.removeAll()
                    store.update(new)
                }.disabled(prefs.topics.isEmpty).accessibilityIdentifier("topics.clear")
                ForEach(Topic.allCases) { topic in
                    Button {
                        var new = prefs
                        if !new.topics.insert(topic).inserted { new.topics.remove(topic) }
                        store.update(new)
                    } label: {
                        HStack {
                            Text(topic.rawValue).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: prefs.topics.contains(topic) ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(prefs.topics.contains(topic) ? Color.jade : Color.secondary)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityValue(prefs.topics.contains(topic) ? "已选" : "未选")
                    .accessibilityIdentifier("topic." + topic.rawValue)
                }
            } header: { Text("关注的主题") } footer: {
                Text("匹配标题或手册正文的主题优先展示。清除后只按通用规则排序。再次选择主题可重新开启。修改后会重新整理今天的自动清单，保留手动加入和往期记录。")
            }
            Section {
                Button("重新精选今日待阅") { confirmReplan = true }
                    .accessibilityIdentifier("replan.today")
            } footer: {
                Text("刷新只会补足未分配的名额。更改兴趣、数量、来源或主动重新精选，才会替换今日未处理的自动条目。")
            }
        }.navigationTitle("阅读偏好").navigationBarTitleDisplayMode(.inline)
            .confirmationDialog("按当前偏好重新选择今日自动条目？", isPresented: $confirmReplan, titleVisibility: .visible) {
                Button("重新精选") { store.reselectToday() }
            } message: { Text("保留手动加入、往期、已读、稍后和收藏记录。") }
    }
}

struct SubscriptionView: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var asking = false
    var body: some View {
        Form {
            Section {
                Toggle("联网订阅", isOn: Binding(
                    get: { store.library.subscriptionsActive },
                    set: { enabled in
                        if enabled { asking = true } else { store.chooseSubscriptions(false) }
                    })).accessibilityIdentifier("sources.online")
            } footer: {
                Text("关闭后停止所有订阅，保留本机手册和微课。重新联网后需单独启用人物订阅。你仍可查看清单中的已存条目。")
            }
            ForEach(Medium.allCases, id: \.self) { medium in
                Section(medium.rawValue) {
                    ForEach(Source.subscriptions.filter { $0.medium == medium }) { source in
                        Toggle(isOn: Binding(
                            get: { !store.library.preferences.disabled.contains(source) },
                            set: { active in
                                var preferences = store.library.preferences
                                if active { preferences.disabled.remove(source) } else { preferences.disabled.insert(source) }
                                store.update(preferences)
                            })) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(source.name)
                                    Text(source.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }.accessibilityIdentifier("source." + source.rawValue)
                    }
                }
            }
            Section {
                Text("关闭后停止更新，发现页和今日自动清单会隐藏相应来源。此前手动加入、往期未读、收藏和已读仍可查看。")
                Text("另有两节本机原创微课。外部视频仅收录核对过的 TIB AV-Portal 视频题录，在线查询结果可能变化。首次连接超时或断网时会标明随附题录。卡片显示出版年，清单按本机首次获取日期选入。详情提供原站链接。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("订阅来源").navigationBarTitleDisplayMode(.inline)
            .alert("允许联网更新已选来源？", isPresented: $asking) {
                Button("同意联网并开启订阅") { store.chooseSubscriptions(true) }
                Button("取消", role: .cancel) {}
            } message: {
                Text("App 将自动访问已选的境外 Crossref 论文目录或 DataCite 视频题录，包含系统安排的后台更新。对方会收到 IP 地址、请求时间和内容路径，可能记录日志。")
            }
    }
}

struct SyncView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SyncDetails()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

struct SyncDetails: View {
    @EnvironmentObject private var store: ReadingStore
    var body: some View {
        let library = store.library
        Form {
            Section {
                if store.refreshing {
                    Label("正在等待订阅结果…", systemImage: "arrow.triangle.2.circlepath")
                } else if store.interrupted {
                    Label("本次检查中断，保留上次记录", systemImage: "exclamationmark.triangle")
                } else if let report = library.lastReport {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(report.origin.title + " · " + report.finished.display("MM-dd HH:mm:ss"))
                            .font(.caption).foregroundStyle(.secondary)
                        Text(report.message).font(.subheadline.weight(.semibold))
                            .foregroundStyle(report.failed + report.incomplete > 0 ? Color.orange : Color.jade)
                            .accessibilityIdentifier("sync.result")
                    }
                }
                LabeledContent("最近成功", value: library.lastSuccess?.display("yyyy-MM-dd HH:mm:ss") ?? "尚未成功")
                LabeledContent("最近检查", value: library.lastAttempt?.display("yyyy-MM-dd HH:mm:ss") ?? "尚未完成")
                LabeledContent("本地内容", value: "\(library.stories.count) 条")
                if !library.subscriptionsActive {
                    NavigationLink("选择联网订阅") { SubscriptionView() }
                }
                Button { Task { await store.refresh(origin: .button) } } label: {
                    Label(store.refreshing ? "正在更新…" : "立即刷新", systemImage: "arrow.clockwise")
                }.disabled(!library.subscriptionsActive || store.refreshing || library.preferences.enabled.isEmpty)
            } footer: {
                Text("本页统计论文与讲座，人物记录见「人物订阅与出处」。最近成功指任一题录源成功返回的时间。论文日期与视频出版年取自题录。收录时间按手机时区显示（\(TimeZone.current.identifier)）。更新失败会保留上次内容。")
            }
            Section(library.subscriptionsActive ? "已开启的来源" : "已选来源 · 联网已关闭") {
                ForEach(library.preferences.enabled) { source in
                    let state = library.statusFor(source)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(source.name).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(state.failed ? "更新失败" : state.lastSuccess == nil ? "待更新" : "\(state.count) 条")
                                .font(.caption).foregroundStyle(state.failed ? Color.orange : .jade)
                        }
                        if let notice = state.notice { Text(notice).font(.caption).foregroundStyle(.orange) }
                        if let last = state.lastSuccess {
                            Text("上次成功  " + last.display("MM-dd HH:mm:ss")).font(.caption).foregroundStyle(.secondary)
                        }
                        if let recent = library.stories.values.filter({ $0.source == source }).map(\.published).max() {
                            Text(source.medium == .video ? "最近收录  " + recent.display("yyyy-MM-dd") : "最新题录  " + recent.display("yyyy-MM-dd")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                LabeledContent("任务注册", value: store.background.registered ? "成功" : "未成功")
                Text(store.background.summary).font(.footnote)
                if let recent = store.background.recent {
                    LabeledContent("本次运行内的后台任务", value: recent).font(.footnote)
                }
            } header: { Text("后台刷新") } footer: {
                Text("展示本次启动后的状态。实际执行由 iOS 决定，受后台 App 刷新、低电量模式和使用习惯等影响。模拟器可能拒绝调度。")
            }
        }.navigationTitle("更新与缓存").navigationBarTitleDisplayMode(.inline)
    }
}
