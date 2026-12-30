import SwiftUI
import UniformTypeIdentifiers
#if canImport(FoundationModels)
import FoundationModels
#endif

enum DeviceGuide {
    static var supported: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), case .available = SystemLanguageModel.default.availability {
            return SystemLanguageModel.default.supportsLocale(Locale(identifier: "zh-Hans"))
        }
        #endif
        return false
    }

    static func generate(_ item: Story) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), supported {
            let input = try GuidePacket(item: item)
            let session = LanguageModelSession(instructions: GuidePacket.instructions)
            let output = try await session.respond(to: input.prompt)
            try Task.checkCancellation()
            guard !output.content.trimmed.isEmpty else { throw AssistantError.unexpected }
            return String(output.content.trimmed.prefix(2400))
        }
        #endif
        throw AssistantError.unexpected
    }
}

private struct GuideDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(_ packet: GuidePacket) throws { data = try JSONEncoder().encode(packet) }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents, bytes.count < 32_768 else {
            throw AssistantError.invalidReply
        }
        data = bytes
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct LocalModelsView: View {
    let story: Story
    @State private var exporting = false
    @State private var importing = false
    @State private var packet: GuidePacket?
    @State private var document: GuideDocument?
    @State private var result = ""
    @State private var problem = ""
    @State private var busy = false
    @State private var job: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if DeviceGuide.supported {
                Button(busy ? "正在本机生成…" : "用 iPhone 端侧模型生成") {
                    busy = true
                    problem = ""
                    job = Task {
                        defer { busy = false }
                        do {
                            let text = try await DeviceGuide.generate(story)
                            if !Task.isCancelled { result = "iPhone 端侧模型\n" + text }
                        } catch {
                            if !Task.isCancelled { problem = "端侧模型暂时不可用，请参考上方摘录。" }
                        }
                    }
                }.buttonStyle(.bordered).disabled(busy)
                Text("仅在本机处理单条来源摘录。").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("此设备当前无法使用中文端侧模型。仍可使用本机排序和摘句。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            DisclosureGroup("用 Mac 离线生成") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("导出本条标题、来源、类型、依据和最多 1200 字摘录。请选择可信位置，云盘可能自动同步。")
                    Button("导出单条 JSON") {
                        do {
                            let request = try GuidePacket(item: story)
                            document = try GuideDocument(request)
                            packet = request
                            exporting = true
                            problem = ""
                        } catch { problem = "这条资料暂时无法导出。" }
                    }.buttonStyle(.bordered).accessibilityIdentifier("guide.export")
                    Text("保持本页打开。在 Mac 用离线模型处理 material 内容，按原 id 返回 UTF-8 JSON，text 为 1 至 2400 字导读。文件上限 32 KB。")
                    Button("导入本次导读") { importing = true }
                        .buttonStyle(.bordered).disabled(packet == nil)
                        .accessibilityIdentifier("guide.import")
                }.font(.footnote).padding(.top, 8)
            }
            if !result.isEmpty {
                Text("AI 导读 · 请核对原文").font(.caption.bold()).foregroundStyle(Color.jade)
                Text(verbatim: result).lineSpacing(4).textSelection(.enabled)
                Text("依据\(story.basis)，模型输出可能有误。").font(.caption).foregroundStyle(.secondary)
            }
            if !problem.isEmpty { Text(problem).font(.footnote).foregroundStyle(.secondary) }
        }
        .onDisappear { job?.cancel() }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "AIReading-request") { outcome in
            if case .failure = outcome { problem = "未能写入，请重试。"; packet = nil }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { outcome in
            guard let request = packet else { return }
            do {
                let file = try outcome.get()
                let access = file.startAccessingSecurityScopedResource()
                defer { if access { file.stopAccessingSecurityScopedResource() } }
                let text = try request.read(from: file)
                result = "Mac 文件导入\n" + text
                packet = nil
                problem = ""
            } catch {
                problem = (error as? AssistantError)?.localizedDescription ?? "无法读取文件，请重新选择。"
            }
        }
    }
}
