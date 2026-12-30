import SwiftUI

enum Shelf: String, CaseIterable, Identifiable {
    case today = "今日", later = "稍后", previous = "往期", favorites = "收藏", finished = "已读"
    var id: String { rawValue }

    func stories(_ library: Library) -> [Story] {
        let calendar = Calendar.current
        let all = Array(library.stories.values)
        switch self {
        case .today:
            let items = library.unread.filter { calendar.isDateInToday(library.mark($0).queued!) }
            let manual = items.filter { library.mark($0).autoDay == nil }
                .sorted {
                    let left = library.mark($0), right = library.mark($1)
                    if left.queued != right.queued { return left.queued! > right.queued! }
                    if left.autoRank != right.autoRank { return (left.autoRank ?? -1) < (right.autoRank ?? -1) }
                    return $0.id < $1.id
                }
            let auto = items.filter { library.mark($0).autoDay != nil }
            return manual + auto.sorted {
                let left = library.mark($0).autoRank ?? Int.max
                let right = library.mark($1).autoRank ?? Int.max
                return left == right ? $0.id < $1.id : left < right
            }
        case .later:
            return all.filter { library.mark($0).later != nil }.sorted { library.mark($0).later! > library.mark($1).later! }
        case .previous:
            return library.unread.filter { !calendar.isDateInToday(library.mark($0).queued!) }
                .sorted {
                    let left = library.mark($0), right = library.mark($1)
                    if left.queued != right.queued { return left.queued! > right.queued! }
                    if left.autoRank != right.autoRank { return (left.autoRank ?? -1) < (right.autoRank ?? -1) }
                    return $0.id < $1.id
                }
        case .favorites:
            return all.filter { library.mark($0).saved != nil }.sorted { library.mark($0).saved! > library.mark($1).saved! }
        case .finished:
            return all.filter { library.mark($0).read != nil }.sorted { library.mark($0).read! > library.mark($1).read! }
        }
    }
}

struct ReadingListView: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var shelf = Shelf.today

    var body: some View {
        let entries = shelf.stories(store.library)
        VStack(alignment: .leading, spacing: 0) {
            PageHeading(title: "我的清单", subtitle: store.listStatus)
            Picker("清单分组", selection: $shelf) {
                ForEach(Shelf.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal, 17).padding(.bottom, 12)
            ScrollView {
                if entries.isEmpty {
                    EmptyMessage(symbol: shelf == .favorites ? "bookmark" : "checkmark.circle",
                                 title: emptyTitle, subtitle: emptyDetail)
                } else {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        Text(shelf == .today ? "今日待阅 · \(entries.count) 条" : "\(shelf.rawValue) · \(entries.count) 条")
                            .font(.subheadline.weight(.medium)).foregroundStyle(.secondary).padding(.horizontal, 3)
                        ForEach(entries) { item in
                            let state = store.library.mark(item)
                            VStack(spacing: 11) {
                                MiniStory(item: item)
                                Divider()
                                HStack(spacing: 17) {
                                    Button { store.read(item) } label: {
                                        Label(state.read != nil ? "再读一次" : item.isVideo ? "已看完" : "标已读",
                                              systemImage: state.read != nil ? "arrow.uturn.backward" : "checkmark.circle")
                                            .font(.subheadline.weight(.medium))
                                    }.accessibilityIdentifier("list.read")
                                    Spacer(minLength: 0)
                                    if state.read == nil {
                                        Button { store.later(item) } label: {
                                            Image(systemName: state.later == nil ? "clock" : "clock.fill").frame(width: 32, height: 36)
                                        }.accessibilityLabel(state.later == nil ? "移到稍后" : "移出稍后")
                                            .accessibilityIdentifier("list.later")
                                    }
                                    Button { store.save(item) } label: {
                                        Image(systemName: state.saved == nil ? "bookmark" : "bookmark.fill").frame(width: 36, height: 32)
                                    }.accessibilityLabel(state.saved == nil ? "收藏" : "取消收藏")
                                        .accessibilityIdentifier("list.save")
                                    if state.read == nil {
                                        Button { store.queue(item) } label: {
                                            Image(systemName: state.inList ? "minus.circle" : "plus.circle").frame(width: 32, height: 32)
                                        }.foregroundStyle(state.inList ? Color.secondary : Color.jade)
                                            .accessibilityLabel(state.inList ? "移出清单" : "加入今日")
                                            .accessibilityIdentifier("list.queue")
                                    }
                                }.font(.system(size: 18))
                            }.padding(13).background(Color.card, in: RoundedRectangle(cornerRadius: 17))
                        }
                    }.padding(.horizontal, 15).padding(.vertical, 6)
                }
            }.scrollBounceBehavior(.always, axes: .vertical)
                .refreshable { await store.refreshDiscovery() }
                .id(shelf)
        }.background(Color.paper)
    }
    private var emptyTitle: String {
        switch shelf {
        case .today: return "今日暂无待阅"
        case .later: return "还没有稍后读的内容"
        case .previous: return "没有积压的内容"
        case .favorites: return "还没有收藏"
        case .finished: return "还没有已读记录"
        }
    }
    private var emptyDetail: String {
        switch shelf {
        case .today: return "有新内容时会自动整理。也可以去发现页，点卡片上的加号。"
        case .later: return "轻点时钟，把想留到以后看的内容放在这里。点加号可移到今日。"
        case .previous: return "前几天没读完的资讯和视频会留在这里。"
        case .favorites: return "在详情页轻点书签，留住想回看的内容。"
        case .finished: return "标为已读或已看完的内容会收在这里。"
        }
    }
}

