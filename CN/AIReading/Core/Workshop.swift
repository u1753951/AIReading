import SwiftUI
import AVKit

enum Workshop {
    static let lessons: [Story] = [
        ("window", "大模型为什么会忘记前文？", "一张桌子能放多少资料？上下文窗口按词元计量，指令、提问和资料都会占用空间。应用可能截断或压缩旧消息。保留关键条件，核对摘要，并给回答留出空间。"),
        ("retrieve", "检索增强生成怎样找到依据？", "通过备份操作的例子，看检索器如何筛选资料。将问题和相关段落交给模型，再沿引用回到手册，逐条确认版本和前提。")
    ].enumerated().map { index, row in
        Story(source: .workshop, title: row.1, author: "AI 拾读", published: Date(timeIntervalSince1970: 10 + Double(index)),
              link: URL(string: "shidu-workshop://lesson/" + row.0)!, excerpt: row.2, duration: 32)
    }
}

struct WorkshopPlayer: View {
    let story: Story
    @State private var player: AVPlayer?
    var body: some View {
        Group {
            if let player { VideoPlayer(player: player) }
            else { ContentUnavailableView("正在载入本机微课", systemImage: "film") }
        }.aspectRatio(16/9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .onAppear {
                guard let url = Bundle.main.url(forResource: story.link.lastPathComponent, withExtension: "mp4") else { return }
                let av = AVPlayer(url: url)
                player = av
                av.play()
            }
            .onDisappear { player?.pause(); player = nil }
    }
}
