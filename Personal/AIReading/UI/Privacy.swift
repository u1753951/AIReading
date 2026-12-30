import SwiftUI

struct ConsentView: View {
    @EnvironmentObject private var store: ReadingStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Image("Mark").resizable().frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    Text("欢迎使用 AI 拾读").font(.largeTitle.bold())
                    Text("选择想读的内容").font(.title2.bold())
                    Label("在线订阅", systemImage: "antenna.radiowaves.left.and.right").font(.headline)
                    Text("开启后，App 会自动向已选站点请求资讯、视频索引、封面和作者网站的署名文章，包括系统允许的后台更新。站点及其分发服务会收到 IP 地址、请求时间和内容路径，可能留存日志。你可以随时在设置中关闭。")
                    Text(Source.subscriptions.map(\.name).joined(separator: "、") + "。B 站索引来自 BestBlogs，英文视频为个人订阅的 TWiT 公开播客，仅供个人非商业收看。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("人物动态将访问公开作者订阅，关注与屏蔽只在本机筛选。社交原帖需另行开启。").font(.footnote)
                    Label("本机手册", systemImage: "book").font(.headline)
                    Text("先读六篇随附文章，体验收藏、清单和按时间整理。无需联网或注册。")
                    Text("远程模型默认关闭。测试连接与生成导读均需单独确认。").foregroundStyle(.secondary).font(.footnote)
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
                    Button { store.chooseSubscriptions(true, includeAuthors: true) } label: {
                        Text("同意联网并开启订阅").frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).accessibilityIdentifier("consent.online")
                    Button { store.chooseSubscriptions(false) } label: {
                        Text("暂不联网，先读本机手册").frame(maxWidth: .infinity)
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
            Section("拾读·个人 · 版本 1.4") {
                Text("无需账号。应用不接入广告、第三方分析或跨应用追踪服务。阅读偏好、搜索、清单和排序在本机处理。")
                Text("应用不运营内容中转服务。网站、视频平台、你选择的模型接口和文件提供方会按各自规则处理收到的数据，可能位于其他地区。")
            }
            Section("在线订阅与播放") {
                Text("开启订阅后，设备会直接访问你启用的资讯站、视频索引、原站详情及图片服务。对方可见请求路径、时间、IP 地址和网络请求头，可能据此了解你请求的内容。")
                ForEach(Source.subscriptions) { source in
                    LabeledContent(source.name, value: source.url?.host ?? "").font(.footnote)
                }
                Text("B 站索引只请求 BestBlogs 官方访客接口，打开原视频才访问哔哩哔哩。点播时设备会连接 TWiT 节目及其分发服务。打开原文或视频链接后，由相应平台或浏览器处理访问。")
                Text("在「设置 → 订阅来源」关闭全部联网订阅或单个来源。已发出的请求无法撤回。已保存的内容仍可查看，联网关闭时禁用原帖、内容外链、点播和远程模型。")
            }
            Section("人物动态与个人订阅") {
                Text("作者名录随版本更新。订阅开启后，将访问所有已启用作者源，不随关注变化。个人订阅访问你指定的 HTTPS 站点。站点可记录 IP 地址、路径和请求时间。社交原帖另需成年确认，不会加载头像、附件，不把原帖或关注名单传给远程模型。")
                ForEach(Array(Set(store.people.directory.channels.compactMap { $0.source.feed?.host })).sorted(), id: \.self) { host in
                    Text(host).font(.caption)
                }
                Text("X 镜像需单独开启，直接访问第三方 nitter.gq 公开作者 RSS。每位作者最多缓存 60 条镜像正文，按最近获取时间展示 24 小时。关闭镜像会删除缓存正文。翻译和摘要只在本机处理。外链分别前往 X 和镜像，受相应站点规则约束。")
                Text("文章仅留标题和原链，Mastodon 短摘保留至下次成功替换。失联时文章最多展示 7 天，社交最多 24 小时。关注、屏蔽和年龄选择可在本机清除。打开原文将访问对应站点。")
            }
            Section("模型与文件") {
                Text("本机摘句与支持设备上的端侧模型均在本机处理。导出文件含一次性编号、标题、来源、类型、依据及最多 1200 字摘录。云盘可能同步文件，请选择可信位置。")
                Text("远程服务由你指定。保存配置不联网。逐次确认后，接口会收到 IP 地址、模型名和已配置的密钥。测试只附固定语句。生成导读还附指令与单条资料，可能包含作者名、原文中的个人信息或链接，不附一次性编号、清单、偏好或视频。")
                Text("接口可能收费、留存或转发请求。发送前请核实服务方、所在地和隐私政策，确保有权分享内容。在「设置 → 连接 Mac 或模型服务」可停用并删除密钥。远程结果仅在当前详情页展示。")
            }
            Section("保留与删除") {
                Text("资料文件保存在本机，可能随系统备份。整理时清理超过 60 天且无需保留的普通订阅条目。阅读标记、去重记录、偏好和服务配置可保留到主动清除。密钥存于本机钥匙串，不经 iCloud 钥匙串同步，卸载前建议先清除。")
                Text("清除会重置本机资料、人物关注和缓存、封面缓存和本应用的模型密钥。导出文件、系统备份、站点或远程服务日志需在对应位置删除，或联系相应服务方。")
                if store.library.subscriptionConsent != nil {
                    Button("清除本机资料与密钥", role: .destructive) { confirmErase = true }
                        .disabled(erasing).accessibilityIdentifier("privacy.erase")
                }
                if eraseError { Text("未能完全清除，请解锁并检查可用空间后重试。").foregroundStyle(.orange) }
            }
            Section("支持与隐私反馈") {
                Text("个人版尚未配置在线支持。可在人物动态的「出处与标识」查看原帖举报方式。请勿发送密钥、密码或阅读资料。")
                if store.library.subscriptionsActive, let url = (Bundle.main.object(forInfoDictionaryKey: "SupportPageURL") as? String)?.https {
                    Link("联系支持", destination: url)
                }
                if store.library.subscriptionsActive, let url = (Bundle.main.object(forInfoDictionaryKey: "PrivacyPolicyURL") as? String)?.https {
                    Link("在线隐私政策", destination: url)
                }
            }
        }
        .navigationTitle("隐私政策与数据管理")
        .navigationBarTitleDisplayMode(.inline)
        .alert("清除清单、收藏、阅读记录、人物关注、订阅设置、封面缓存和模型密钥？此操作无法撤销。",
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
