import SwiftUI

struct SettingsView: View {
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
                    NavigationLink { SyncDetails() } label: {
                        Label("更新与缓存", systemImage: "arrow.triangle.2.circlepath")
                        Spacer()
                        Text(store.statusTitle).foregroundStyle(.secondary).font(.footnote)
                    }.accessibilityIdentifier("settings.updates")
                } footer: {
                    Text("开启订阅后，启动和跨日自动更新。停留在前台时每小时补刷，失败后约 10 分钟重试。发现和清单都可下拉刷新，后台更新由 iOS 酌情安排。")
                }
                Section {
                    NavigationLink { ModelSettings() } label: {
                        Label("连接 Mac 或模型服务", systemImage: "desktopcomputer")
                        Spacer()
                        Text(store.library.connection == nil ? "关闭" : "已启用").font(.footnote).foregroundStyle(.secondary)
                    }.accessibilityIdentifier("settings.model")
                } header: { Text("智能导读") } footer: {
                    Text("本机排序无需账号或模型。只有主动测试或确认生成单条导读时才会请求模型，可能产生服务费用。")
                }
                Section {
                    NavigationLink { PersonalShelfView(shelf: store.personal, people: store.people) } label: {
                        Label("个人订阅与原链", systemImage: "bookmark.square")
                    }.accessibilityIdentifier("settings.personal")
                    NavigationLink { AuthorPanel(people: store.people, options: true) } label: {
                        Label("人物订阅与屏蔽", systemImage: "person.2")
                    }.accessibilityIdentifier("settings.authors")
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
                            Text("AI 拾读").font(.headline)
                            Text("版本 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")  ·  个人阅读助手").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("发现页的绿色勾表示已在清单，点加号即可加入。订阅更新与封面加载会直接访问内容提供方。清单和偏好保存在本机，打开原文或视频将访问相应平台。内容归原作者所有。")
                }
            }.navigationTitle("设置")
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
                Text("从最近 7 天的资讯和 14 天的视频中选择，内容不足时少选。已读、移到稍后或移除的自动条目仍占当日名额。手动加入不占名额。")
            }
            Section {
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
                Text("匹配标题与简介的主题优先展示。不选则均衡推荐。修改后会重新整理今天的自动清单，保留手动加入和往期记录。")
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
                Text("关闭后，发现页改为本机手册，停止文章、封面、人物和个人订阅请求，禁用原帖链接。你仍可查看清单中的已存条目。")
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
                Text("TWiT 两档为个人播客订阅，直接使用公开 RSS 和原版播放器链接。仅供个人非商业收看。")
                Text("B 站只读取 BestBlogs 官方访客 API 的标题、作者、发布时间和直链。成功后 3 小时内复用，配额用尽时等待重置。无视频详情时不生成导读。")
            }.font(.footnote).foregroundStyle(.secondary)
        }.navigationTitle("订阅来源").navigationBarTitleDisplayMode(.inline)
            .alert("允许联网更新已选来源？", isPresented: $asking) {
                Button("同意联网并开启订阅") { store.chooseSubscriptions(true) }
                Button("取消", role: .cancel) {}
            } message: {
                Text("App 将自动访问已选站点、视频索引、已开启的作者订阅、个人订阅与封面服务，包含系统安排的后台更新。对方会收到 IP 地址、请求时间和内容路径，可能记录日志。")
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
                Text("最近检查指全源检查结束时间，最近成功指任一来源成功返回的时间。发布时间取自各源，统一按手机时区显示（\(TimeZone.current.identifier)）。更新失败会保留上次内容。")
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
                            Text("最新发布  " + recent.display("yyyy-MM-dd HH:mm")).font(.caption).foregroundStyle(.secondary)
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

struct ModelSettings: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var endpoint = ""
    @State private var model = ""
    @State private var token = ""
    @State private var clearKey = false
    @State private var testing = false
    @State private var pendingTest: Connection?
    @State private var message = ""
    @State private var testTask: Task<Void, Never>?
    @FocusState private var editing: Bool

    private var active: Connection? { store.library.connection }
    private var proposed: Connection { Connection(endpoint: endpoint.trimmed, model: model.trimmed) }
    var body: some View {
        Form {
            Section {
                LabeledContent("状态", value: active == nil ? "未启用" : "已启用 · \(active?.host ?? "")")
                TextField("https://主机/v1/chat/completions", text: $endpoint, axis: .vertical)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($editing).accessibilityIdentifier("model.url")
                TextField("模型名称", text: $model).textInputAutocapitalization(.never)
                    .autocorrectionDisabled().focused($editing).accessibilityIdentifier("model.name")
                SecureField("API 密钥（可选）", text: $token).textContentType(.none)
                    .focused($editing).accessibilityIdentifier("model.secret")
                if active?.endpoint == proposed.endpoint && token.isEmpty {
                    Toggle("保存时清除已有密钥", isOn: $clearKey)
                }
                Button(active == nil ? "保存并启用" : "保存设置") { save() }
                    .disabled(testing).accessibilityIdentifier("model.enable")
                if let active {
                    Button(testing ? "正在测试…" : "测试连接") { pendingTest = active }
                        .accessibilityIdentifier("model.test")
                        .disabled(!store.library.subscriptionsActive || testing || active != proposed || !token.isEmpty || clearKey)
                    Button("停用并删除密钥", role: .destructive) { disconnect(active) }
                }
                if !message.isEmpty { Text(message).font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("兼容 Chat Completions 的 HTTPS 服务") } footer: {
                Text("保存不发起请求。密钥只存本机钥匙串，同地址留空则保留，更换地址不会沿用。测试仅发送固定测试语句、模型名和必要的认证信息，可能产生费用。")
            }
            Section("连接 Mac") {
                Text("让 Mac 和 iPhone 连接同一可信网络。在 Mac 上使用已授权、提供兼容接口的服务，填写手机能访问且证书受信任的完整 HTTPS 地址。真机上的 localhost 指向手机自身。")
                Text("桌面智能体如未提供接口，需要自行配置只读的模型桥接服务。请关闭服务端工具、文件与命令权限。应用不会扫描设备或启动监听。")
            }.font(.footnote)
            Section("隐私与内容范围") {
                Text("仅在详情页确认后发送该条标题、来源、类型、依据和最多 1200 字摘录。清单、偏好、视频和整篇网页不会发给模型。接口服务商可能记录请求，请先确认其隐私政策。")
            }.font(.footnote)
        }
        .navigationTitle("模型连接").navigationBarTitleDisplayMode(.inline)
        .alert("允许向所选模型服务发送测试请求？",
                            isPresented: Binding(get: { pendingTest != nil }, set: { if !$0 { pendingTest = nil } }),
                            presenting: pendingTest) { target in
            Button("同意并测试") {
                guard store.library.subscriptionsActive, active == target, proposed == target else { return }
                test(target)
            }
            Button("取消", role: .cancel) {}
        } message: { target in
            Text("服务地址 \(target.endpoint)\n模型 \(target.model)\n发送固定测试语句、模型名和已配置的密钥。对方可见 IP 地址，可能记录或转发请求并计费。不会发送阅读内容。")
        }
        .onAppear { endpoint = active?.endpoint ?? ""; model = active?.model ?? "" }
        .onDisappear { testTask?.cancel(); token = "" }
    }

    private func save() {
        editing = false
        do {
            let new = proposed
            _ = try new.validated()
            if !token.isEmpty || clearKey || active?.endpoint != new.endpoint {
                try Vault.store(token, account: new.endpoint)
            }
            if let old = active, old.endpoint != new.endpoint { try Vault.erase(old.endpoint) }
            store.setConnection(new)
            token = ""; clearKey = false
            message = "已启用。可点测试连接确认服务是否可用。"
        } catch { message = AssistantError.message(error) }
    }

    private func disconnect(_ connection: Connection) {
        testTask?.cancel()
        do {
            try Vault.erase(connection.endpoint)
            store.setConnection(nil)
            token = ""; clearKey = false
            message = "已停用并清除密钥。"
        } catch { message = AssistantError.message(error) }
    }

    private func test(_ connection: Connection) {
        testing = true; message = ""
        testTask = Task {
            defer { testing = false }
            do {
                let key = try Vault.read(connection.endpoint)
                _ = try await ChatService().send(connection, token: key, item: nil)
                if !Task.isCancelled { message = "已收到有效文本响应。" }
            } catch {
                if !Task.isCancelled { message = AssistantError.message(error) }
            }
        }
    }
}
