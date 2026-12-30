import SwiftUI
import ImageIO

extension Color {
    static var jade: Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ?
            UIColor(red: 0.33, green: 0.88, blue: 0.72, alpha: 1) :
            UIColor(red: 0.0, green: 0.46, blue: 0.36, alpha: 1) })
    }
    static var paper: Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ?
            UIColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1) :
            UIColor(red: 0.958, green: 0.963, blue: 0.970, alpha: 1) })
    }
    static var card: Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : .white })
    }
}

actor Artwork {
    static let shared = Artwork()
    private let cache = NSCache<NSURL, UIImage>()
    private let session: URLSession
    init() {
        cache.totalCostLimit = 56 * 1024 * 1024
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 4_000_000, diskCapacity: 100_000_000, diskPath: "Covers")
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 9
        config.timeoutIntervalForResource = 15
        session = URLSession(configuration: config)
    }
    func removeAll() {
        cache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }
    func photo(_ url: URL) async -> UIImage? {
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        guard !Task.isCancelled,
              let (data, response) = try? await session.data(for: request),
              !Task.isCancelled, data.count < 10_000_000,
              (response as? HTTPURLResponse)?.statusCode == 200,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 960,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width > 40, image.height > 40 else { return nil }
        let value = UIImage(cgImage: image)
        cache.setObject(value, forKey: url as NSURL, cost: image.width * image.height * 4)
        return value
    }
}

struct Cover: View {
    @EnvironmentObject private var store: ReadingStore
    let story: Story
    let ratio: CGFloat
    var badge = true
    var full = false
    @State private var artwork: UIImage?
    @State private var loadedURL: URL?

    var body: some View {
        let canLoad = store.library.subscriptionsActive && !store.library.preferences.disabled.contains(story.source)
        // Use the app's own typographic cover for TWiT rather than cropping show art.
        let allowedImage = canLoad && story.source != .hands && story.source != .machines ? story.image : nil
        let resolved = allowedImage != nil && loadedURL == allowedImage ? artwork : nil
        let shapeRatio = full && resolved != nil ? max(0.8, min(2.3, (resolved?.size.width ?? 1) / max(1, resolved?.size.height ?? 1))) : ratio
        Rectangle().fill(.clear).aspectRatio(shapeRatio, contentMode: .fit)
            .overlay {
                GeometryReader { geo in
                    if story.isLocal {
                        HandbookCover(story: story)
                    } else if let image = resolved {
                        Image(uiImage: image).resizable().scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height).clipped()
                    } else {
                        Letterpress(story: story).frame(width: geo.size.width, height: geo.size.height)
                    }
                }
            }
            .clipped()
            .overlay(alignment: .bottomTrailing) {
                if story.isVideo && badge {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                        Text(story.durationText ?? "视频").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                    }
                    .padding(.horizontal, 8).frame(height: 23).foregroundStyle(.white)
                    .background(.black.opacity(0.68), in: Capsule()).padding(8)
                }
            }
            .accessibilityHidden(true)
            .task(id: allowedImage) {
                guard let url = allowedImage else { loadedURL = nil; artwork = nil; return }
                let image = await Artwork.shared.photo(url)
                if !Task.isCancelled { loadedURL = url; artwork = image }
            }
    }
}

struct Letterpress: View {
    let story: Story
    private let palettes: [(Color, Color)] = [
        (Color(red: 0.01, green: 0.25, blue: 0.24), Color(red: 0.33, green: 0.86, blue: 0.65)),
        (Color(red: 0.15, green: 0.18, blue: 0.43), Color(red: 0.57, green: 0.61, blue: 1)),
        (Color(red: 0.41, green: 0.18, blue: 0.10), Color(red: 1, green: 0.61, blue: 0.26)),
        (Color(red: 0.15, green: 0.13, blue: 0.28), Color(red: 0.86, green: 0.53, blue: 0.76))
    ]
    var body: some View {
        let seed = story.id.utf8.reduce(0) { $0 + Int($1) }
        let palette = palettes[seed % palettes.count]
        GeometryReader { rect in
            let sz = min(rect.size.width, rect.size.height)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [palette.0, palette.0, palette.1.opacity(0.86)], startPoint: .bottomLeading, endPoint: .topTrailing)
                Canvas { context, size in
                    for i in 0...11 {
                        let offset = CGFloat(i)
                        let ellipse = Path(ellipseIn: CGRect(x: -sz * 0.4, y: -sz * 0.23,
                                                            width: sz * 0.8, height: sz * 0.46))
                        let transform = CGAffineTransform(translationX: size.width * 0.73, y: size.height * 0.39)
                            .rotated(by: offset * (seed.isMultiple(of: 2) ? 0.25 : 0.1))
                            .translatedBy(x: offset * 2, y: 0)
                        context.stroke(ellipse.applying(transform), with: .color(palette.1.opacity(0.8)), lineWidth: 1.0)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(Topic.allCases.first(where: story.matches)?.rawValue ?? story.kind.rawValue)
                        .font(.system(size: max(11, sz * 0.098), weight: .medium))
                    Text(story.channel)
                        .font(.system(size: max(15, sz * 0.18), weight: .bold, design: .rounded))
                        .lineLimit(2).minimumScaleFactor(0.65)
                }
                .padding(sz * 0.095).foregroundStyle(.white)
            }
        }.clipped()
    }
}

struct QueueButton: View {
    @EnvironmentObject private var store: ReadingStore
    let story: Story
    var body: some View {
        let state = store.library.mark(story)
        let queued = state.inList
        let done = state.read != nil
        Button { store.queue(story) } label: {
            Image(systemName: done ? "checkmark.circle" : queued ? "checkmark" : "plus")
                .font(.system(size: done ? 21 : 13, weight: done ? .regular : .bold))
                .foregroundStyle(done ? Color.secondary : queued ? Color.white : Color.jade)
                .frame(width: 28, height: 28)
                .background(done ? .clear : queued ? Color(red: 0, green: 0.53, blue: 0.41) : Color.jade.opacity(0.1), in: Circle())
                .frame(width: 42, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "重新加入今日清单" : queued ? "移出清单" : "加入今日清单")
        .accessibilityIdentifier(queued ? "queue.remove" : "queue.add")
    }
}

struct EmptyMessage: View {
    var symbol: String
    var title: String
    var subtitle: String
    var body: some View {
        VStack(spacing: 13) {
            Image(systemName: symbol).font(.system(size: 36, weight: .medium)).foregroundStyle(Color.jade)
                .frame(width: 74, height: 74).background(Color.jade.opacity(0.09), in: Circle())
            Text(title).font(.headline)
            Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).padding(26).padding(.top, 56)
    }
}

struct MiniStory: View {
    @EnvironmentObject private var store: ReadingStore
    let item: Story
    var body: some View {
        Button { store.selection = item } label: {
            HStack(alignment: .center, spacing: 12) {
                Cover(story: item, ratio: 1.24).frame(width: 104).clipShape(RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 7) {
                    Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                    Text(item.channel + "  ·  " + item.bylineDate).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier("story.row")
    }
}
