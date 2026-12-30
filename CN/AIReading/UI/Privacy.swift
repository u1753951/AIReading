import SwiftUI

struct ConsentView: View {
    @State private var catalog = false
    @EnvironmentObject private var store: ReadingStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image("Mark").resizable().frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    Text("AI 拾读·国区").font(.largeTitle.bold())
                    Text("选择阅读方式").font(.title2.bold())
                    Label("六个中文作者订阅", systemImage: "person.2").font(.headline)
                    Text("按标题筛选 AI 文章，保留原题、日期和出处。关注与清单仅在本机处理。")
                    Text(store.people.channels.map(\.source.label).joined(separator: "、")).font(.caption).foregroundStyle(.secondary)
                    Toggle("同时订阅境外论文和讲座", isOn: $catalog).accessibilityIdentifier("consent.catalog")
                    Text("选中后访问 Crossref 和 DataCite。Crossref 保存 IP 和请求日志三个月。原站可用性取决于网络。").font(.footnote).foregroundStyle(.secondary)
                    Text("同意后，本机将直接访问所列来源，包括系统安排的后台刷新。站点和分发服务可能在境外处理 IP、请求时间与路径并保存日志。可在设置中撤回。")
                    Label("离线体验", systemImage: "book").font(.headline)
                    Text("无需联网即可阅读六篇手册、播放两节原创中文微课、整理清单。免费，无广告和内购，不接入外部 AI。")
                    NavigationLink("隐私政策与数据管理") { PrivacyView() }
                        .accessibilityIdentifier("consent.policy")
                    if let issue = store.storageIssue {
                        Text(issue).font(.footnote).foregroundStyle(.orange)
                    }
                }.frame(maxWidth: 540, alignment: .leading)
                    .padding(24).lineSpacing(4)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button { store.startOnline(catalog: catalog) } label: {
                        Text("同意联网并开启订阅").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).accessibilityIdentifier("consent.online")
                    Button { store.chooseSubscriptions(false) } label: {
                        Text("暂不联网，体验手册与微课").frame(maxWidth: .infinity)
                    }.buttonStyle(.bordered).accessibilityIdentifier("consent.local")
                }.controlSize(.large).frame(maxWidth: 540).padding(.horizontal, 24).padding(.vertical, 10)
                    .frame(maxWidth: .infinity).background(.bar)
            }
        }
    }
}

struct PrivacyView: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var confirmErase = false
    @State private var erasing = false
    @State private var eraseError = false

    var body: some View {
        List {
            Section("AI 拾读·国区 · 版本 1.3") {
                Text("无需注册。本应用没有广告、内购、分析或跨应用追踪组件。搜索、选择关注的作者署名、阅读记录和排序在本机处理。应用不向第三方 AI 服务传输内容。可在「设置 → 兴趣与每日数量」清除兴趣并关闭个性化排序。")
                Text("本机手册可离线使用。启用联网后，内容站点及其服务商可能在其他国家或地区处理请求。")
            }
            Section("在线订阅与外链") {
                Text("经你同意，设备直接向已选来源请求作者订阅、固定题目与日期范围的论文或视频题录，包括 iOS 允许的后台更新。对方可见请求路径、时间、IP 地址和请求头，可能记录日志。Crossref 说明公共接口会记录 IP 与请求，日志在三个月后删除。不会附上本机输入的搜索词、阅读清单或关注名单。")
                ForEach(store.people.channels) { channel in
                    LabeledContent(channel.source.title, value: channel.source.label).font(.footnote)
                }
                ForEach(Source.subscriptions) { source in
                    LabeledContent(source.name, value: source.url?.host ?? "").font(.footnote)
                }
                Text("「设置 → 订阅来源」可停用全部或单个来源。人物订阅也可在「设置 → 人物订阅与出处」单独关闭。已发出的请求无法撤回。打开 DOI、视频或其他链接会访问外部网站，适用对方隐私政策。外站可能含赞助信息。")
                Link("Crossref 隐私政策", destination: URL(string: "https://www.crossref.org/operations-and-sustainability/privacy/")!)
                Link("DataCite 隐私政策", destination: URL(string: "https://datacite.org/privacy-policy/")!)
            }
            Section("保留与删除") {
                Text("作者源每个最多缓存 40 条标题和链接。资料存于本应用容器，可能包含在系统备份中。清单整理时清理超过 60 天且没有保留标记的普通条目。阅读、收藏、去重记录、关注和设置可保留到主动清除。")
                Text("清除将重置此版本的阅读资料、偏好和联网选择。系统备份、浏览器记录和外站日志请在对应位置管理，或联系相应服务方。")
                if store.library.subscriptionConsent != nil {
                    Button("清除本机资料", role: .destructive) { confirmErase = true }
                        .disabled(erasing).accessibilityIdentifier("privacy.erase")
                }
                if eraseError { Text("未能完全清除，请解锁并检查可用空间后重试。").foregroundStyle(.orange) }
            }
            Section("支持与隐私反馈") {
                Text("试用期间可通过提供本版本的渠道联系开发者。请勿发送密码或阅读资料。")
                if let url = (Bundle.main.object(forInfoDictionaryKey: "SupportPageURL") as? String)?.https {
                    Link("联系支持", destination: url)
                }
                if let url = (Bundle.main.object(forInfoDictionaryKey: "PrivacyPolicyURL") as? String)?.https {
                    Link("在线隐私政策", destination: url)
                }
            }
        }
        .navigationTitle("隐私政策与数据管理")
        .navigationBarTitleDisplayMode(.inline)
        .alert("清除清单、收藏、阅读记录、关注名单和订阅设置？此操作无法撤销。",
               isPresented: $confirmErase) {
            Button("确认清除", role: .destructive) {
                erasing = true
                Task {
                    defer { erasing = false }
                    do { try await store.eraseLocalData() }
                    catch { eraseError = true }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }
}
