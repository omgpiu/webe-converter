import ImageCore
import ImageIO
import SwiftUI

struct ContentView: View {
    @Bindable var model: ConverterModel
    @StateObject private var isDropTargeted = Local(false)
    @StateObject private var comparing = Local<ProcessingResult?>(nil)

    var body: some View {
        HStack(spacing: 0) {
            SettingsPanel(model: model)
                .frame(width: 320)
            Divider()
            VStack(spacing: 0) {
                fileArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .dropDestination(for: URL.self) { urls, _ in
                        model.add(urls)
                        return !model.isRunning
                    } isTargeted: { isDropTargeted.value = $0 }
                Divider()
                BottomBar(model: model)
            }
        }
        .sheet(item: $comparing.value) { result in
            CompareView(result: result)
        }
    }

    @ViewBuilder
    private var fileArea: some View {
        if model.items.isEmpty {
            DropZone(isTargeted: isDropTargeted.value) { model.pickFiles() }
                .padding(24)
        } else {
            List {
                ForEach(model.items) { item in
                    FileRow(item: item)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if let r = item.result { comparing.value = r } }
                        .contextMenu {
                            if let r = item.result {
                                Button("Сравнить до/после") { comparing.value = r }
                                Button("Показать в Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([r.output])
                                }
                            }
                            Button("Убрать из списка") { model.remove(item.id) }
                                .disabled(model.isRunning)
                        }
                }
            }
            .overlay {
                if isDropTargeted.value {
                    RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 3).padding(4)
                }
            }
        }
    }
}

struct DropZone: View {
    let isTargeted: Bool
    let onPick: () -> Void

    var body: some View {
        Button(action: onPick) {
            VStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(isTargeted ? Color.accentColor : .secondary)
                Text("Перетащи сюда картинки или папки")
                    .font(.title3)
                Text("или нажми, чтобы выбрать  ·  ⌘O")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isTargeted ? Color.accentColor : Color.secondary.opacity(0.4),
                                  style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(RoundedRectangle(cornerRadius: 16)
                        .fill(isTargeted ? Color.accentColor.opacity(0.08) : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct FileRow: View {
    let item: ConverterModel.FileItem

    var body: some View {
        HStack(spacing: 12) {
            Thumbnail(url: item.result?.output ?? item.url)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            trailing
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        switch item.status {
        case .pending: item.url.deletingLastPathComponent().path
        case .done(let r): "\(r.output.lastPathComponent)  ·  \(r.width)×\(r.height)" + (r.quality.map { "  ·  q\($0)" } ?? "")
        case .failed(let message): message
        }
    }

    @ViewBuilder
    private var trailing: some View {
        switch item.status {
        case .pending:
            EmptyView()
        case .done(let r):
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(r.inputBytes.fileSize) → \(r.outputBytes.fileSize)").monospacedDigit()
                Text(r.savingsPercent >= 0
                     ? String(format: "−%.0f%%", r.savingsPercent)
                     : String(format: "+%.0f%%", -r.savingsPercent))
                    .font(.caption.bold())
                    .foregroundStyle(r.savingsPercent >= 0 ? .green : .orange)
            }
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

struct Thumbnail: View {
    let url: URL
    @StateObject private var image = Local<CGImage?>(nil)

    var body: some View {
        Group {
            if let image = image.value {
                Image(decorative: image, scale: 1).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.15)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: url) {
            image.value = await Task.detached(priority: .utility) { [url] in
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 120,
                ] as CFDictionary)
            }.value
        }
    }
}

struct BottomBar: View {
    @Bindable var model: ConverterModel

    var body: some View {
        HStack(spacing: 12) {
            if model.isRunning {
                ProgressView(value: Double(model.completed), total: Double(max(model.items.count, 1)))
                    .frame(maxWidth: 240)
                Text("\(model.completed) / \(model.items.count)").monospacedDigit().foregroundStyle(.secondary)
            } else {
                Text(summary).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if !model.isRunning {
                Button("Очистить") { model.clear() }
                    .disabled(model.items.isEmpty)
                if !model.results.isEmpty {
                    Button("Показать в Finder") { model.revealOutputs() }
                }
                Button("Добавить…") { model.pickFiles() }
            }
            if model.isRunning {
                Button("Остановить") { model.cancel() }
            } else {
                Button("Конвертировать") { model.start() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.items.isEmpty)
            }
        }
        .padding(12)
    }

    private var summary: String {
        if model.items.isEmpty { return "Нет файлов" }
        guard let elapsed = model.elapsed else { return "Файлов: \(model.items.count)" }
        let input = model.totalInput, output = model.totalOutput
        var text = "Готово: \(model.results.count)"
        if input > 0 {
            text += "  ·  \(input.fileSize) → \(output.fileSize)"
                + String(format: " (−%.0f%%)", 100 - Double(output) * 100 / Double(input))
        }
        text += String(format: "  ·  %.1f с", Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18)
        if model.failedCount > 0 { text += "  ·  ошибок: \(model.failedCount)" }
        return text
    }
}

extension Int64 {
    var fileSize: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

extension ProcessingResult: Identifiable {
    public var id: URL { output }
}
