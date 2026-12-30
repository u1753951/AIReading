import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject private var store: ReadingStore
    @Environment(\.dynamicTypeSize) private var size
    @State private var filter: Medium?
    @State private var showingPeople = ProcessInfo.processInfo.arguments.contains("-OpenPeople")
    @State private var authorSearch = ""
    @State private var showStatus = false
    @State private var search = ""
    @State private var searching = false
    @FocusState private var focus: Bool
    @State private var atTop = true
    @State private var dragStartedAtTop: Bool?
    @State private var releaseToRefresh = false
    @GestureState private var dragging = false

    private var items: [Story] {
        let term = search.trimmed
        return store.discovery.filter { item in
            (filter == nil || item.kind == filter) && (term.isEmpty || item.matchText.localizedCaseInsensitiveContains(term))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                header
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) { categories }.fixedSize(horizontal: true, vertical: false)
                    HStack(spacing: 12) { categories }.dynamicTypeSize(...DynamicTypeSize.xLarge)
                }.frame(maxWidth: .infinity, alignment: .leading)
                if !showingPeople && (size.isAccessibilitySize || searching) { status }
            }
            .padding(.horizontal, 19).padding(.top, 6).padding(.bottom, 2)
            .background(Color.card)
            if showingPeople {
                PeopleFeedView(people: store.people, query: $authorSearch)
            } else {
                newsFeed
            }
        }
        .background(Color.paper)
        .sheet(isPresented: $showStatus) { SyncView() }
    }

    private var newsFeed: some View {
            ScrollViewReader { reader in
                ScrollView {
                    Color.clear.frame(height: 1).id("top")
                        .background(GeometryReader { geo in
                            Color.clear.preference(key: FeedTop.self, value: geo.frame(in: .named("feed")).minY)
                        })
                    let filtered = items
                    if !filtered.isEmpty {
                        Waterfall(items: filtered, single: size.isAccessibilitySize)
                    } else if store.refreshing {
                        VStack(spacing: 14) {
                            ProgressView().controlSize(.large)
                            Text("正在获取\(filter?.rawValue ?? "最新内容")…").font(.subheadline).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity).padding(.top, 136)
                    } else {
                        empty
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.always, axes: .vertical)
                .coordinateSpace(name: "feed")
                .onPreferenceChange(FeedTop.self) { y in atTop = y >= -2 }
                .simultaneousGesture(pullGesture)
                .onChange(of: dragging) { _, active in
                    if !active { dragStartedAtTop = nil; releaseToRefresh = false }
                }
                .overlay(alignment: .top) {
                    if releaseToRefresh {
                        Label("松开刷新", systemImage: "arrow.down")
                            .font(.caption.weight(.medium)).padding(.horizontal, 13).padding(.vertical, 8)
                            .background(.regularMaterial, in: Capsule()).padding(.top, 9)
                            .allowsHitTesting(false)
                    }
                }
                .accessibilityAction(named: "刷新订阅") { Task { await store.refresh(origin: .discover) } }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: filter) { _, _ in reader.scrollTo("top", anchor: .top) }
                .onChange(of: search) { _, _ in reader.scrollTo("top", anchor: .top) }
            }
    }

    // Start only at the top. Observing the drag alongside the ScrollView preserves
    // normal scrolling and card taps, including the gap between the two columns.
    private var pullGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { drag in
                if dragStartedAtTop == nil { dragStartedAtTop = atTop && drag.translation.height > 0 }
                let farEnough = drag.translation.height > 110 && drag.translation.height > abs(drag.translation.width)
                releaseToRefresh = dragStartedAtTop == true && farEnough && !store.refreshing
            }
            .onEnded { drag in
                if releaseToRefresh && drag.translation.height > 110 {
                    Task { await store.refresh(origin: .discover) }
                }
                releaseToRefresh = false
                dragStartedAtTop = nil
            }
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 10) {
            if searching {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(showingPeople ? "姓名、别名或机构" : "搜索标题、来源或简介", text: showingPeople ? $authorSearch : $search).accessibilityIdentifier("discover.search").focused($focus)
                        .submitLabel(.search).autocorrectionDisabled()
                    if !(showingPeople ? authorSearch : search).isEmpty {
                        Button { if showingPeople { authorSearch = "" } else { search = "" } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .accessibilityLabel("清除搜索")
                    }
                }.padding(.horizontal, 11).frame(minHeight: 40).background(Color.paper, in: Capsule())
                Button("取消") { focus = false; searching = false; search = ""; authorSearch = "" }
            } else {
                Image("Mark").resizable().frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Text("AI 拾读").font(.system(.title2, design: .rounded, weight: .bold)).tracking(-0.6)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if !size.isAccessibilitySize {
                    if showingPeople {
                        Text(Date.now.display("M月d日 EEE")).font(.footnote).foregroundStyle(.secondary)
                    } else { status }
                }
                Button { searching = true; focus = true } label: {
                    Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium))
                        .foregroundStyle(.primary).frame(width: 39, height: 40)
                        .background(Color.paper, in: Circle())
                }
                .buttonStyle(.plain).accessibilityLabel("搜索").accessibilityIdentifier("search")
            }
        }.frame(minHeight: 42)
    }

    @ViewBuilder private var categories: some View {
        category(nil)
        category(.news)
        category(.video)
        category(nil, authors: true)
    }

    private func category(_ value: Medium?, authors: Bool = false) -> some View {
        let active = authors ? showingPeople : !showingPeople && filter == value
        let title = authors ? "人物动态" : value?.rawValue ?? "全部"
        return Button {
            if authors != showingPeople { focus = false; searching = false; authorSearch = "" }
            showingPeople = authors
            filter = value
        } label: {
            Text(title).font(.body.weight(active ? .bold : .medium)).lineLimit(1)
                .foregroundStyle(active ? Color.primary : .secondary)
                .padding(.bottom, 11).padding(.top, 5)
                .overlay(alignment: .bottom) {
                    Capsule().fill(active ? Color.jade : Color.clear).frame(width: 26, height: 3.5)
                }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("filter." + title)
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var status: some View {
        Button { showStatus = true } label: {
            HStack(spacing: 5) {
                if store.refreshing { ProgressView().controlSize(.mini) }
                else { Circle().fill(store.notices > 0 ? .orange : Color.jade).frame(width: 6, height: 6) }
                Text(store.statusTitle).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium))
            }.foregroundStyle(.secondary).frame(minHeight: 34).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(store.refreshing ? "sync.busy" : "sync.details")
            .accessibilityValue(store.library.lastAttempt?.display("上次检查 HH:mm:ss") ?? "尚未更新")
    }

    @ViewBuilder private var empty: some View {
        if !search.trimmed.isEmpty {
            EmptyMessage(symbol: "magnifyingglass", title: "没找到匹配内容", subtitle: "换一个关键词或切换内容类型。")
        } else if !store.library.subscriptionsActive || !store.library.preferences.enabled.contains(where: { filter == nil || filter == $0.medium }) {
            EmptyMessage(symbol: "antenna.radiowaves.left.and.right", title: "尚未开启相关订阅", subtitle: "在设置里选择想看的资讯或视频来源。")
        } else {
            EmptyMessage(symbol: "arrow.clockwise", title: store.failures > 0 ? "暂未获取到内容" : "还没有新内容",
                         subtitle: "下拉可重新检查，也可以查看各订阅源的状态。")
            Button("查看更新详情") { showStatus = true }.buttonStyle(.bordered)
        }
    }
}