struct PageHeading: View {
    let title: String
    let subtitle: String
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 6)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.trailing).minimumScaleFactor(0.8)
        }.padding(.horizontal, 20).padding(.vertical, 15)
    }
}

struct GuideView: View {
    @EnvironmentObject private var store: ReadingStore
    @State private var minutes = 20
    var body: some View {
        let picks = Curator.guide(store.library, now: .now, minutes: minutes)
        let total = picks.reduce(0) { $0 + $1.story.minutes }
        VStack(alignment: .leading, spacing: 0) {
            PageHeading(title: "智能整理", subtitle: "本机排序 · 离线可用")
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text("今天有多少时间？").font(.headline)
                    Picker("可用时间", selection: $minutes) {
                        ForEach([10, 20, 30, 60], id: \.self) { Text("\($0) 分钟").tag($0) }
                    }.pickerStyle(.segmented)
                    if !picks.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles").foregroundStyle(Color.jade)
                            Text("建议先看这 \(picks.count) 条").font(.headline)
                            Spacer()
                            Text("约 \(total) 分钟").font(.subheadline).foregroundStyle(.secondary)
                        }.padding(.top, 7)
                        ForEach(Array(picks.enumerated()), id: \.element.id) { index, pick in
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.system(.title3, design: .rounded, weight: .bold)).foregroundStyle(Color.jade)
                                    Text(pick.story.timeLabel).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                    Spacer()
                                    if !store.canOpen(pick.story) {
                                        Button { store.selection = pick.story } label: {
                                            Label(pick.story.source == .workshop ? "看微课" : pick.story.isLocal ? "读手册" : "读缓存", systemImage: "book")
                                                .font(.subheadline.weight(.medium))
                                        }
                                    } else { Link(destination: pick.story.link) {
                                        Label(pick.story.isVideo ? "看视频" : "读原文", systemImage: "arrow.up.right")
                                            .font(.subheadline.weight(.medium)).labelStyle(.titleAndIcon)
                                    } }
                                }
                                MiniStory(item: pick.story)
                                Text(pick.reason).font(.caption.weight(.medium)).foregroundStyle(Color.jade)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(Color.jade.opacity(0.075), in: RoundedRectangle(cornerRadius: 8))
                            }.padding(15).background(Color.card, in: RoundedRectangle(cornerRadius: 18))
                        }
                    } else {
                        EmptyMessage(symbol: "timer", title: "没有适合这段时间的待阅",
                                     subtitle: "可以增加可用时间，或在发现页加入几条内容。")
                    }
                    Text("按兴趣关键词、发布时间和来源多样性，从今日待阅中选出最多 5 条。每篇资讯预留 5 分钟，视频时长向上取整，未知时预留 15 分钟。排序不调用模型，也不上传清单。")
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
                    Text("手册和微课提供本机摘句。外部内容可从详情核对出处。")
                        .font(.footnote).foregroundStyle(.secondary).padding(.bottom)
                }.padding(.horizontal, 17).padding(.top, 4)
            }.refreshable { await store.refreshDiscovery() }
        }.background(Color.paper)
    }
}
