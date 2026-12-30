import SwiftUI

struct StoryView: View {
    @EnvironmentObject private var store: ReadingStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    let story: Story
    private var state: Mark { store.library.mark(story) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if story.source == .workshop { WorkshopPlayer(story: story) }
                    else { Cover(story: story, ratio: 1.8, full: true).clipShape(RoundedRectangle(cornerRadius: 18)) }
                    Text(story.title).font(.title2.bold()).lineSpacing(3).textSelection(.enabled)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(story.videoDOI != nil ? "DataCite · " + story.channel : story.journal ?? story.channel)
                            .font(.subheadline.weight(.medium))
                        if story.isLocal { Text(story.isVideo ? "原创动画 · 32 秒 · 无声字幕" : "随附文章 · 本机可读").font(.caption).foregroundStyle(.secondary) }
                        else { Text(story.videoYear.map { "\($0) 年 · 题录出版年" } ?? story.published.display("yyyy 年 M 月 d 日"))
                            .font(.caption).foregroundStyle(.secondary) }
                    }
                    actions
                    if story.isLocal {
                        DigestView(story: story, preferences: store.library.preferences)
                        Divider()
                        Text(story.basis).font(.headline)
                        Text(story.excerpt).lineSpacing(5).textSelection(.enabled)
                    } else if story.source == .column {
                        Text(story.excerpt).font(.subheadline).foregroundStyle(.secondary)
                        Text(story.link.absoluteString).font(.footnote).textSelection(.enabled)
                        if let source = store.people.channels.map(\.source).first(where: { $0.page.host == story.link.host }), store.canOpen(story) {
                            Link(source.licenseName + " · 原题未改写", destination: source.licenseURL)
                        }
                    } else if story.isVideo {
                        Divider()
                        Text("TIB AV-Portal").font(.headline)
                        if story.bundledReference == true {
                            Text("随附题录 · 2026 年 12 月核对，尚未在线更新。")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if let doi = story.videoDOI {
                            Text("DOI " + doi).font(.callout.monospaced()).textSelection(.enabled)
                                .accessibilityIdentifier("detail.videoDOI")
                        }
                        Text("题录来自 DataCite。完整视频、创作者署名和使用许可请在原站查看。视频语言与可用性取决于原站，清单按每条 15 分钟预留。")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Divider()
                        Text("Crossref 论文题录").font(.headline)
                        Text(story.link.absoluteString).font(.callout.monospaced()).textSelection(.enabled)
                            .accessibilityIdentifier("detail.doi")
                        Text("点击底部链接前往出版方。部分论文可能仅提供摘要。")
                            .font(.footnote).foregroundStyle(.secondary)
                        if !story.authors.isEmpty { Text(story.authors.joined(separator: " · ")).font(.footnote) }
                    }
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
                if store.canOpen(story) { Link(destination: story.link) {
                    Label(story.isVideo ? "前往 TIB 视频原站" : story.source == .column ? "阅读作者原文" : "通过 DOI 访问原站",
                          systemImage: story.isVideo ? "play.fill" : "arrow.up.right")
                        .font(.headline).frame(maxWidth: .infinity).frame(minHeight: 35)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).accessibilityIdentifier("detail.direct")
                .padding(.horizontal, 18).padding(.vertical, 8).background(.bar) }
            }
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

}