private struct FeedTop: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct Waterfall: View {
    struct Tile: Identifiable {
        let item: Story
        var id: String { item.id }
        let ratio: CGFloat
        var height: Double {
            let units = item.title.unicodeScalars.reduce(0.0) { $0 + ($1.isASCII ? 0.53 : 1) }
            return 175 / ratio + 67 + min(4, ceil(units / 9)) * 21
        }
    }

    let items: [Story]
    let single: Bool
    private var columns: [[Tile]] {
        var result = Array(repeating: [Tile](), count: single ? 1 : 2)
        var heights = [0.0, 0.0]
        let ratios: [CGFloat] = [1.31, 1.46, 1.29, 1.12, 1.55, 1.18, 1.34]
        for (i, story) in items.enumerated() {
            let idx = single || heights[0] <= heights[1] ? 0 : 1
            let ratio = story.isVideo ? (i.isMultiple(of: 2) ? 1.68 : 1.76) : ratios[i % ratios.count]
            let tile = Tile(item: story, ratio: ratio)
            heights[idx] += tile.height
            result[idx].append(tile)
        }
        return result
    }

    var body: some View {
        let tiles = columns
        HStack(alignment: .top, spacing: 10) {
            ForEach(tiles.indices, id: \.self) { column in
                LazyVStack(spacing: 11) {
                    ForEach(tiles[column]) { tile in
                        StoryCard(story: tile.item, ratio: tile.ratio)
                    }
                }.frame(maxWidth: .infinity)
            }
        }.padding(.horizontal, 11).padding(.bottom, 18)
    }
}

