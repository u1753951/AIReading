import SwiftUI
import AVKit

struct StoryView: View {
    @EnvironmentObject private var store: ReadingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    let story: Story
    @State private var playing = false
    @State private var asking = false
    @State private var modelText = ""
    @State private var problem = ""
    @State private var inFlight = false
    @State private var request: Task<Void, Never>?

    private var state: Mark { store.library.mark(story) }
    private var connection: Connection? { store.library.connection }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Cover(story: story, ratio: 1.8, full: true).clipShape(RoundedRectangle(cornerRadius: 18))
                    Text(story.title).font(.title2.bold()).lineSpacing(3).textSelection(.enabled)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(story.author == story.source.name ? story.channel : (story.source == .bili ? "哔哩哔哩 · " + story.author : story.source.name + " · " + story.author))
                            .font(.subheadline.weight(.medium))
                        if story.isLocal { Text("随附文章 · 本机可读").font(.caption).foregroundStyle(.secondary) }
                        else { Text((story.indexOnly ? "索引标注  " : "发布于  ") + story.published.display("yyyy 年 M 月 d 日  HH:mm  Z"))
                            .font(.caption).foregroundStyle(.secondary) }
                    }
                    actions
                    if story.media != nil && store.library.subscriptionsActive {
                        Button { playing = true } label: {
                            Label("在应用内播放视频", systemImage: "play.circle.fill").frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).accessibilityIdentifier("detail.play")
                        Text("直接播放节目源提供的高清 MP4，可能使用大量流量。").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Link("节目来源 TWiT.tv", destination: URL(string: "https://twit.tv/")!)
                            Link("CC BY-NC-ND 4.0", destination: URL(string: "https://twit.tv/about/license")!)
                        }.font(.caption)
                    }
                    DigestView(story: story, preferences: store.library.preferences)
                    Divider()
                    VStack(alignment: .leading, spacing: 11) {
                        Text(story.basis).font(.headline)
                        Text(story.excerpt.isEmpty ? "来源未提供可用简介，请打开原链接查看。" : story.excerpt)
                            .font(.body).lineSpacing(5).textSelection(.enabled)
                        if story.isVideo {
                            Text("未读取视频画面或字幕。").font(.caption).foregroundStyle(.secondary)
                        }
                        if store.library.subscriptionsActive, let index = story.indexPage {
                            Link("发现于 BestBlogs 视频索引 ↗", destination: index).font(.caption)
                        }
                    }
                    Divider()
                    assistant
                }.padding(.horizontal, 18).padding(.vertical, 12)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(story.kind.rawValue)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }.accessibilityIdentifier("detail.close")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { store.save(story) } label: {
                        Image(systemName: state.saved == nil ? "bookmark" : "bookmark.fill")
                    }.accessibilityLabel(state.saved == nil ? "收藏" : "取消收藏").accessibilityIdentifier("detail.save")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !story.isLocal && store.library.subscriptionsActive { Link(destination: story.link) {
                    Label(story.isVideo ? (story.source == .bili ? "在 B 站观看" : "打开节目视频") : "阅读原文",
                          systemImage: story.isVideo ? "play.fill" : "arrow.up.right")
                        .font(.headline).frame(maxWidth: .infinity).frame(minHeight: 35)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("detail.direct")
                .padding(.horizontal, 18).padding(.vertical, 8).background(.bar) }
            }
            .alert("发送单条资料至 \(connection?.host ?? "")？", isPresented: $asking) {
                Button("确认发送并生成") { generate() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("模型服务 \(connection?.endpoint ?? "")\n将发送标题、来源、类型、依据、最多 1200 字摘录、生成指令、模型名及已配置的密钥。可能包含作者名或个人信息。对方可见 IP 地址，可能记录、转发或计费。请确认有权分享并了解其隐私政策。")
            }
            .fullScreenCover(isPresented: $playing) {
                if let url = story.media { EpisodePlayer(url: url, page: story.link) }
            }
            .onDisappear { request?.cancel() }
        }
    }

    private var actions: some View {
        let layout = size >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        return layout {
            if state.read == nil {
                Button {
                    store.queue(story, quietly: true)
                } label: {
                    Label(state.inList ? "移出清单" : "加入今日", systemImage: state.inList ? "minus.circle" : "plus.circle")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).accessibilityIdentifier("detail.queue")
                Button { store.later(story, quietly: true) } label: {
                    Label(state.later == nil ? "稍后" : "移出稍后", systemImage: state.later == nil ? "clock" : "clock.fill")
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.bordered).accessibilityIdentifier("detail.later")
            }
            Button { store.read(story) } label: {
                Label(state.read != nil ? "重新加入今日待阅" : story.isVideo ? "已看完" : "标为已读",
                      systemImage: state.read == nil ? "checkmark.circle" : "arrow.counterclockwise")
                    .frame(maxWidth: .infinity)
            }.buttonStyle(.bordered).accessibilityIdentifier("detail.read")
        }.font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.78)
    }

    private var assistant: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("模型导读", systemImage: "sparkles").font(.headline)
            if story.indexOnly || story.excerpt.isEmpty {
                Text("缺少原始简介，无法生成有依据的导读。").font(.footnote).foregroundStyle(.secondary)
            } else {
                LocalModelsView(story: story)
            }
            if !story.indexOnly, !story.excerpt.isEmpty, store.library.subscriptionsActive, let connection {
                if !modelText.isEmpty {
                    Text("AI 生成 · 请核对原文").font(.caption.bold()).foregroundStyle(Color.jade)
                    Text(verbatim: modelText).lineSpacing(4).textSelection(.enabled)
                    Text("由 \(connection.model) 基于\(story.basis)生成，可能有误。请以原文或原视频为准。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !problem.isEmpty { Text(problem + " 仍可查看来源摘录和本机整理。").font(.footnote).foregroundStyle(.secondary) }
                Button(inFlight ? "生成中…" : "生成中文导读") { asking = true }.accessibilityIdentifier("model.generate")
                    .buttonStyle(.bordered).disabled(inFlight)
                Text("按需发送到 \(connection.host)，不会上传整份清单。").font(.caption).foregroundStyle(.secondary)
            } else if !story.indexOnly, !story.excerpt.isEmpty {
                Text("也可在设置中启用兼容的 HTTPS 模型服务。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }.padding(.bottom)
    }

    private func generate() {
        guard store.library.subscriptionsActive, let connection else { return }
        inFlight = true; problem = ""
        request = Task {
            defer { inFlight = false }
            do {
                let key = try Vault.read(connection.endpoint)
                let text = try await ChatService().send(connection, token: key, item: story)
                if !Task.isCancelled { modelText = text }
            } catch {
                if !Task.isCancelled { problem = AssistantError.message(error) }
            }
        }
    }
}

struct EpisodePlayer: View {
    @Environment(\.dismiss) private var dismiss
    let url: URL
    let page: URL
    @State private var player: AVPlayer?
    @State private var attempt = 0
    @State private var failure = false
    @State private var preparing = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black
                if failure {
                    VStack(spacing: 18) {
                        Image(systemName: "play.slash").font(.largeTitle)
                        Text("视频连接超时或暂时无法播放").font(.headline)
                        Button("重新连接") { attempt += 1 }.buttonStyle(.borderedProminent)
                        Link("打开原节目页 ↗", destination: page).foregroundStyle(.white).underline()
                    }.foregroundStyle(.white)
                } else if let player {
                    VideoPlayer(player: player)
                    if preparing {
                        VStack(spacing: 12) {
                            ProgressView().tint(.white)
                            Text("正在读取高清节目信息…")
                            Text("网络较慢时，可从左上角打开节目页。").font(.caption)
                        }.foregroundStyle(.white).allowsHitTesting(false)
                    }
                } else {
                    ProgressView("正在连接视频源…").tint(.white).foregroundStyle(.white)
                }
            }
            .task(id: attempt) {
                failure = false
                do {
                    let target = try await EpisodeSource.resolve(url)
                    try Task.checkCancellation()
                    let episode = AVPlayer(url: target)
                    preparing = true
                    player = episode
                    episode.play()
                    // Long HD files may put megabytes of track metadata at the end.
                    // Allow time for the byte-range fetch; never time out a paused viewer.
                    for _ in 0..<420 {
                        try await Task.sleep(for: .milliseconds(250))
                        if episode.currentItem?.status == .failed { break }
                        if episode.currentItem?.status == .readyToPlay { preparing = false; return }
                    }
                    episode.pause()
                    player = nil
                    failure = true
                } catch {
                    if !Task.isCancelled { failure = true }
                }
            }
            .onDisappear { player?.pause(); player = nil }
            .navigationTitle("视频播放").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .cancellationAction) { Link("节目页", destination: page) }
            }
        }
    }
}
