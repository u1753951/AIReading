import SwiftUI

struct DigestView: View {
    let story: Story
    let preferences: Preferences
    var body: some View {
        let lines = LocalDigest.sentences(story, preferences: preferences)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Label("本机摘句", systemImage: "text.quote")
                    .font(.subheadline.bold()).foregroundStyle(Color.jade)
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.callout).lineSpacing(3).textSelection(.enabled)
                }
                Text(preferences.topics.isEmpty ? "按原文顺序选取手册原句。" : "按兴趣从\(story.basis)中选取原句，不调用模型。")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(14).background(Color.jade.opacity(0.075), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("detail.extraction")
        }
    }
}