struct StoryCard: View {
    @EnvironmentObject private var store: ReadingStore
    let story: Story
    let ratio: CGFloat
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let state = store.library.mark(story)
        VStack(spacing: 0) {
            Button { store.selection = story } label: {
                VStack(spacing: 0) {
                    Cover(story: story, ratio: ratio)
                        .overlay(alignment: .topLeading) {
                            if state.read != nil || state.later != nil {
                                Text(state.later != nil ? "稍后" : story.isVideo ? "看完" : "已读").font(.caption2.weight(.medium))
                                    .padding(.horizontal, 7).padding(.vertical, 4)
                                    .background(.thinMaterial, in: Capsule()).padding(8)
                            }
                        }
                    Text(story.title)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundStyle(state.read != nil ? Color.secondary : .primary)
                        .lineSpacing(2).lineLimit(size.isAccessibilitySize ? nil : 4).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 9).padding(.horizontal, 10)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("\(story.kind.rawValue)，\(story.title)，\(story.channel)，\(story.isLocal ? "随附文章" : story.published.display("M 月 d 日 HH:mm"))")
                .accessibilityIdentifier("story.card")
                .contextMenu {
                    if state.read == nil {
                        Button { store.later(story) } label: {
                            Label(state.later == nil ? "移到稍后" : "移出稍后", systemImage: "clock")
                        }
                    }
                    Button { store.save(story) } label: {
                        Label(state.saved == nil ? "收藏" : "取消收藏", systemImage: "bookmark")
                    }
                    Button { store.read(story) } label: {
                        Label(state.read != nil ? "重新加入今日待阅" : story.isVideo ? "标为看完" : "标为已读", systemImage: "checkmark.circle")
                    }
                }
            HStack(spacing: 0) {
                Button { store.selection = story } label: {
                    HStack(spacing: 7) {
                        if !size.isAccessibilitySize { SourceMark(source: story.source) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(story.channel).font(.caption.weight(.medium)).foregroundStyle(Color.primary.opacity(0.75)).lineLimit(1)
                            Text(story.bylineDate).font(.caption2.monospacedDigit()).foregroundStyle(Color.primary.opacity(0.61)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }.padding(.leading, 10).frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHidden(true)
                QueueButton(story: story).padding(.trailing, 1)
            }.padding(.top, 3).padding(.bottom, 3)
        }
        .background(Color.card, in: RoundedRectangle(cornerRadius: 15))
        .clipShape(RoundedRectangle(cornerRadius: 15))
        .shadow(color: .black.opacity(0.035), radius: 4, x: 0, y: 2)
        .accessibilityElement(children: .contain)
    }
}
